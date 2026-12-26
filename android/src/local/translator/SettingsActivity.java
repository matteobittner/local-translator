package local.translator;

import android.app.Activity;
import android.os.Bundle;
import android.text.InputType;
import android.view.View;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import java.util.Arrays;
import java.util.List;

/** The app's own screen: where Ollama runs, and which languages to use. */
public final class SettingsActivity extends Activity {
    private List<Language> languages;
    private LinearLayout page;
    private EditText host;
    private Spinner model, target, alternative;
    private TextView status;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        languages = Language.all(this);
        Settings settings = new Settings(this);
        int gap = Math.round(20 * getResources().getDisplayMetrics().density);
        page = new LinearLayout(this);
        page.setOrientation(LinearLayout.VERTICAL);
        page.setPadding(gap, gap, gap, gap);

        label("Your computer does the translating. Enter its address, for example 192.168.1.5 in your own Wi-Fi, "
                + "or its Tailscale address (100.…) to use it anywhere.");
        host = new EditText(this);
        host.setHint("Address of your computer");
        host.setSingleLine();
        host.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        host.setText(settings.host());
        page.addView(host);

        model = spinner("Model", Arrays.asList(Settings.MODEL_NAMES),
                Arrays.asList(Settings.MODELS).indexOf(settings.model()));
        target = spinner("Translate into", languages, Language.find(languages, settings.target()));
        alternative = spinner("If the text is already in that language, into", languages,
                Language.find(languages, settings.alternative()));

        Button test = new Button(this);
        test.setText("Test");
        test.setOnClickListener(v -> test());
        page.addView(test);
        status = label("");
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        label("To translate, select text in any app and choose “Local Translator” in the menu that appears. "
                + "It can be behind the three dots. Where it is missing, use Share.");

        ScrollView scroll = new ScrollView(this);
        scroll.addView(page);
        setContentView(scroll);
        if (settings.host().isEmpty()) host.requestFocus();
    }

    @Override protected void onPause() {
        super.onPause();
        save();
    }

    private void save() {
        new Settings(this).save(host.getText().toString(), Settings.MODELS[model.getSelectedItemPosition()],
                languages.get(target.getSelectedItemPosition()).code,
                languages.get(alternative.getSelectedItemPosition()).code);
    }

    private void test() {
        save();
        Settings settings = new Settings(this);
        if (settings.host().isEmpty()) {
            status.setText("Please enter the address first.");
            return;
        }
        status.setText("Testing…");
        new Thread(() -> {
            String result = "Everything is ready.";
            try {
                new Ollama(settings.host(), settings.model()).check();
            } catch (Ollama.Failure e) {
                result = e.getMessage();
            }
            String message = result;
            runOnUiThread(() -> status.setText(message));
        }).start();
    }

    private TextView label(String text) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setPadding(0, page.getPaddingTop() / 2, 0, 0);
        page.addView(view);
        return view;
    }

    private Spinner spinner(String title, List<?> items, int selected) {
        TextView label = label(title);
        Spinner view = new Spinner(this);
        view.setId(View.generateViewId());
        label.setLabelFor(view.getId());
        ArrayAdapter<?> adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_item, items);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        view.setAdapter(adapter);
        view.setSelection(Math.max(selected, 0));
        page.addView(view);
        return view;
    }
}
