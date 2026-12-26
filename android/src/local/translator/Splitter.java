package local.translator;

import java.util.ArrayList;
import java.util.List;

/** Cuts long texts into pieces, by the same rules as internal/core/split.go. */
final class Splitter {
    static final class Piece {
        final String text, separator;

        Piece(String text, String separator) {
            this.text = text;
            this.separator = separator;
        }
    }

    private Splitter() {}

    static List<Piece> split(String text, int max) {
        List<Piece> pieces = new ArrayList<>();
        int start = 0;
        while (text.length() - start > max) {
            int cut = start + cutPoint(text.substring(start, start + max + 1), max);
            int end = cut, next = cut;
            while (end > start && Character.isWhitespace(text.charAt(end - 1))) end--;
            while (next < text.length() && Character.isWhitespace(text.charAt(next))) next++;
            pieces.add(new Piece(text.substring(start, end), text.substring(end, next)));
            start = next;
        }
        if (start < text.length()) pieces.add(new Piece(text.substring(start), ""));
        return pieces;
    }

    /** Prefers the end of a paragraph, then of a sentence, then of a word. */
    private static int cutPoint(String s, int max) {
        int word = 0, sentence = 0;
        for (int i = max; i > max / 3; i--) {
            char c = s.charAt(i - 1);
            boolean space = Character.isWhitespace(c);
            if (c == '\n') return i;
            if (sentence == 0 && ("。！？".indexOf(c) >= 0
                    || space && i > 1 && ".!?…".indexOf(s.charAt(i - 2)) >= 0)) sentence = i;
            if (word == 0 && space) word = i;
        }
        if (sentence > 0) return sentence;
        if (word > 0) return word;
        return Character.isLowSurrogate(s.charAt(max)) ? max - 1 : max; // never cut an emoji in half
    }
}
