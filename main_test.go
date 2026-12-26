package main

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"testing"
	"testing/iotest"
	"time"
)

// ollama stands in for the real server: it translates everything into "Hallo <Welt>".
func ollama(w http.ResponseWriter, r *http.Request) {
	switch r.URL.Path {
	case "/api/chat":
		fmt.Fprintln(w, `{"message":{"content":"Hallo "}}`)
		fmt.Fprintln(w, `{"message":{"content":"<Welt>"},"done":true}`)
	case "/api/pull":
		fmt.Fprintln(w, `{"status":"pulling manifest"}`)
		fmt.Fprintln(w, `{"status":"x","total":4,"completed":1}`)
		fmt.Fprintln(w, `{"status":"x","total":4,"completed":1}`)
		fmt.Fprintln(w, `{"status":"success"}`)
	}
}

func TestRun(t *testing.T) {
	const english, german = "I like reading books", "Ich lese gern Bücher"
	const start, done = `{"type":"start","from":"en","to":"de"}` + "\n", `{"type":"done"}` + "\n"
	noModel := `{"type":"error","code":"no_model"`
	for _, c := range []struct {
		name, args, stdin string
		server            http.HandlerFunc
		code              int
		out, err          string // expected beginnings
	}{
		{"nothing", "", "", ollama, 2, "", "local-translator –"},
		{"unknown command", "fly", "", ollama, 2, "", "local-translator –"},
		{"unknown flag", "check --fly", "", ollama, 2, "", "flag provided but not defined"},
		{"flag of another command", "setup --to en", "", ollama, 2, "", "flag provided but not defined"},
		{"help", "check --help", "", ollama, 0, "", "Usage of check"},
		{"languages", "languages", "", ollama, 0, `[{"code":"de","name":"German","main":true}`, ""},

		{"check", "check", "", ollama, 0, "Everything is ready.\n", ""},
		{"check fails", "check", "", http.NotFound, 1, "", "The model translategemma"},
		{"check json", "check --json", "", ollama, 0, done, ""},
		{"check json fails", "check --json", "", http.NotFound, 1, noModel, ""},
		{"setup", "setup", "", ollama, 0, "\r\033[Kpulling manifest\r\033[KDownloading model: 25 %", ""},
		{"setup json", "setup --json", "", ollama, 0, `{"type":"progress","percent":25}` + "\n" + done, ""},
		{"setup json fails", "setup --json", "", http.NotFound, 1, noModel, ""},

		{"translate", "translate", english, ollama, 0, "Hallo <Welt>\n", ""},
		{"translate json", "translate --json", english, ollama, 0,
			start + `{"type":"delta","text":"Hallo"}` + "\n" + `{"type":"delta","text":" <Welt>"}` + "\n" + done, ""},
		{"already German", "translate --json", german, ollama, 0, `{"type":"start","from":"de","to":"en"}`, ""},
		{"chosen source", "translate --json --from no", english, ollama, 0, `{"type":"start","from":"nb","to":"de"}`, ""},
		{"translate fails", "translate", english, http.NotFound, 1, "", "The model translategemma"},
		{"translate json fails", "translate --json", english, http.NotFound, 1, start + noModel, ""},
		{"no text", "translate", " \n", ollama, 1, "", "No text is selected."},
		{"not a language", "translate", "123", ollama, 1, "", "The language was not recognised."},
		{"bad target", "translate --to xx", english, ollama, 1, "", "Unknown language: xx"},
		{"bad source", "translate --from xx", english, ollama, 1, "", "Unknown language: xx"},
		{"bad alternative", "translate --alt xx", german, ollama, 1, "", "Unknown language: xx"},
		{"same language", "translate --alt de", german, ollama, 1, "", "The text is already in German."},
	} {
		t.Run(c.name, func(t *testing.T) {
			s := httptest.NewServer(c.server)
			defer s.Close()
			t.Setenv("LOCAL_TRANSLATOR_HOST", s.URL)
			var out, errs bytes.Buffer
			code := run(context.Background(), strings.Fields(c.args), strings.NewReader(c.stdin), &out, &errs)
			if code != c.code || !strings.HasPrefix(out.String(), c.out) || !strings.HasPrefix(errs.String(), c.err) {
				t.Errorf("code %d\nout: %q\nerr: %q", code, &out, &errs)
			}
			if c.out == "" && out.Len() > 0 || c.err == "" && errs.Len() > 0 {
				t.Errorf("unexpected output\nout: %q\nerr: %q", &out, &errs)
			}
		})
	}
}

func TestChosenModelIsUsed(t *testing.T) {
	var model string
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body struct{ Model string }
		json.NewDecoder(r.Body).Decode(&body)
		model = body.Model
		ollama(w, r)
	}))
	defer s.Close()
	t.Setenv("LOCAL_TRANSLATOR_HOST", s.URL)
	t.Setenv("LOCAL_TRANSLATOR_MODEL", "from-environment")
	for _, command := range []string{"translate", "check", "setup"} {
		for want, args := range map[string][]string{"from-environment": {command}, "from-flag": {command, "--model", "from-flag"}} {
			model = ""
			run(context.Background(), args, strings.NewReader("I like reading books"), io.Discard, io.Discard)
			if model != want {
				t.Errorf("%v used %q, want %q", args, model, want)
			}
		}
	}
}

// The apps show the text while it is written, and stop the program with SIGTERM.
func TestStreamsAndStopsOnSignal(t *testing.T) {
	if runtime.GOOS == "windows" {
		t.Skip("a Windows program cannot send itself this signal")
	}
	s := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		io.Copy(io.Discard, r.Body)
		fmt.Fprintln(w, `{"message":{"content":"Hallo"}}`)
		w.(http.Flusher).Flush()
		<-r.Context().Done() // never finishes by itself
	}))
	defer s.Close()
	defer s.CloseClientConnections() // otherwise Close waits forever when the test fails
	t.Setenv("LOCAL_TRANSLATOR_HOST", s.URL)

	input := filepath.Join(t.TempDir(), "input")
	os.WriteFile(input, []byte("I like reading books"), 0o600)
	stdin, _ := os.Open(input)
	defer stdin.Close()
	reader, stdout, _ := os.Pipe()
	defer reader.Close()
	oldArgs, oldIn, oldOut := os.Args, os.Stdin, os.Stdout
	t.Cleanup(func() { os.Args, os.Stdin, os.Stdout, exit = oldArgs, oldIn, oldOut, os.Exit })
	os.Args, os.Stdin, os.Stdout = []string{"local-translator", "translate"}, stdin, stdout
	code := make(chan int, 1)
	exit = func(c int) { code <- c }
	go main()

	text := make(chan string, 1)
	go func() {
		b := make([]byte, 5)
		io.ReadFull(reader, b)
		text <- string(b)
	}()
	select {
	case got := <-text:
		if got != "Hallo" {
			t.Fatalf("got %q", got)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("the text does not appear while it is written")
	}
	self, _ := os.FindProcess(os.Getpid())
	self.Signal(syscall.SIGTERM)
	select {
	case c := <-code:
		if c != 1 {
			t.Errorf("exit code %d", c)
		}
	case <-time.After(10 * time.Second):
		t.Fatal("does not stop")
	}
}

func TestUnreadableInput(t *testing.T) {
	var errs bytes.Buffer
	code := run(context.Background(), []string{"translate"}, iotest.ErrReader(errors.New("broken pipe")), io.Discard, &errs)
	if code != 1 || errs.String() != "broken pipe\n" {
		t.Errorf("code %d, %q", code, &errs)
	}
}

func TestMainPassesTheExitCodeOn(t *testing.T) {
	args := os.Args
	t.Cleanup(func() { os.Args, exit = args, os.Exit })
	got := -1
	exit = func(code int) { got = code }
	os.Args = []string{"local-translator"}
	main()
	if got != 2 {
		t.Errorf("exit code %d", got)
	}
}
