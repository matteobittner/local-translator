package local.translator;

import android.content.Context;
import java.io.File;
import java.io.IOException;
import java.net.HttpURLConnection;
import java.net.InetAddress;
import java.net.Proxy;
import java.net.ServerSocket;
import java.net.URL;
import java.util.UUID;
import org.json.JSONException;
import org.json.JSONObject;

/** Translates on the phone itself. llama.cpp runs beside the app and only answers to it. */
final class PhoneEngine extends Engine {
    private static final int SECONDS_TO_LOAD = 180;
    // Other apps could reach the port too, so every request needs this password.
    private static final String PASSWORD = UUID.randomUUID().toString();
    private static volatile Process server;
    private static int port;
    private final Context context;

    PhoneEngine(Context context) { this.context = context.getApplicationContext(); }

    @Override HttpURLConnection ask(String prompt) throws Failure, JSONException {
        try {
            start(context);
            HttpURLConnection c = send(url("/completion"), PASSWORD, new JSONObject()
                    .put("prompt", "<start_of_turn>user\n" + prompt + "<end_of_turn>\n<start_of_turn>model\n")
                    .put("stream", true).put("temperature", 0).put("n_predict", MAX_ANSWER));
            if (c.getResponseCode() == 200) return c;
            c.disconnect();
            throw new Failure("The model on the phone reports error " + c.getResponseCode() + ".");
        } catch (IOException e) {
            throw new Failure("The model on the phone stopped. The phone probably has too little free memory; "
                    + "close other apps and try again.");
        }
    }

    @Override String content(JSONObject event) { return event.optString("content"); }

    @Override boolean isLast(JSONObject event) { return event.optBoolean("stop"); }

    /** Stops the model, so that its file can be deleted. Does not wait for start(), which can take minutes. */
    static void stop() {
        Process running = server;
        server = null;
        if (running != null) running.destroy();
    }

    private static synchronized void start(Context context) throws IOException, Failure {
        Process running = server;
        if (running != null && running.isAlive()) return;
        File model = new Model(context).file();
        if (!model.exists()) throw new Failure("The model is not on the phone yet.");
        try (ServerSocket free = new ServerSocket(0, 1, InetAddress.getByName("127.0.0.1"))) {
            port = free.getLocalPort();
        }
        String folder = context.getApplicationInfo().nativeLibraryDir;
        // More threads than fast cores make a phone slower, and most have about four.
        int threads = Math.min(4, Runtime.getRuntime().availableProcessors());
        ProcessBuilder command = new ProcessBuilder(folder + "/libllama-server.so",
                "--model", model.getPath(), "--host", "127.0.0.1", "--port", "" + port, "--offline", "--no-ui",
                "--ctx-size", "" + CONTEXT, "--parallel", "1", "--cache-ram", "0", "--threads", "" + threads, "--poll", "0",
                "--sleep-idle-seconds", "120"); // gives the memory back two minutes after the last text
        command.environment().put("LD_LIBRARY_PATH", folder);
        command.environment().put("LLAMA_API_KEY", PASSWORD);
        command.directory(context.getCacheDir());
        command.redirectErrorStream(true).redirectOutput(new File(context.getCacheDir(), "engine.log"));
        running = command.start();
        server = running;
        for (int i = 0; i < SECONDS_TO_LOAD * 4 && running.isAlive(); i++) {
            if (isReady()) return;
            try {
                Thread.sleep(250);
            } catch (InterruptedException e) {
                break;
            }
        }
        stop();
        throw new Failure("The phone could not load the model. It probably has too little free memory; "
                + "close other apps and try again.");
    }

    private static boolean isReady() {
        try {
            HttpURLConnection c = (HttpURLConnection) url("/health").openConnection(Proxy.NO_PROXY);
            c.setConnectTimeout(1000);
            c.setReadTimeout(5000);
            boolean ready = c.getResponseCode() == 200;
            c.disconnect();
            return ready;
        } catch (IOException e) {
            return false; // not listening yet
        }
    }

    private static URL url(String path) throws IOException { return new URL("http", "127.0.0.1", port, path); }
}
