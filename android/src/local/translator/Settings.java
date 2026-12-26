package local.translator;

import android.content.Context;
import android.content.SharedPreferences;

/** What the user has chosen; the languages start like those of the other apps. */
final class Settings {
    static final String[] MODELS = {"translategemma:4b", "translategemma:12b"};
    static final String[] MODEL_NAMES = {"4B (faster)", "12B (more accurate)"};
    private final SharedPreferences store;

    Settings(Context context) { store = context.getSharedPreferences("settings", Context.MODE_PRIVATE); }

    boolean onPhone() { return store.getBoolean("onPhone", true); }
    String host() { return store.getString("host", ""); }
    String model() { return store.getString("model", MODELS[0]); }
    String target() { return store.getString("target", "de"); }
    String alternative() { return store.getString("alternative", "en"); }

    void save(boolean onPhone, String host, String model, String target, String alternative) {
        store.edit().putBoolean("onPhone", onPhone).putString("host", host.trim()).putString("model", model)
                .putString("target", target).putString("alternative", alternative).apply();
    }
}
