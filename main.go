// Command uebersetzer translates text with a local model. The macOS app and
// the GNOME extension both run it and read its JSON lines.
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

	"uebersetzer/internal/core"
)

const usage = `uebersetzer – lokaler Übersetzer

  uebersetzer translate [--from auto] [--to de] [--alt en] [--json]
        übersetzt den Text von der Standardeingabe
  uebersetzer languages    zeigt alle Sprachen als JSON
  uebersetzer check        prüft, ob Ollama und das Modell bereit sind
  uebersetzer setup        lädt das Übersetzungsmodell herunter (Mac: rund 8,1 GB, Linux: rund 3,3 GB)

Umgebung: UEBERSETZER_HOST, UEBERSETZER_MODEL
`

type event struct {
	Type    string `json:"type"` // start, delta, done, error
	From    string `json:"from,omitempty"`
	To      string `json:"to,omitempty"`
	Text    string `json:"text,omitempty"`
	Code    string `json:"code,omitempty"`
	Message string `json:"message,omitempty"`
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	if len(os.Args) < 2 {
		fmt.Fprint(os.Stderr, usage)
		os.Exit(2)
	}
	engine := core.NewEngine(os.Getenv("UEBERSETZER_HOST"), os.Getenv("UEBERSETZER_MODEL"))
	var err error
	switch os.Args[1] {
	case "translate":
		os.Exit(translate(ctx, engine, os.Args[2:]))
	case "languages":
		err = json.NewEncoder(os.Stdout).Encode(core.Languages)
	case "check":
		if err = engine.Check(ctx); err == nil {
			fmt.Println("Alles bereit.")
		}
	case "setup":
		err = engine.Pull(ctx, func(status string, percent int) {
			if percent >= 0 {
				fmt.Printf("\r\033[KModell wird geladen: %d %%", percent)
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

func translate(ctx context.Context, engine *core.Engine, args []string) int {
	fs := flag.NewFlagSet("translate", flag.ExitOnError)
	from := fs.String("from", "auto", "Ausgangssprache oder auto")
	to := fs.String("to", "de", "Zielsprache")
	alt := fs.String("alt", "en", "Zielsprache, wenn der Text schon in --to verfasst ist")
	asJSON := fs.Bool("json", false, "Ereignisse als JSON-Zeilen ausgeben")
	fs.Parse(args)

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
	err = engine.Translate(ctx, src, dst, text, func(s string) {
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
		return &core.Error{Code: "language", Message: "Unbekannte Sprache: " + code}
	}
	var ok bool
	if dst, ok = core.Find(to); !ok {
		return src, dst, unknown(to)
	}
	if from == "auto" {
		if src, ok = core.Detect(text); !ok {
			return src, dst, &core.Error{Code: "undetected", Message: "Die Sprache wurde nicht erkannt. Bitte oben auswählen."}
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
		return src, dst, &core.Error{Code: "same_language", Message: "Der Text ist schon auf " + src.Name + "."}
	}
	return src, dst, nil
}
