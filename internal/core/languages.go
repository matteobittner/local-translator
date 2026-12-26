// Package core holds everything that is independent of the operating system:
// language list, language detection and the translation engine.
package core

import "strings"

// Language is one language the engine can translate from and into.
type Language struct {
	Code string `json:"code"`
	Name string `json:"name"` // shown in the user interface and used in the model prompt
	Main bool   `json:"main"` // one of the languages the user learns
}

// Languages lists the main languages first, then the rest alphabetically.
var Languages = []Language{
	{"de", "German", true},
	{"en", "English", true},
	{"es", "Spanish", true},
	{"it", "Italian", true},
	{"ja", "Japanese", true},
	{"ko", "Korean", true},
	{"nb", "Norwegian Bokmål", true},
	{"ru", "Russian", true},

	{"ar", "Arabic", false},
	{"bg", "Bulgarian", false},
	{"ca", "Catalan", false},
	{"zh", "Chinese", false},
	{"hr", "Croatian", false},
	{"cs", "Czech", false},
	{"da", "Danish", false},
	{"nl", "Dutch", false},
	{"et", "Estonian", false},
	{"fi", "Finnish", false},
	{"fr", "French", false},
	{"el", "Greek", false},
	{"he", "Hebrew", false},
	{"hi", "Hindi", false},
	{"hu", "Hungarian", false},
	{"is", "Icelandic", false},
	{"id", "Indonesian", false},
	{"lv", "Latvian", false},
	{"lt", "Lithuanian", false},
	{"fa", "Persian", false},
	{"pl", "Polish", false},
	{"pt", "Portuguese", false},
	{"ro", "Romanian", false},
	{"sr", "Serbian", false},
	{"sk", "Slovak", false},
	{"sl", "Slovenian", false},
	{"sv", "Swedish", false},
	{"th", "Thai", false},
	{"tr", "Turkish", false},
	{"uk", "Ukrainian", false},
	{"vi", "Vietnamese", false},
}

// Find returns the language for a code. "no" is accepted for Norwegian.
func Find(code string) (Language, bool) {
	code = strings.ToLower(code)
	if code == "no" {
		code = "nb"
	}
	for _, l := range Languages {
		if l.Code == code {
			return l, true
		}
	}
	return Language{}, false
}
