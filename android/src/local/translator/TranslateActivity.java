package local.translator;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Intent;
import android.os.Bundle;
import android.speech.tts.TextToSpeech;
import android.speech.tts.Voice;
import android.view.View;
import android.widget.AdapterView;
import android.widget.ArrayAdapter;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.Spinner;
import android.widget.TextView;
import android.widget.Toast;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

/** The small window with the translation, opened from the menu of selected text. */
public final class TranslateActivity extends Activity {
    private List<Language> languages;
    private Settings settings;
    private String text = "";
    private Spinner from, to; // "from" starts with an extra entry for "not known yet"
    private TextView result;
    private Button copy, read, replace;
    private TextToSpeech speech; // created on the first use
    private boolean speechReady;
    private Engine running;
    private int shownFrom = -1, shownTo = -1; // positions of the translation on screen

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        languages = Language.all(this);
        settings = new Settings(this);
        Intent intent = getIntent();
        CharSequence selected = intent.getCharSequenceExtra(
                Intent.ACTION_SEND.equals(intent.getAction()) ? Intent.EXTRA_TEXT : Intent.EXTRA_PROCESS_TEXT);
        if (selected != null) text = selected.toString();
        boolean editable = Intent.ACTION_PROCESS_TEXT.equals(intent.getAction())
                && !intent.getBooleanExtra(Intent.EXTRA_PROCESS_TEXT_READONLY, false);
        buildWindow(editable);
        start();
    }

    @Override protected void onStop() {
        super.onStop();
        if (speech != null) speech.stop();
    }

    @Override protected void onDestroy() {
        super.onDestroy();
        if (running != null) running.cancel();
        if (speech != null) speech.shutdown();
    }

    private void buildWindow(boolean editable) {
        int gap = Math.round(16 * getResources().getDisplayMetrics().density);
        LinearLayout.LayoutParams half = new LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1);
        List<Object> sources = new ArrayList<>(languages);
        sources.add(0, "Detect…");
        from = spinner(sources, "From");
        to = spinner(languages, "Into");
        LinearLayout choice = new LinearLayout(this);
        choice.addView(from, half);
        choice.addView(to, half);

        result = new TextView(this);
        result.setTextSize(18);
        result.setTextIsSelectable(true);
        result.setPadding(gap / 2, gap, gap / 2, gap);
        ScrollView scroll = new ScrollView(this);
        scroll.addView(result);

        copy = button("Copy", v -> {
            getSystemService(ClipboardManager.class)
                    .setPrimaryClip(ClipData.newPlainText("Translation", result.getText().toString()));
            finish();
        });
        read = button("Read aloud", v -> readAloud());
        replace = button("Replace", v -> {
            setResult(RESULT_OK, new Intent().putExtra(Intent.EXTRA_PROCESS_TEXT, inPlace(result.getText().toString())));
            finish();
        });
        replace.setVisibility(editable ? View.VISIBLE : View.GONE);
        LinearLayout buttons = new LinearLayout(this);
        buttons.addView(copy, half);
        buttons.addView(read, half);
        buttons.addView(replace, half);

        LinearLayout window = new LinearLayout(this);
        window.setOrientation(LinearLayout.VERTICAL);
        window.setPadding(gap, gap, gap, gap);
        window.addView(choice);
        window.addView(scroll, new LinearLayout.LayoutParams(LinearLayout.LayoutParams.MATCH_PARENT, 0, 1));
        window.addView(buttons);
        setContentView(window);
        getWindow().setLayout(LinearLayout.LayoutParams.MATCH_PARENT,
                getResources().getDisplayMetrics().heightPixels / 2);
    }

    private void start() {
        if (settings.onPhone() ? !new Model(this).file().exists() : settings.host().isEmpty()) {
            finished("Please open the Local Translator app once to set it up.", false);
            return;
        }
        if (text.trim().isEmpty()) {
            finished("No text is selected.", false);
            return;
        }
        working();
        new Thread(() -> {
            int detected = Language.detect(this, languages, text);
            runOnUiThread(() -> choose(detected));
        }).start();
    }

    /** A text that is already in the target language goes into the alternative one. */
    private void choose(int detected) {
        if (isDestroyed()) return;
        int target = Language.find(languages, settings.target());
        if (detected == target) target = Language.find(languages, settings.alternative());
        from.setSelection(detected + 1);
        to.setSelection(target);
        translate(detected, target);
        AdapterView.OnItemSelectedListener changed = new AdapterView.OnItemSelectedListener() {
            @Override public void onItemSelected(AdapterView<?> parent, View view, int position, long id) {
                int source = from.getSelectedItemPosition() - 1, target = to.getSelectedItemPosition();
                // Android also reports the choice made above, which is already running.
                if (source != shownFrom || target != shownTo) translate(source, target);
            }

            @Override public void onNothingSelected(AdapterView<?> parent) {}
        };
        from.setOnItemSelectedListener(changed);
        to.setOnItemSelectedListener(changed);
    }

    private void translate(int source, int target) {
        shownFrom = source;
        shownTo = target;
        if (running != null) running.cancel();
        running = null;
        if (speech != null) speech.stop();
        if (source < 0) {
            finished("The language was not recognised. Please choose it above.", false);
            return;
        }
        if (source == target) {
            finished("The text is already in " + languages.get(source).name + ".", false);
            return;
        }
        working();
        Engine request = Engine.create(this, settings);
        running = request;
        StringBuffer translation = new StringBuffer();
        new Thread(() -> {
            String failure = null;
            try {
                request.translate(languages.get(source), languages.get(target), text, part -> {
                    String soFar = translation.append(part).toString();
                    runOnUiThread(() -> { if (running == request) result.setText(soFar); });
                });
            } catch (Engine.Failure e) {
                failure = e.getMessage();
            }
            String message = failure == null ? translation.toString() : failure;
            boolean ok = failure == null;
            runOnUiThread(() -> { if (running == request) finished(message, ok); });
        }).start();
    }

    /** A second tap stops. */
    private void readAloud() {
        if (speech == null) {
            // Posted, because Android can report a failure before "speech" is set.
            speech = new TextToSpeech(this, status -> read.post(() -> {
                if (isDestroyed()) return;
                speechReady = status == TextToSpeech.SUCCESS;
                if (speechReady) {
                    speak();
                } else {
                    speech.shutdown();
                    speech = null; // the next tap tries again
                    tell("This phone cannot read texts aloud. Please check Text-to-speech in the Android settings.");
                }
            }));
        } else if (!speechReady) {
            return; // still starting
        } else if (speech.isSpeaking()) {
            speech.stop();
        } else {
            speak();
        }
    }

    private void speak() {
        if (!read.isEnabled()) return; // another translation has started
        Language language = languages.get(shownTo);
        Voice voice = voice(new Locale(language.code));
        if (voice == null || speech.setVoice(voice) != TextToSpeech.SUCCESS) {
            tell("There is no offline voice for " + language.name
                    + ". You can download voices in the Android settings under Text-to-speech.");
            return;
        }
        // Android refuses more than 4000 characters at once.
        for (Splitter.Piece piece : Splitter.split(result.getText().toString(), 1200)) {
            speech.speak(piece.text, TextToSpeech.QUEUE_ADD, null, "translation");
        }
    }

    /** Only voices on the phone itself: the text must not go to the internet. */
    private Voice voice(Locale locale) {
        speech.setLanguage(locale);
        Voice usual = speech.getVoice();
        if (fits(usual, locale)) return usual;
        List<Voice> all = new ArrayList<>();
        if (speech.getVoices() != null) all.addAll(speech.getVoices());
        for (Voice voice : all) if (fits(voice, locale)) return voice;
        return null;
    }

    private static boolean fits(Voice voice, Locale locale) {
        return voice != null && !voice.isNetworkConnectionRequired()
                && !voice.getFeatures().contains(TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED)
                // Some phones write "deu" instead of "de".
                && voice.getLocale().getISO3Language().equals(locale.getISO3Language());
    }

    private void tell(String message) {
        Toast.makeText(this, message, Toast.LENGTH_LONG).show();
    }

    /** Keeps the spaces and line breaks around the selected text, so words do not stick together. */
    private String inPlace(String translation) {
        String rest = text.replaceFirst("^\\s+", "");
        return text.substring(0, text.length() - rest.length()) + translation
                + rest.substring(rest.replaceFirst("\\s+$", "").length());
    }

    private void working() {
        finished("Translating…", false);
    }

    private void finished(String message, boolean ok) {
        result.setText(message);
        copy.setEnabled(ok);
        read.setEnabled(ok);
        replace.setEnabled(ok);
    }

    private Spinner spinner(List<?> items, String description) {
        Spinner view = new Spinner(this);
        view.setContentDescription(description);
        ArrayAdapter<?> adapter = new ArrayAdapter<>(this, android.R.layout.simple_spinner_item, items);
        adapter.setDropDownViewResource(android.R.layout.simple_spinner_dropdown_item);
        view.setAdapter(adapter);
        return view;
    }

    private Button button(String title, View.OnClickListener action) {
        Button view = new Button(this, null, android.R.attr.borderlessButtonStyle);
        view.setText(title);
        view.setOnClickListener(action);
        return view;
    }
}
