package core

import (
	"strings"
	"unicode"
)

type chunk struct{ text, sep string }

// split cuts text into pieces of at most max runes, preferably between
// paragraphs, then after sentences, then between words. The white space at a
// cut is kept as the separator, so the layout survives.
func split(text string, max int) []chunk {
	r := []rune(text)
	var out []chunk
	for len(r) > max {
		cut := cutPoint(r, max)
		end := cut
		for end > 0 && unicode.IsSpace(r[end-1]) {
			end--
		}
		next := cut
		for next < len(r) && unicode.IsSpace(r[next]) {
			next++
		}
		out = append(out, chunk{string(r[:end]), string(r[end:next])})
		r = r[next:]
	}
	if len(r) > 0 {
		out = append(out, chunk{string(r), ""})
	}
	return out
}

func cutPoint(r []rune, max int) int {
	word, sentence := 0, 0
	for i := max; i > max/3; i-- {
		switch {
		case r[i-1] == '\n':
			return i
		case sentence == 0 && strings.ContainsRune("。！？", r[i-1]):
			sentence = i
		case sentence == 0 && i > 1 && unicode.IsSpace(r[i-1]) && strings.ContainsRune(".!?…", r[i-2]):
			sentence = i
		case word == 0 && unicode.IsSpace(r[i-1]):
			word = i
		}
	}
	if sentence > 0 {
		return sentence
	}
	if word > 0 {
		return word
	}
	return max
}
