package core

import (
	"strings"
	"unicode"
	"unicode/utf8"

	"github.com/pemistahl/lingua-go"
)

// Below this length statistics over all languages are unreliable, so only the
// main languages are considered. The user can still pick the source by hand.
const shortText = 40

// Detect returns the most likely language of text, or false if there is none.
func Detect(text string) (Language, bool) {
	text = strings.TrimSpace(text)
	if code := detectByScript(text); code != "" {
		return Find(code)
	}
	short := utf8.RuneCountInString(text) < shortText
	var codes []lingua.IsoCode639_1
	for _, l := range Languages {
		if short && !l.Main {
			continue
		}
		codes = append(codes, lingua.GetIsoCode639_1FromValue(strings.ToUpper(l.Code)))
	}
	b := lingua.NewLanguageDetectorBuilder().FromIsoCodes639_1(codes...)
	if !short {
		b = b.WithLowAccuracyMode() // trigrams are enough here and load faster
	}
	lang, ok := b.Build().DetectLanguageOf(text)
	if !ok {
		return Language{}, false
	}
	return Find(lang.IsoCode639_1().String())
}

// detectByScript settles the languages that their script gives away.
func detectByScript(text string) string {
	var kana, hangul, han, letters int
	for _, r := range text {
		if !unicode.IsLetter(r) {
			continue
		}
		letters++
		switch {
		case unicode.In(r, unicode.Hiragana, unicode.Katakana):
			kana++
		case unicode.Is(unicode.Hangul, r):
			hangul++
		case unicode.Is(unicode.Han, r):
			han++
		}
	}
	switch {
	case letters == 0:
		return ""
	case hangul*2 > letters:
		return "ko"
	case kana > 0 && (kana+han)*2 > letters:
		return "ja"
	case han*2 > letters && letters <= 6:
		// A few characters without kana can be either; Japanese is a main language.
		return "ja"
	case han*2 > letters:
		return "zh"
	}
	return ""
}
