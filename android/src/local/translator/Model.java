package local.translator;

import android.app.DownloadManager;
import android.content.Context;
import android.content.SharedPreferences;
import android.database.Cursor;
import android.net.Uri;
import java.io.File;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.security.GeneralSecurityException;
import java.security.MessageDigest;

/** The TranslateGemma 4B file on the phone. Android's own download service fetches it. */
final class Model {
    enum State { MISSING, DOWNLOADING, WAITING, DOWNLOADED, FAILED, READY }

    static final long SIZE = 2_489_909_760L;
    private static final String SHA256 = "81200d03e843d2ec1ece6eeafe7d13cb6e5211e1fcd336ade55790b683a08330";
    private static final String SOURCE = "https://huggingface.co/mradermacher/translategemma-4b-it-GGUF/resolve/"
            + "d37868f759d2f817a43d28dd80cf9f982ffa62fd/translategemma-4b-it.Q4_K_M.gguf";
    private final Context context;
    private final DownloadManager downloads;
    private final SharedPreferences store;
    int percent; // of the running download, as of the last call of state()

    Model(Context context) {
        this.context = context;
        downloads = context.getSystemService(DownloadManager.class);
        store = context.getSharedPreferences("model", Context.MODE_PRIVATE);
    }

    /** Exists only once the download is complete and checked. */
    File file() { return new File(context.getExternalFilesDir(null), "model.gguf"); }

    private File unchecked() { return new File(context.getExternalFilesDir(null), "model.part"); }

    boolean hasSpace() { return file().getParentFile().getUsableSpace() > SIZE + 500_000_000L; }

    void download() {
        cancel();
        long id = downloads.enqueue(new DownloadManager.Request(Uri.parse(SOURCE))
                .setTitle("Local Translator: model")
                .setAllowedOverMetered(false)
                .setDestinationUri(Uri.fromFile(unchecked())));
        store.edit().putLong("download", id).apply();
    }

    /** Also removes the unfinished file. */
    void cancel() {
        long id = store.getLong("download", -1);
        if (id >= 0) downloads.remove(id);
        store.edit().remove("download").apply();
        unchecked().delete();
    }

    void delete() {
        PhoneEngine.stop();
        file().delete();
    }

    State state() {
        if (file().exists()) return State.READY;
        long id = store.getLong("download", -1);
        if (id < 0) return State.MISSING;
        try (Cursor c = downloads.query(new DownloadManager.Query().setFilterById(id))) {
            if (c == null || !c.moveToFirst()) return State.FAILED;
            long done = c.getLong(c.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR));
            percent = (int) (done * 100 / SIZE);
            switch (c.getInt(c.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))) {
                case DownloadManager.STATUS_SUCCESSFUL: return State.DOWNLOADED;
                case DownloadManager.STATUS_FAILED: return State.FAILED;
                case DownloadManager.STATUS_RUNNING: return State.DOWNLOADING;
                default: return State.WAITING;
            }
        }
    }

    /** Accepts the download only if it is exactly the expected file. Takes a while. */
    boolean verify() {
        try (InputStream in = new FileInputStream(unchecked())) {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            byte[] buffer = new byte[1 << 20];
            for (int n; (n = in.read(buffer)) > 0; ) digest.update(buffer, 0, n);
            StringBuilder hex = new StringBuilder();
            for (byte b : digest.digest()) hex.append(String.format("%02x", b));
            boolean ok = hex.toString().equals(SHA256) && unchecked().renameTo(file());
            cancel(); // tidies up in both cases
            return ok;
        } catch (IOException | GeneralSecurityException e) {
            cancel();
            return false;
        }
    }
}
