package local.translator;

import android.content.Context;
import android.icu.util.ULocale;
import android.view.textclassifier.TextClassificationManager;
import android.view.textclassifier.TextLanguage;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.UncheckedIOException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.List;

final class Language {
    final String code, name;

    private Language(String code, String name) {
        this.code = code;
        this.name = name;
    }

    @Override public String toString() { return name; }

    /** The build takes the list from internal/core/languages.go. */
    static List<Language> all(Context context) {
        List<Language> all = new ArrayList<>();
        try (BufferedReader in = new BufferedReader(new InputStreamReader(
                context.getAssets().open("languages.txt"), StandardCharsets.UTF_8))) {
            for (String line; (line = in.readLine()) != null; ) {
                String[] parts = line.split("=");
                all.add(new Language(parts[0], parts[1]));
            }
        } catch (IOException e) {
            throw new UncheckedIOException(e); // part of the app, so it is always there
        }
        return all;
    }

    /** The position of a language in the list, or -1. */
    static int find(List<Language> all, String code) {
        for (int i = 0; i < all.size(); i++) if (all.get(i).code.equals(code)) return i;
        return -1;
    }

    /** Android detects the language on the phone itself. Not for the main thread. Returns -1 if unknown. */
    static int detect(Context context, List<Language> all, String text) {
        String start = text.substring(0, Math.min(text.length(), 1000)); // enough to tell
        TextLanguage result = context.getSystemService(TextClassificationManager.class)
                .getTextClassifier().detectLanguage(new TextLanguage.Request.Builder(start).build());
        for (int i = 0; i < result.getLocaleHypothesisCount(); i++) {
            ULocale locale = result.getLocale(i);
            int found = find(all, modern(locale.getLanguage()));
            if (found >= 0) return found;
        }
        return -1;
    }

    private static String modern(String code) {
        switch (code) {
            case "no": return "nb";
            case "iw": return "he";
            case "in": return "id";
            default: return code;
        }
    }
}
