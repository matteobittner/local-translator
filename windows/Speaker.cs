using System;
using System.Collections;
using System.Globalization;

/// Reads texts aloud with the voices of Windows, which work without internet.
static class Speaker
{
    private static dynamic voice;

    private static dynamic Create(string name) { return Activator.CreateInstance(Type.GetTypeFromProgID(name, true)); }

    /// Returns false if Windows has no voice for the language.
    public static bool Speak(string text, string language)
    {
        var found = Find(language);
        if (found == null) return false;
        if (voice == null) voice = Create("SAPI.SpVoice");
        voice.Voice = found;
        voice.Speak(text, 1 | 2 | 16); // in the background, instead of the last text, not XML
        return true;
    }

    public static bool IsSpeaking { get { return voice != null && (int)voice.Status.RunningState == 2; } }

    public static void Stop()
    {
        if (IsSpeaking) voice.Speak("", 1 | 2);
    }

    // The voices added in the settings of Windows are only in the first place.
    private static dynamic Find(string language)
    {
        foreach (var place in new[] { "Speech_OneCore", "Speech" })
        {
            try
            {
                var category = Create("SAPI.SpObjectTokenCategory");
                category.SetId(@"HKEY_LOCAL_MACHINE\SOFTWARE\Microsoft\" + place + @"\Voices", false);
                foreach (dynamic token in (IEnumerable)category.EnumerateTokens())
                    if (Language(token) == language) return token;
            }
            catch (System.Runtime.InteropServices.COMException) { } // this place does not exist
        }
        return null;
    }

    private static string Language(dynamic token)
    {
        try
        {
            var id = ((string)token.GetAttribute("Language")).Split(';')[0]; // such as "409;9"
            return new CultureInfo(int.Parse(id, NumberStyles.HexNumber)).TwoLetterISOLanguageName;
        }
        catch (Exception) { return ""; } // a voice with a broken entry must not hide the others
    }
}
