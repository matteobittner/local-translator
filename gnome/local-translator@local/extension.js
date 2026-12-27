import Clutter from 'gi://Clutter';
import Gio from 'gi://Gio';
import GLib from 'gi://GLib';
import Meta from 'gi://Meta';
import Pango from 'gi://Pango';
import Shell from 'gi://Shell';
import St from 'gi://St';

import {Extension} from 'resource:///org/gnome/shell/extensions/extension.js';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';
import * as PanelMenu from 'resource:///org/gnome/shell/ui/panelMenu.js';
import * as PopupMenu from 'resource:///org/gnome/shell/ui/popupMenu.js';

Gio._promisify(Gio.Subprocess.prototype, 'communicate_utf8_async');
Gio._promisify(Gio.DataInputStream.prototype, 'read_line_async');
Gio._promisify(Gio.OutputStream.prototype, 'write_all_async');
Gio._promisify(Gio.OutputStream.prototype, 'close_async');

const ICON = 'accessories-dictionary-symbolic';
const SETTLE_MS = 250; // wait until the selection stops changing
const HIDE_MS = 6000;
const MODELS = {
    'translategemma:4b': 'Model 4B (Faster)',
    'translategemma:12b': 'Model 12B (More Accurate)',
};

export default class LocalTranslatorExtension extends Extension {
    enable() {
        this._settings = this.getSettings();
        this._languages = [];
        this._cancellable = new Gio.Cancellable();
        this._loadLanguages(this._cancellable).catch(e => {
            if (!e.matches?.(Gio.IOErrorEnum, Gio.IOErrorEnum.CANCELLED))
                console.error(`local-translator: ${e.message}`);
        });

        this._buildIndicator();
        this._buildButton();
        this._buildPopup();

        this._selection = global.display.get_selection();
        this._ownerId = this._selection.connect('owner-changed',
            (_s, type, source) => this._onSelection(type, source));
        Main.wm.addKeybinding('shortcut', this._settings,
            Meta.KeyBindingFlags.IGNORE_AUTOREPEAT, Shell.ActionMode.NORMAL,
            () => this._translateSelection());
    }

    disable() {
        Main.wm.removeKeybinding('shortcut');
        this._selection.disconnect(this._ownerId);
        this._clearTimers();
        this._stop();
        this._cancellable.cancel();
        this._menuManager.removeMenu(this._popup);
        this._popup.destroy();
        this._anchor.destroy();
        this._button.destroy();
        this._indicator.destroy();
        this._settings = this._selection = this._cancellable = this._run = null;
        this._popup = this._anchor = this._button = this._indicator = null;
        this._menuManager = this._languages = null;
        this._from = this._to = this._result = this._copy = this._read = null;
    }

    // --- building -----------------------------------------------------------

    _buildIndicator() {
        this._indicator = new PanelMenu.Button(0.5, 'Local Translator');
        this._indicator.add_child(new St.Icon({icon_name: ICON, style_class: 'system-status-icon'}));

        const now = new PopupMenu.PopupMenuItem('Translate Selection');
        now.connect('activate', () => this._translateSelection());
        const toggle = new PopupMenu.PopupSwitchMenuItem('Show Button Next to Selected Text',
            this._settings.get_boolean('show-button'));
        toggle.connect('toggled', (_i, on) => {
            this._settings.set_boolean('show-button', on);
            if (!on)
                this._hideButton();
        });
        this._indicator.menu.addMenuItem(now);
        this._indicator.menu.addMenuItem(toggle);
        this._indicator.menu.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());
        const items = Object.entries(MODELS).map(([model, title]) => {
            const item = new PopupMenu.PopupMenuItem(title);
            item.connect('activate', () => this._settings.set_string('model', model));
            this._indicator.menu.addMenuItem(item);
            return [model, item];
        });
        this._indicator.menu.connect('open-state-changed', (_m, open) => {
            if (!open)
                return;
            for (const [model, item] of items) {
                item.setOrnament(model === this._model()
                    ? PopupMenu.Ornament.CHECK : PopupMenu.Ornament.NONE);
            }
        });
        Main.panel.addToStatusArea(this.uuid, this._indicator);
    }

    _buildButton() {
        this._button = new St.Button({
            style_class: 'local-translator-button',
            child: new St.Icon({icon_name: ICON}),
            accessible_name: 'Translate',
            visible: false,
        });
        this._button.connect('clicked', () => this._translateSelection());
        Main.layoutManager.addTopChrome(this._button);
    }

    _buildPopup() {
        // The popup points at this invisible spot.
        this._anchor = new St.Widget({width: 1, height: 1, opacity: 0, reactive: false});
        Main.layoutManager.addTopChrome(this._anchor);
        this._popup = new PopupMenu.PopupMenu(this._anchor, 0.1, St.Side.TOP);
        this._popup.actor.add_style_class_name('local-translator-popup');
        this._popup.actor.hide();
        Main.uiGroup.add_child(this._popup.actor);
        this._menuManager = new PopupMenu.PopupMenuManager(this._anchor);
        this._menuManager.addMenu(this._popup);
        this._popup.connect('open-state-changed', (_m, open) => {
            if (!open)
                this._stop();
        });

        const section = new PopupMenu.PopupMenuSection();
        this._result = new St.Label({style_class: 'local-translator-text', x_expand: true});
        this._result.clutter_text.set({
            line_wrap: true,
            line_wrap_mode: Pango.WrapMode.WORD_CHAR,
            ellipsize: Pango.EllipsizeMode.NONE,
        });
        const box = new St.BoxLayout({orientation: Clutter.Orientation.VERTICAL, x_expand: true});
        box.add_child(this._result);
        section.actor.add_child(new St.ScrollView({
            style_class: 'local-translator-scroll', x_expand: true, child: box,
            hscrollbar_policy: St.PolicyType.NEVER,
        }));
        this._popup.addMenuItem(section);

        this._copy = new PopupMenu.PopupImageMenuItem('Copy Translation', 'edit-copy-symbolic');
        this._copy.connect('activate', () => St.Clipboard.get_default().set_text(
            St.ClipboardType.CLIPBOARD, this._result.text));
        this._popup.addMenuItem(this._copy);
        this._read = new PopupMenu.PopupImageMenuItem('Read Aloud', 'audio-volume-high-symbolic');
        this._read.activate = () => this._readAloud(); // keeps the popup open
        this._popup.addMenuItem(this._read);
        this._popup.addMenuItem(new PopupMenu.PopupSeparatorMenuItem());

        this._from = new PopupMenu.PopupSubMenuMenuItem('From: automatic');
        this._to = new PopupMenu.PopupSubMenuMenuItem('To: German');
        this._popup.addMenuItem(this._from);
        this._popup.addMenuItem(this._to);
    }

    async _loadLanguages(cancellable) {
        const proc = Gio.Subprocess.new([this._command(), 'languages'],
            Gio.SubprocessFlags.STDOUT_PIPE);
        const [out] = await proc.communicate_utf8_async(null, cancellable);
        this._languages = JSON.parse(out);
        for (const {code, name} of this._languages) {
            // Clicking a language must keep the popup open, so these items
            // translate again without the usual "activate" that closes it.
            this._addLanguage(this._from, name, () => this._translate(this._text, code, this._target));
            this._addLanguage(this._to, name, () => {
                this._settings.set_string('target', code);
                this._translate(this._text, this._source, code);
            });
        }
    }

    _addLanguage(parent, name, pick) {
        const item = new PopupMenu.PopupMenuItem(name);
        item.activate = () => {
            parent.menu.close(true);
            pick();
        };
        parent.menu.addMenuItem(item);
    }

    _name(code) {
        return this._languages.find(l => l.code === code)?.name ?? code;
    }

    _command() {
        return this._settings.get_string('command');
    }

    _model() {
        return this._settings.get_string('model') ||
            GLib.getenv('LOCAL_TRANSLATOR_MODEL') || 'translategemma:4b';
    }

    // --- selection ----------------------------------------------------------

    _onSelection(type, source) {
        if (type !== Meta.SelectionType.SELECTION_PRIMARY)
            return;
        this._hideButton();
        if (!source || this._popup.isOpen || !this._settings.get_boolean('show-button'))
            return;
        this._settleId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, SETTLE_MS, () => {
            const [x, y, mods] = global.get_pointer();
            if (mods & Clutter.ModifierType.BUTTON1_MASK)
                return GLib.SOURCE_CONTINUE; // still dragging
            this._settleId = 0;
            this._showButton(x, y);
            return GLib.SOURCE_REMOVE;
        });
    }

    _showButton(x, y) {
        const m = Main.layoutManager.currentMonitor;
        const [, w] = this._button.get_preferred_width(-1);
        const [, h] = this._button.get_preferred_height(-1);
        this._button.set_position(
            Math.round(Math.min(x + 10, m.x + m.width - w - 4)),
            Math.round(Math.min(y + 14, m.y + m.height - h - 4)));
        this._button.show();
        this._hideId = GLib.timeout_add(GLib.PRIORITY_DEFAULT, HIDE_MS, () => {
            this._hideId = 0;
            this._hideButton();
            return GLib.SOURCE_REMOVE;
        });
    }

    _hideButton() {
        this._clearTimers();
        this._button.hide();
    }

    _clearTimers() {
        for (const id of ['_settleId', '_hideId']) {
            if (this[id])
                GLib.source_remove(this[id]);
            this[id] = 0;
        }
    }

    // The text is read only here, when the user asks for a translation.
    _translateSelection() {
        const [x, y] = this._button.visible
            ? this._button.get_position() : global.get_pointer();
        this._hideButton();
        St.Clipboard.get_default().get_text(St.ClipboardType.PRIMARY, (_c, text) => {
            if (!this._popup)
                return;
            this._anchor.set_position(Math.round(x), Math.round(y));
            this._from.menu.close(false);
            this._to.menu.close(false);
            this._limitHeight(y);
            this._popup.open(true);
            this._translate(text ?? '', 'auto', this._settings.get_string('target'));
        });
    }

    // Keeps the popup, with a language list open, inside the screen. The
    // lists scroll by themselves once the menu has a maximum height.
    _limitHeight(y) {
        const area = Main.layoutManager.getWorkAreaForMonitor(Main.layoutManager.currentMonitor.index);
        const space = Math.max(y - area.y, area.y + area.height - y) - 24;
        const {scaleFactor} = St.ThemeContext.get_for_stage(global.stage);
        this._popup.actor.style = `max-height: ${Math.round(Math.min(space / scaleFactor, 560))}px;`;
    }

    // --- translating --------------------------------------------------------

    _stop() {
        this._run?.cancellable.cancel();
        this._run?.proc?.force_exit();
        this._run = null;
        this._stopReading();
    }

    // A second click stops.
    _readAloud() {
        if (this._reading) {
            this._stopReading();
            return;
        }
        try {
            const proc = Gio.Subprocess.new(
                ['spd-say', '--wait', '--language', this._run.to, '--', this._result.text],
                Gio.SubprocessFlags.NONE);
            this._reading = proc;
            proc.wait_async(null, (_p, res) => {
                proc.wait_finish(res);
                if (this._reading !== proc)
                    return;
                this._reading = null;
                if (!proc.get_successful())
                    Main.notifyError('Local Translator', 'The text could not be read aloud. Please check that speech-dispatcher works.');
            });
        } catch (e) {
            console.error(`local-translator: ${e.message}`);
            Main.notifyError('Local Translator', 'To read texts aloud, please install speech-dispatcher.');
        }
    }

    _stopReading() {
        if (!this._reading)
            return;
        this._reading = null;
        // Ending the first spd-say would not silence the speech service.
        Gio.Subprocess.new(['spd-say', '--cancel'], Gio.SubprocessFlags.NONE);
    }

    _translate(text, from, to) {
        this._stop();
        this._text = text;
        this._source = from;
        this._target = to;
        this._result.text = 'Translating …';
        this._copy.setSensitive(false);
        this._read.setSensitive(false);
        this._from.label.text = from === 'auto' ? 'From: automatic' : `From: ${this._name(from)}`;
        this._to.label.text = `To: ${this._name(to)}`;

        const run = {cancellable: new Gio.Cancellable(), proc: null};
        this._run = run;
        this._stream(run, text, from, to).catch(e => {
            if (this._run !== run)
                return;
            console.error(`local-translator: ${e.message}`);
            this._result.text = 'The translation program could not be started.';
        });
    }

    async _stream(run, text, from, to) {
        const alt = this._settings.get_string('alternative');
        run.proc = Gio.Subprocess.new(
            [this._command(), 'translate', '--json', '--from', from, '--to', to, '--alt', alt,
                '--model', this._model()],
            Gio.SubprocessFlags.STDIN_PIPE | Gio.SubprocessFlags.STDOUT_PIPE);
        const stdin = run.proc.get_stdin_pipe();
        await stdin.write_all_async(new TextEncoder().encode(text),
            GLib.PRIORITY_DEFAULT, run.cancellable);
        await stdin.close_async(GLib.PRIORITY_DEFAULT, run.cancellable);

        const stdout = new Gio.DataInputStream({
            base_stream: run.proc.get_stdout_pipe(), close_base_stream: true,
        });
        const decoder = new TextDecoder();
        let result = '';
        for (;;) {
            // eslint-disable-next-line no-await-in-loop
            const [line] = await stdout.read_line_async(GLib.PRIORITY_DEFAULT, run.cancellable);
            if (this._run !== run || line === null)
                return;
            const event = JSON.parse(decoder.decode(line));
            switch (event.type) {
            case 'start':
                run.to = event.to; // can be the alternative language
                this._from.label.text = `From: ${this._name(event.from)}${from === 'auto' ? ' (detected)' : ''}`;
                this._to.label.text = `To: ${this._name(event.to)}`;
                break;
            case 'delta':
                result += event.text;
                this._result.text = result;
                break;
            case 'done':
                this._copy.setSensitive(true);
                this._read.setSensitive(true);
                break;
            case 'error':
                this._result.text = event.message;
                break;
            }
        }
    }
}
