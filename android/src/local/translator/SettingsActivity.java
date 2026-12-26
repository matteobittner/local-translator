package local.translator;

import android.app.Activity;
import android.app.ActivityManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.view.View;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import java.util.Arrays;
import java.util.List;

/** The app's own screen: where the model runs, and which languages to use. */
public final class SettingsActivity extends Activity {
    private static final long ENOUGH_MEMORY = 7_000_000_000L; // phones sold with 8 GB report a little less
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable refresh = this::showModel;
    private List<Language> languages;
    private int gap;
    private LinearLayout page, phone, computer;
    private Spinner place, model, target, alternative;
    private Model file;
    private TextView modelStatus, status;
    private Button modelButton;
    private EditText host;
    private boolean verifying, failed;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        languages = Language.all(this);
        file = new Model(this);
        Settings settings = new Settings(this);
        gap = Math.round(20 * getResources().getDisplayMetrics().density);
        page = column();
        page.setPadding(gap, gap, gap, gap);

        place = spinner(page, "Translate on", Arrays.asList("This phone", "My computer"), settings.onPhone() ? 0 : 1);
        phone = column();
        page.addView(phone);
        computer = column();
        page.addView(computer);
        buildPhone();
        buildComputer(settings);
        target = spinner(page, "Translate into", languages, Language.find(languages, settings.target()));
        alternative = spinner(page, "If the text is already in that language, into", languages,
                Language.find(languages, settings.alternative()));
        label(page, "To translate, select text in any app and choose “Local Translator” in the menu that appears. "
                + "It can be behind the three dots. Where it is missing, use Share.");

        place.setOnItemSelectedListener(new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                phone.setVisibility(position == 0 ? View.VISIBLE : View.GONE);
                computer.setVisibility(position == 0 ? View.GONE : View.VISIBLE);
            }

            @Override public void onNothingSelected(AdapterView<?> parent) {}
        });
        ScrollView scroll = new ScrollView(this);
        scroll.addView(page);
        setContentView(scroll);
    }

    private void buildPhone() {
        ActivityManager.MemoryInfo memory = new ActivityManager.MemoryInfo();
        getSystemService(ActivityManager.class).getMemoryInfo(memory);
        label(phone, "Everything stays on this phone and works without internet. The model is downloaded once "
                + "(2.5 GB, only over Wi-Fi). It is subject to the Gemma Terms of Use: ai.google.dev/gemma/terms"
                + (memory.totalMem < ENOUGH_MEMORY
                ? "\n\nThis phone has little memory for it. It may be slow or not work." : ""));
        modelStatus = label(phone, "");
        modelButton = button(phone);
        modelButton.setOnClickListener(v -> changeModel());
    }

    private void buildComputer(Settings settings) {
        label(computer, "Your computer translates with Ollama. Connect both with the free app Tailscale and enter "
                + "the computer's Tailscale address (100.…). The steps are on the project page.");
        host = new EditText(this);
        host.setHint("Address of your computer");
        host.setSingleLine();
        host.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI);
        host.setText(settings.host());
        computer.addView(host);
        model = spinner(computer, "Model", Arrays.asList(Settings.MODEL_NAMES),
                Arrays.asList(Settings.MODELS).indexOf(settings.model()));
        Button test = button(computer);
        test.setText("Test");
        test.setOnClickListener(v -> test());
        status = label(computer, "");
        status.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
    }

    @Override protected void onResume() {
        super.onResume();
        showModel();
    }

    @Override protected void onPause() {
        super.onPause();
        handler.removeCallbacks(refresh);
        save();
    }

    private void save() {
        new Settings(this).save(place.getSelectedItemPosition() == 0, host.getText().toString(),
                Settings.MODELS[model.getSelectedItemPosition()],
                languages.get(target.getSelectedItemPosition()).code,
                languages.get(alternative.getSelectedItemPosition()).code);
    }

    /** Shows how far the model is, again every second while something is going on. */
    private void showModel() {
        handler.removeCallbacks(refresh);
        if (verifying) return;
        Model.State state = file.state();
        modelButton.setEnabled(state != Model.State.DOWNLOADED);
        switch (state) {
            case READY:
                show("The model is ready.", "Delete model");
                return;
            case MISSING:
                show(failed ? "The download did not work. Please try again." : "The model is not on the phone yet.",
                        "Download model");
                return;
            case FAILED:
                file.cancel();
                failed = true;
                showModel();
                return;
            case DOWNLOADED:
                verify();
                return;
            default:
                show(state == Model.State.WAITING ? "Waiting for Wi-Fi… " + file.percent + " %"
                        : "Downloading: " + file.percent + " %. You can leave the app meanwhile.", "Cancel");
                handler.postDelayed(refresh, 1000);
        }
    }

    private void show(String text, String action) {
        modelStatus.setText(text);
        modelButton.setText(action);
    }

    private void verify() {
        verifying = true;
        show("Checking the download…", "Cancel");
        new Thread(() -> {
            boolean ok = file.verify();
            runOnUiThread(() -> {
                verifying = false;
                failed = !ok;
                showModel();
            });
        }).start();
    }

    private void changeModel() {
        failed = false;
        switch (file.state()) {
            case READY:
                file.delete();
                break;
            case MISSING:
                if (!file.hasSpace()) {
                    modelStatus.setText("The phone needs 3 GB of free space for the model.");
                    return;
                }
                file.download();
                break;
            default:
                file.cancel();
        }
        showModel();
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
            } catch (Engine.Failure e) {
                result = e.getMessage();
            }
            String message = result;
            runOnUiThread(() -> status.setText(message));
        }).start();
    }

    private LinearLayout column() {
        LinearLayout view = new LinearLayout(this);
        view.setOrientation(LinearLayout.VERTICAL);
        return view;
    }

    private TextView label(LinearLayout parent, String text) {
        TextView view = new TextView(this);
        view.setText(text);
        view.setPadding(0, gap / 2, 0, 0);
        parent.addView(view);
        return view;
    }

    private Button button(LinearLayout parent) {
        Button view = new Button(this);
        parent.addView(view);
        return view;
    }

    private Spinner spinner(LinearLayout parent, String title, List<?> items, int selected) {
        TextView label = label(parent, title);
        Spinner view = new Spinner(this);
        view.setId(View.generateViewId());
        label.setLabelFor(view.getId());
        ArrayAdapter<?> adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_item, items);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        view.setAdapter(adapter);
        view.setSelection(Math.max(selected, 0));
        parent.addView(view);
        return view;
    }
}
