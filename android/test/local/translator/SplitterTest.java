package local.translator;

import java.util.List;

/** Run by `./release.sh android`, without a test library. */
final class SplitterTest {
    public static void main(String[] args) {
        cuts("short", 20, "short");
        cuts("First one. Second sentence here", 20, "First one.", "Second sentence here");
        cuts("A paragraph\n\nanother one. End", 20, "A paragraph", "another one. End");
        cuts("今日は。明日は雨です", 6, "今日は。", "明日は雨です");
        cuts("aaaaa😀bbb", 6, "aaaaa", "😀bbb");
    }

    private static void cuts(String text, int max, String... expected) {
        List<Splitter.Piece> pieces = Splitter.split(text, max);
        StringBuilder joined = new StringBuilder();
        for (Splitter.Piece p : pieces) joined.append(p.text).append(p.separator);
        check(joined.toString().equals(text), "lost text: " + joined);
        check(pieces.size() == expected.length, text + " gave " + pieces.size() + " pieces");
        for (int i = 0; i < expected.length; i++) {
            check(pieces.get(i).text.equals(expected[i]), "got: " + pieces.get(i).text);
        }
    }

    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
    }
}
