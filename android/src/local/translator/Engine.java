package local.translator;

import android.content.Context;
import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.Proxy;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.function.Consumer;
import org.json.JSONException;
import org.json.JSONObject;

/** One translation, by the same rules as internal/core/engine.go. The model runs elsewhere. */
abstract class Engine {
    /** The message is written for the user. */
    static final class Failure extends Exception {
        Failure(String message) { super(message); }
    }

    private static final int MAX_CHARACTERS = 8000, PIECE = 1200;
    static final int CONTEXT = 4096, MAX_ANSWER = 2048;
    private volatile HttpURLConnection connection;
    private volatile boolean cancelled;

    static Engine create(Context context, Settings settings) {
        return settings.onPhone() ? new PhoneEngine(context) : new Ollama(settings.host(), settings.model());
    }

    /** Opens the stream with the model's answer to a prompt. */
    abstract HttpURLConnection ask(String prompt) throws Failure, JSONException;

    /** The next bit of text in a line of that stream. */
    abstract String content(JSONObject event);

    abstract boolean isLast(JSONObject event);

    void cancel() {
        cancelled = true;
        HttpURLConnection c = connection;
        if (c != null) new Thread(c::disconnect).start();
    }

    void translate(Language from, Language to, String text, Consumer<String> emit) throws Failure {
        String clean = text.replace("\r\n", "\n").trim();
        if (clean.isEmpty()) throw new Failure("No text is selected.");
        if (clean.codePointCount(0, clean.length()) > MAX_CHARACTERS) {
            throw new Failure("The text is too long (at most " + MAX_CHARACTERS + " characters).");
        }
        for (Splitter.Piece piece : Splitter.split(clean, PIECE)) {
            HttpURLConnection c = null;
            try {
                c = ask(prompt(from, to, piece.text));
                read(c, emit);
            } catch (IOException | JSONException e) {
                throw new Failure("The translation broke off. Please try again.");
            } finally {
                if (c != null) c.disconnect();
            }
            emit.accept(piece.separator);
        }
    }

    private void read(HttpURLConnection c, Consumer<String> emit) throws IOException, JSONException, Failure {
        BufferedReader in = new BufferedReader(new InputStreamReader(c.getInputStream(), StandardCharsets.UTF_8));
        String pending = ""; // trailing white space is held back until more text follows
        boolean started = false, done = false;
        for (String line; !done && (line = in.readLine()) != null; ) {
            int start = line.indexOf('{'); // llama.cpp puts "data: " in front
            if (start < 0) continue;
            JSONObject event = new JSONObject(line.substring(start));
            if (event.has("error")) throw new Failure("The model reports: " + event.get("error"));
            String s = pending + content(event);
            if (!started) s = s.replaceFirst("^\\s+", "");
            String text = s.replaceFirst("\\s+$", "");
            pending = s.substring(text.length());
            if (!text.isEmpty()) {
                started = true;
                emit.accept(text);
            }
            done = isLast(event);
        }
        if (!done) throw new Failure("The model stopped the translation early.");
    }

    /** TranslateGemma's official chat template, word for word. */
    private static String prompt(Language from, Language to, String text) {
        return String.format("You are a professional %1$s (%2$s) to %3$s (%4$s) translator. "
                + "Your goal is to accurately convey the meaning and nuances of the original %1$s text "
                + "while adhering to %3$s grammar, vocabulary, and cultural sensitivities.\n"
                + "Produce only the %3$s translation, without any additional explanations or commentary. "
                + "Please translate the following %1$s text into %3$s:\n\n\n%5$s",
                from.name, from.code, to.name, to.code, text.trim());
    }

    HttpURLConnection send(URL url, String password, JSONObject body) throws IOException, Failure {
        // No proxy: the text must go straight to the model.
        HttpURLConnection c = (HttpURLConnection) url.openConnection(Proxy.NO_PROXY);
        connection = c;
        if (cancelled) throw new Failure("Cancelled.");
        c.setInstanceFollowRedirects(false);
        c.setConnectTimeout(10_000);
        c.setReadTimeout(300_000); // the first translation loads the model
        c.setDoOutput(true);
        c.setRequestProperty("Content-Type", "application/json");
        if (password != null) c.setRequestProperty("Authorization", "Bearer " + password);
        try (OutputStream out = c.getOutputStream()) {
            out.write(body.toString().getBytes(StandardCharsets.UTF_8));
        }
        return c;
    }
}
