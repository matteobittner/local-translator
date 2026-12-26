// Package core holds everything that is independent of the operating system:
// language list, language detection and the translation engine.
package core

import "strings"

// Language is one language the engine can translate from and into.
type Language struct {
	Code    string `json:"code"`
	Name    string `json:"name"` // German name, shown in the user interface
	English string `json:"-"`    // name used in the model prompt
	Main    bool   `json:"main"` // one of the languages the user learns
}

// Languages lists the main languages first, then the rest alphabetically.
var Languages = []Language{
	{"de", "Deutsch", "German", true},
	{"en", "Englisch", "English", true},
	{"es", "Spanisch", "Spanish", true},
	{"it", "Italienisch", "Italian", true},
	{"ja", "Japanisch", "Japanese", true},
	{"ko", "Koreanisch", "Korean", true},
	{"nb", "Norwegisch", "Norwegian Bokmål", true},
	{"ru", "Russisch", "Russian", true},

	{"ar", "Arabisch", "Arabic", false},
	{"bg", "Bulgarisch", "Bulgarian", false},
	{"zh", "Chinesisch", "Chinese", false},
	{"da", "Dänisch", "Danish", false},
	{"et", "Estnisch", "Estonian", false},
	{"fi", "Finnisch", "Finnish", false},
	{"fr", "Französisch", "French", false},
	{"el", "Griechisch", "Greek", false},
	{"he", "Hebräisch", "Hebrew", false},
	{"hi", "Hindi", "Hindi", false},
	{"id", "Indonesisch", "Indonesian", false},
	{"is", "Isländisch", "Icelandic", false},
	{"ca", "Katalanisch", "Catalan", false},
	{"hr", "Kroatisch", "Croatian", false},
	{"lv", "Lettisch", "Latvian", false},
	{"lt", "Litauisch", "Lithuanian", false},
	{"nl", "Niederländisch", "Dutch", false},
	{"fa", "Persisch", "Persian", false},
	{"pl", "Polnisch", "Polish", false},
	{"pt", "Portugiesisch", "Portuguese", false},
	{"ro", "Rumänisch", "Romanian", false},
	{"sv", "Schwedisch", "Swedish", false},
	{"sr", "Serbisch", "Serbian", false},
	{"sk", "Slowakisch", "Slovak", false},
	{"sl", "Slowenisch", "Slovenian", false},
	{"th", "Thailändisch", "Thai", false},
	{"cs", "Tschechisch", "Czech", false},
	{"tr", "Türkisch", "Turkish", false},
	{"uk", "Ukrainisch", "Ukrainian", false},
	{"hu", "Ungarisch", "Hungarian", false},
	{"vi", "Vietnamesisch", "Vietnamese", false},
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
