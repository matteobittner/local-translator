package core

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"runtime"
	"strings"
	"unicode/utf8"
)

const (
	DefaultHost  = "http://127.0.0.1:11434"
	DefaultModel = "translategemma:4b"
	MacModel     = "translategemma:12b" // more accurate, about three times slower
	MaxRunes     = 8000                 // longest text accepted in one go
	chunkRunes   = 1200                 // the model is trained on inputs of about 2000 tokens
)

// Error carries a stable code for the user interfaces and a message.
type Error struct{ Code, Message string }

func (e *Error) Error() string { return e.Message }

var (
	ErrNoEngine = &Error{"no_engine", "Ollama is not running. Please start Ollama and try again."}
	ErrEmpty    = &Error{"empty", "No text is selected."}
	ErrTooLong  = &Error{"too_long", fmt.Sprintf("The text is too long (at most %d characters).", MaxRunes)}
)

// Engine talks to a local Ollama server.
type Engine struct {
	Host   string
	Model  string
	Client *http.Client
}

func NewEngine(host, model string) *Engine {
	if host == "" {
		host = DefaultHost
	}
	if model == "" {
		model = defaultModel(runtime.GOOS)
	}
	if !strings.Contains(host, "://") {
		host = "http://" + host
	}
	// No proxy: the text must never leave this computer by way of one.
	return &Engine{strings.TrimRight(host, "/"), model, &http.Client{Transport: &http.Transport{Proxy: nil}}}
}

func defaultModel(system string) string {
	if system == "darwin" {
		return MacModel
	}
	return DefaultModel
}

// prompt is TranslateGemma's official chat template, word for word.
func prompt(from, to Language, text string) string {
	return fmt.Sprintf("You are a professional %[1]s (%[2]s) to %[3]s (%[4]s) translator. "+
		"Your goal is to accurately convey the meaning and nuances of the original %[1]s text "+
		"while adhering to %[3]s grammar, vocabulary, and cultural sensitivities.\n"+
		"Produce only the %[3]s translation, without any additional explanations or commentary. "+
		"Please translate the following %[1]s text into %[3]s:\n\n\n%[5]s",
		from.Name, from.Code, to.Name, to.Code, strings.TrimSpace(text))
}

// Translate streams the translation of text to emit, piece by piece.
func (e *Engine) Translate(ctx context.Context, from, to Language, text string, emit func(string)) error {
	text = strings.TrimSpace(strings.ReplaceAll(text, "\r\n", "\n"))
	if text == "" {
		return ErrEmpty
	}
	if utf8.RuneCountInString(text) > MaxRunes {
		return ErrTooLong
	}
	for _, c := range split(text, chunkRunes) {
		if err := e.translateChunk(ctx, from, to, c.text, emit); err != nil {
			return err
		}
		if c.sep != "" {
			emit(c.sep)
		}
	}
	return nil
}

func (e *Engine) translateChunk(ctx context.Context, from, to Language, text string, emit func(string)) error {
	resp, err := e.post(ctx, "/api/chat", map[string]any{
		"model":      e.Model,
		"messages":   []map[string]string{{"role": "user", "content": prompt(from, to, text)}},
		"stream":     true,
		"keep_alive": "10m",
		"options":    map[string]any{"temperature": 0, "num_ctx": 4096, "num_predict": 2048},
	})
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	var pending string // trailing white space is held back until more text follows
	started, done := false, false
	err = lines(resp.Body, func(line []byte) error {
		var m struct {
			Message struct{ Content string }
			Done    bool
			Error   string
		}
		if err := json.Unmarshal(line, &m); err != nil {
			return err
		}
		if m.Error != "" {
			return &Error{"engine", "Ollama reports: " + m.Error}
		}
		done = done || m.Done
		s := pending + m.Message.Content
		if !started {
			s = strings.TrimLeft(s, " \n\t")
		}
		body := strings.TrimRight(s, " \n\t")
		pending = s[len(body):]
		if body != "" {
			started = true
			emit(body)
		}
		return nil
	})
	if err == nil && !done {
		err = &Error{"engine", "Ollama stopped the translation early."}
	}
	return err
}

// Check reports whether the server runs and the model is installed.
func (e *Engine) Check(ctx context.Context) error {
	resp, err := e.post(ctx, "/api/show", map[string]any{"model": e.Model})
	if err != nil {
		return err
	}
	return resp.Body.Close()
}

// Pull downloads the model and reports progress in percent.
func (e *Engine) Pull(ctx context.Context, progress func(status string, percent int)) error {
	resp, err := e.post(ctx, "/api/pull", map[string]any{"model": e.Model})
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	ok := false
	err = lines(resp.Body, func(line []byte) error {
		var m struct {
			Status, Error    string
			Total, Completed int64
		}
		if err := json.Unmarshal(line, &m); err != nil {
			return err
		}
		if m.Error != "" {
			return &Error{"engine", "Ollama reports: " + m.Error}
		}
		p := -1
		if m.Total > 0 {
			p = int(m.Completed * 100 / m.Total)
		}
		ok = ok || m.Status == "success"
		progress(m.Status, p)
		return nil
	})
	if err == nil && !ok {
		err = &Error{"engine", "The download did not finish. Please try again."}
	}
	return err
}

func (e *Engine) post(ctx context.Context, path string, body any) (*http.Response, error) {
	b, err := json.Marshal(body)
	if err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, e.Host+path, bytes.NewReader(b))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/json")
	resp, err := e.Client.Do(req)
	if err != nil {
		if ctx.Err() != nil {
			return nil, ctx.Err()
		}
		return nil, ErrNoEngine
	}
	if resp.StatusCode == http.StatusOK {
		return resp, nil
	}
	defer resp.Body.Close()
	if resp.StatusCode == http.StatusNotFound {
		return nil, &Error{"no_model", fmt.Sprintf("The model %[1]s is not installed yet. Please run “local-translator setup --model %[1]s” once.", e.Model)}
	}
	var m struct{ Error string }
	data, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
	if json.Unmarshal(data, &m) != nil || m.Error == "" {
		m.Error = resp.Status
	}
	return nil, &Error{"engine", "Ollama reports: " + m.Error}
}

func lines(r io.Reader, f func([]byte) error) error {
	s := bufio.NewScanner(r)
	s.Buffer(nil, 1<<20)
	for s.Scan() {
		if len(bytes.TrimSpace(s.Bytes())) == 0 {
			continue
		}
		if err := f(s.Bytes()); err != nil {
			return err
		}
	}
	return s.Err()
}

// AsError turns any error into one with a code.
func AsError(err error) *Error {
	var e *Error
	if errors.As(err, &e) {
		return e
	}
	return &Error{"internal", err.Error()}
}
