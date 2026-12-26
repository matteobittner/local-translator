package core

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"unicode/utf8"

	"github.com/pemistahl/lingua-go"
)

func TestDetect(t *testing.T) {
	for text, want := range map[string]string{
		"図書館はどこですか": "ja", "学校": "ja", "안녕하세요": "ko", "я люблю читать": "ru",
		"Jeg liker å lese bøker": "nb", "¿Dónde está la biblioteca?": "es",
		"Mi piace leggere i libri": "it", "Ich lese gern Bücher": "de",
		"I like reading books": "en", "kjærlighet": "nb", "спасибо": "ru",
		"J'aimerais réserver une table pour deux personnes ce soir, s'il vous plaît.": "fr",
		"今天天气很好我们一起去公园散步吧":                                                            "zh",
		"Vi skal gå på tur i fjellet i morgen dersom været er godt nok til det.":      "nb",
	} {
		if got, _ := Detect(text); got.Code != want {
			t.Errorf("Detect(%q) = %q, want %q", text, got.Code, want)
		}
	}
	for _, s := range []string{"", "123 €", "…"} {
		if got, ok := Detect(s); ok {
			t.Errorf("Detect(%q) = %q, want nothing", s, got.Code)
		}
	}
}

func TestEveryLanguageIsKnownToDetector(t *testing.T) {
	for _, l := range Languages {
		if lingua.GetIsoCode639_1FromValue(strings.ToUpper(l.Code)) == lingua.UnknownIsoCode639_1 {
			t.Errorf("%s is unknown", l.Code)
		}
	}
}

func TestSplitKeepsTextAndLimit(t *testing.T) {
	for _, text := range []string{
		strings.Repeat("Ein Satz mit Wörtern. ", 50) + "Ende",
		strings.Repeat("Absatz eins.\n\nAbsatz zwei ist länger.\n", 30) + "x",
		strings.Repeat("これは文です。", 60), strings.Repeat("a", 500), "kurz",
	} {
		var b strings.Builder
		for _, c := range split(text, 100) {
			if n := utf8.RuneCountInString(c.text); n > 100 || n == 0 {
				t.Errorf("chunk of %d runes", n)
			}
			b.WriteString(c.text + c.sep)
		}
		if b.String() != text {
			t.Errorf("text changed: %q", b.String())
		}
	}
}

func run(t *testing.T, h http.HandlerFunc, text string) (string, error) {
	t.Helper()
	s := httptest.NewServer(h)
	defer s.Close()
	from, _ := Find("ja")
	to, _ := Find("de")
	var b strings.Builder
	err := NewEngine(s.URL, "").Translate(context.Background(), from, to, text, func(s string) { b.WriteString(s) })
	return b.String(), err
}

func TestTranslateStreams(t *testing.T) {
	got, err := run(t, func(w http.ResponseWriter, r *http.Request) {
		var req struct{ Messages []struct{ Content string } }
		json.NewDecoder(r.Body).Decode(&req)
		if !strings.HasSuffix(req.Messages[0].Content, "Japanese text into German:\n\n\n猫") {
			t.Errorf("prompt: %q", req.Messages[0].Content)
		}
		for _, p := range []string{"\n", "Eine ", "Katze", "\n\n"} {
			c, _ := json.Marshal(p)
			fmt.Fprintf(w, `{"message":{"content":%s},"done":false}`+"\n", c)
		}
		fmt.Fprintln(w, `{"message":{"content":""},"done":true}`)
	}, " 猫\n")
	if err != nil || got != "Eine Katze" {
		t.Errorf("got %q, %v", got, err)
	}
}

func TestTranslateErrors(t *testing.T) {
	ok := func(w http.ResponseWriter, r *http.Request) {}
	for name, c := range map[string]struct {
		h    http.HandlerFunc
		text string
		code string
	}{
		"empty":     {ok, " ", "empty"},
		"long":      {ok, strings.Repeat("a", MaxRunes+1), "too_long"},
		"model":     {http.NotFound, "x", "no_model"},
		"truncated": {ok, "x", "engine"},
		"mid":       {func(w http.ResponseWriter, r *http.Request) { fmt.Fprintln(w, `{"error":"boom"}`) }, "x", "engine"},
	} {
		if _, err := run(t, c.h, c.text); err == nil || AsError(err).Code != c.code {
			t.Errorf("%s: %v", name, err)
		}
	}
	if err := NewEngine("127.0.0.1:1", "").Check(context.Background()); err != ErrNoEngine {
		t.Errorf("no server: %v", err)
	}
}
