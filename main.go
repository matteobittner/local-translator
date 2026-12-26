// Command local-translator translates text with a local model. The macOS app, the
// Windows app and the GNOME extension all run it and read its JSON lines.
package main

import (
	"context"
	"encoding/json"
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

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if len(os.Args) < 2 {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	fs := flag.NewFlagSet(os.Args[1], flag.ExitOnError)
	model := fs.String("model", os.Getenv("LOCAL_TRANSLATOR_MODEL"), "model")
	newEngine := func() *core.Engine { return core.NewEngine(os.Getenv("LOCAL_TRANSLATOR_HOST"), *model) }
	var err error
	switch os.Args[1] {
	case "translate":
		os.Exit(translate(ctx, fs, newEngine))
	case "languages":
		err = json.NewEncoder(os.Stdout).Encode(core.Languages)
	case "check", "setup":
		asJSON := fs.Bool("json", false, "print events as JSON lines")
		fs.Parse(os.Args[2:])
		if *asJSON {
			os.Exit(prepareJSON(ctx, os.Args[1] == "setup", newEngine()))
		}
		if os.Args[1] == "check" {
			if err = newEngine().Check(ctx); err == nil {
				fmt.Println("Everything is ready.")
			}
			break
		}
		err = newEngine().Pull(ctx, func(status string, percent int) {
			if percent >= 0 {
				fmt.Printf("\r\033[KDownloading model: %d %%", percent)
			} else {
				fmt.Printf("\r\033[K%s", status)
			}
		})
		fmt.Println()
	default:
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	if err != nil {
		fmt.Fprintln(os.Stderr, core.AsError(err).Message)
		os.Exit(1)
	}
}

// prepareJSON checks or downloads the model for the apps' setup windows.
func prepareJSON(ctx context.Context, download bool, engine *core.Engine) int {
	enc := json.NewEncoder(os.Stdout)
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

func translate(ctx context.Context, fs *flag.FlagSet, newEngine func() *core.Engine) int {
	from := fs.String("from", "auto", "source language or auto")
	to := fs.String("to", "de", "target language")
	alt := fs.String("alt", "en", "target language if the text is already in --to")
	asJSON := fs.Bool("json", false, "print events as JSON lines")
	fs.Parse(os.Args[2:])

	enc := json.NewEncoder(os.Stdout)
	enc.SetEscapeHTML(false)
	fail := func(err error) int {
		e := core.AsError(err)
		if *asJSON {
			enc.Encode(event{Type: "error", Code: e.Code, Message: e.Message})
		} else {
			fmt.Fprintln(os.Stderr, e.Message)
		}
		return 1
	}

	data, err := io.ReadAll(io.LimitReader(os.Stdin, 1<<20))
	if err != nil {
		return fail(err)
	}
	text := strings.ToValidUTF8(string(data), "")
	if strings.TrimSpace(text) == "" {
		return fail(core.ErrEmpty)
	}
	src, dst, err := resolve(*from, *to, *alt, text)
	if err != nil {
		return fail(err)
	}
	if *asJSON {
		enc.Encode(event{Type: "start", From: src.Code, To: dst.Code})
	}
	err = newEngine().Translate(ctx, src, dst, text, func(s string) {
		if *asJSON {
			enc.Encode(event{Type: "delta", Text: s})
		} else {
			fmt.Print(s)
		}
	})
	if err != nil {
		return fail(err)
	}
	if *asJSON {
		enc.Encode(event{Type: "done"})
	} else {
		fmt.Println()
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
