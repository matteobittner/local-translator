package local.translator;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.MalformedURLException;
import java.net.Proxy;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.function.Consumer;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** One request to the user's own Ollama, by the same rules as internal/core/engine.go. */
final class Ollama {
    /** The message is written for the user. */
    static final class Failure extends Exception {
        Failure(String message) { super(message); }
    }

    private static final int MAX_CHARACTERS = 8000, PIECE = 1200;
    private final String host, model;
    private volatile HttpURLConnection connection;
    private volatile boolean cancelled;

    Ollama(String host, String model) {
        this.host = host.trim();
        this.model = model;
    }

    void cancel() {
        cancelled = true;
        HttpURLConnection c = connection;
        if (c != null) new Thread(c::disconnect).start();
    }

    void check() throws Failure {
        try {
            post("/api/show", new JSONObject().put("model", model)).disconnect();
        } catch (JSONException e) {
            throw new Failure(e.getMessage());
        }
    }

    void translate(Language from, Language to, String text, Consumer<String> emit) throws Failure {
        String clean = text.replace("\r\n", "\n").trim();
        if (clean.isEmpty()) throw new Failure("No text is selected.");
        if (clean.codePointCount(0, clean.length()) > MAX_CHARACTERS) {
            throw new Failure("The text is too long (at most " + MAX_CHARACTERS + " characters).");
        }
        for (Splitter.Piece piece : Splitter.split(clean, PIECE)) {
            translatePiece(from, to, piece.text, emit);
            emit.accept(piece.separator);
        }
    }

    private void translatePiece(Language from, Language to, String text, Consumer<String> emit) throws Failure {
        HttpURLConnection c = null;
        try {
            c = post("/api/chat", new JSONObject()
                    .put("model", model)
                    .put("messages", new JSONArray().put(new JSONObject()
                            .put("role", "user").put("content", prompt(from, to, text))))
                    .put("stream", true)
                    .put("keep_alive", "10m")
                    .put("options", new JSONObject()
                            .put("temperature", 0).put("num_ctx", 4096).put("num_predict", 2048)));
            read(c.getInputStream(), emit);
        } catch (IOException | JSONException e) {
            throw new Failure("The connection to Ollama broke off. Please try again.");
        } finally {
            if (c != null) c.disconnect();
        }
    }

    private static void read(InputStream body, Consumer<String> emit) throws IOException, JSONException, Failure {
        BufferedReader in = new BufferedReader(new InputStreamReader(body, StandardCharsets.UTF_8));
        String pending = ""; // trailing white space is held back until more text follows
        boolean started = false, done = false;
        for (String line; !done && (line = in.readLine()) != null; ) {
            if (line.trim().isEmpty()) continue;
            JSONObject event = new JSONObject(line);
            if (event.has("error")) throw new Failure("Ollama reports: " + event.getString("error"));
            JSONObject message = event.optJSONObject("message");
            String s = pending + (message == null ? "" : message.optString("content"));
            if (!started) s = s.replaceFirst("^\\s+", "");
            String text = s.replaceFirst("\\s+$", "");
            pending = s.substring(text.length());
            if (!text.isEmpty()) {
                started = true;
                emit.accept(text);
            }
            done = event.optBoolean("done");
        }
        if (!done) throw new Failure("Ollama stopped the translation early.");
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

    private HttpURLConnection post(String path, JSONObject body) throws Failure {
        int status;
        HttpURLConnection c;
        try {
            // No proxy: the text must go straight to the user's own computer.
            c = (HttpURLConnection) url(path).openConnection(Proxy.NO_PROXY);
            connection = c;
            if (cancelled) throw new Failure("Cancelled.");
            c.setInstanceFollowRedirects(false);
            c.setConnectTimeout(10_000);
            c.setReadTimeout(300_000); // the first translation loads the model
            c.setDoOutput(true);
            c.setRequestProperty("Content-Type", "application/json");
            try (OutputStream out = c.getOutputStream()) {
                out.write(body.toString().getBytes(StandardCharsets.UTF_8));
            }
            status = c.getResponseCode();
        } catch (MalformedURLException e) {
            throw new Failure("This is not a valid address: " + host);
        } catch (IOException e) {
            throw new Failure("Ollama does not answer at " + host + ". Is the computer on, and is the phone "
                    + "in the same Wi-Fi or connected through Tailscale?");
        }
        if (status == 200) return c;
        c.disconnect();
        if (status == 404) throw new Failure("The model " + model + " is not installed on your computer yet.");
        if (status == 403) throw new Failure("Ollama refuses this address. Please enter the number (such as 100.64.0.1), not the name.");
        throw new Failure("Ollama reports error " + status + ".");
    }

    /** "192.168.1.5" is enough: http and Ollama's port are added. */
    private URL url(String path) throws MalformedURLException {
        URL u = new URL(host.contains("://") ? host : "http://" + host);
        boolean http = u.getProtocol().equals("http");
        if (u.getHost().isEmpty() || !http && !u.getProtocol().equals("https")) throw new MalformedURLException();
        return new URL(u.getProtocol(), u.getHost(), u.getPort() < 0 && http ? 11434 : u.getPort(), path);
    }
}
