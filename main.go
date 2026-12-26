// Command local-translator translates text with a local model. The macOS app, the
// Windows app and the GNOME extension all run it and read its JSON lines.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"io"
	"os"
	"os/signal"
	"strings"
	"syscall"

	"local-translator/internal/core"
)

const usage = `local-translator – translates text locally

  local-translator translate [--from auto] [--to de] [--alt en] [--model M] [--json]
        translates the text from standard input
  local-translator languages    prints all languages as JSON
  local-translator check [--model M] [--json]
        checks that Ollama and the model are ready
  local-translator setup [--model M] [--json]
        downloads the model

Models: translategemma:4b (faster, about 3.3 GB; default on Linux and Windows)
        translategemma:12b (more accurate, about 8.1 GB; default on the Mac)

Environment: LOCAL_TRANSLATOR_HOST, LOCAL_TRANSLATOR_MODEL
`

type event struct {
	Type    string `json:"type"` // start, delta, progress, done, error
	From    string `json:"from,omitempty"`
	To      string `json:"to,omitempty"`
	Text    string `json:"text,omitempty"`
	Code    string `json:"code,omitempty"`
	Message string `json:"message,omitempty"`
	Percent int    `json:"percent,omitempty"`
}

var exit = os.Exit // replaced in tests

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	exit(run(ctx, os.Args[1:], os.Stdin, os.Stdout, os.Stderr))
}

// run is the whole program; it returns the exit code.
func run(ctx context.Context, args []string, stdin io.Reader, stdout, stderr io.Writer) int {
	if len(args) == 0 {
		fmt.Fprint(stderr, usage)
		return 2
	}
	fs := flag.NewFlagSet(args[0], flag.ContinueOnError)
	fs.SetOutput(stderr)
	model := fs.String("model", os.Getenv("LOCAL_TRANSLATOR_MODEL"), "model")
	asJSON := fs.Bool("json", false, "print events as JSON lines")
	var from, to, alt string
	if args[0] == "translate" {
		fs.StringVar(&from, "from", "auto", "source language or auto")
		fs.StringVar(&to, "to", "de", "target language")
		fs.StringVar(&alt, "alt", "en", "target language if the text is already in --to")
	}
	if err := fs.Parse(args[1:]); errors.Is(err, flag.ErrHelp) {
		return 0
	} else if err != nil {
		return 2
	}
	engine := core.NewEngine(os.Getenv("LOCAL_TRANSLATOR_HOST"), *model)
	var err error
	switch args[0] {
	case "translate":
		return translate(ctx, engine, from, to, alt, *asJSON, stdin, stdout, stderr)
	case "languages":
		err = json.NewEncoder(stdout).Encode(core.Languages)
	case "check", "setup":
		if *asJSON {
			return prepareJSON(ctx, args[0] == "setup", engine, stdout)
		}
		if args[0] == "check" {
			if err = engine.Check(ctx); err == nil {
				fmt.Fprintln(stdout, "Everything is ready.")
			}
			break
		}
		err = engine.Pull(ctx, func(status string, percent int) {
			if percent >= 0 {
				fmt.Fprintf(stdout, "\r\033[KDownloading model: %d %%", percent)
			} else {
				fmt.Fprintf(stdout, "\r\033[K%s", status)
			}
		})
		fmt.Fprintln(stdout)
	default:
		fmt.Fprint(stderr, usage)
		return 2
	}
	if err != nil {
		fmt.Fprintln(stderr, core.AsError(err).Message)
		return 1
	}
	return 0
}

// prepareJSON checks or downloads the model for the apps' setup windows.
func prepareJSON(ctx context.Context, download bool, engine *core.Engine, stdout io.Writer) int {
	enc := json.NewEncoder(stdout)
	var err error
	if download {
		last := -1
		err = engine.Pull(ctx, func(_ string, percent int) {
			if percent >= 0 && percent != last {
				last = percent
				enc.Encode(event{Type: "progress", Percent: percent})
			}
		})
	} else {
		err = engine.Check(ctx)
	}
	if err != nil {
		e := core.AsError(err)
		enc.Encode(event{Type: "error", Code: e.Code, Message: e.Message})
		return 1
	}
	enc.Encode(event{Type: "done"})
	return 0
}

func translate(ctx context.Context, engine *core.Engine, from, to, alt string, asJSON bool,
	stdin io.Reader, stdout, stderr io.Writer) int {
	enc := json.NewEncoder(stdout)
	enc.SetEscapeHTML(false)
	fail := func(err error) int {
		e := core.AsError(err)
		if asJSON {
			enc.Encode(event{Type: "error", Code: e.Code, Message: e.Message})
		} else {
			fmt.Fprintln(stderr, e.Message)
		}
		return 1
	}

	data, err := io.ReadAll(io.LimitReader(stdin, 1<<20))
	if err != nil {
		return fail(err)
	}
	text := strings.ToValidUTF8(string(data), "")
	if strings.TrimSpace(text) == "" {
		return fail(core.ErrEmpty)
	}
	src, dst, err := resolve(from, to, alt, text)
	if err != nil {
		return fail(err)
	}
	if asJSON {
		enc.Encode(event{Type: "start", From: src.Code, To: dst.Code})
	}
	err = engine.Translate(ctx, src, dst, text, func(s string) {
		if asJSON {
			enc.Encode(event{Type: "delta", Text: s})
		} else {
			fmt.Fprint(stdout, s)
		}
	})
	if err != nil {
		return fail(err)
	}
	if asJSON {
		enc.Encode(event{Type: "done"})
	} else {
		fmt.Fprintln(stdout)
	}
	return 0
}

// resolve picks both languages. A text that is already in the target language
// goes into the alternative one instead.
func resolve(from, to, alt, text string) (src, dst core.Language, err error) {
	unknown := func(code string) error {
		return &core.Error{Code: "language", Message: "Unknown language: " + code}
	}
	var ok bool
	if dst, ok = core.Find(to); !ok {
		return src, dst, unknown(to)
	}
	if from == "auto" {
		if src, ok = core.Detect(text); !ok {
			return src, dst, &core.Error{Code: "undetected", Message: "The language was not recognised. Please choose it above."}
		}
	} else if src, ok = core.Find(from); !ok {
		return src, dst, unknown(from)
	}
	if src.Code != dst.Code {
		return src, dst, nil
	}
	if dst, ok = core.Find(alt); !ok {
		return src, dst, unknown(alt)
	}
	if src.Code == dst.Code {
		return src, dst, &core.Error{Code: "same_language", Message: "The text is already in " + src.Name + "."}
	}
	return src, dst, nil
}
