package local.translator;

import java.io.IOException;
import java.net.HttpURLConnection;
import java.net.MalformedURLException;
import java.net.URL;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Translates with Ollama on the user's own computer. */
final class Ollama extends Engine {
    private final String host, model;

    Ollama(String host, String model) {
        this.host = host.trim();
        this.model = model;
    }

    void check() throws Failure {
        try {
            post("/api/show", new JSONObject().put("model", model)).disconnect();
        } catch (JSONException e) {
            throw new Failure(e.getMessage());
        }
    }

    @Override HttpURLConnection ask(String prompt) throws Failure, JSONException {
        return post("/api/chat", new JSONObject()
                .put("model", model)
                .put("messages", new JSONArray().put(new JSONObject().put("role", "user").put("content", prompt)))
                .put("stream", true)
                .put("keep_alive", "10m")
                .put("options", new JSONObject()
                        .put("temperature", 0).put("num_ctx", CONTEXT).put("num_predict", MAX_ANSWER)));
    }

    @Override String content(JSONObject event) {
        JSONObject message = event.optJSONObject("message");
        return message == null ? "" : message.optString("content");
    }

    @Override boolean isLast(JSONObject event) { return event.optBoolean("done"); }

    private HttpURLConnection post(String path, JSONObject body) throws Failure {
        int status;
        HttpURLConnection c;
        try {
            c = send(url(path), null, body);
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
