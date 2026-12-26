using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

/// Tray icon, keyboard shortcut and mouse: everything that starts a translation.
class Tray : NativeWindow
{
    private readonly FloatingButton button = new FloatingButton();
    private readonly ResultPanel result;
    private readonly SetupForm setup = new SetupForm();
    private readonly NotifyIcon icon;
    private readonly HookProc hook; // a field, so that it is not garbage collected
    private readonly IntPtr hookHandle;
    private readonly SynchronizationContext ui;
    private Point down;
    private int downTime;
    private bool isDouble, busy;
    private int clicks;

    public Tray(List<Language> languages)
    {
        result = new ResultPanel(languages);
        result.SetupNeeded = setup.Open;
        ui = SynchronizationContext.Current;
        button.MouseClick += (s, e) => TranslateSelection(button.Location);

        var show = new ToolStripMenuItem("Show button next to selected text") { Checked = Settings.ShowButton, CheckOnClick = true };
        show.CheckedChanged += (s, e) => { Settings.ShowButton = show.Checked; button.Hide(); };
        var menu = new ContextMenuStrip();
        menu.Items.Add(show);
        menu.Items.Add(new ToolStripSeparator());
        AddModel(menu, "translategemma:4b", "Model 4B (faster)");
        AddModel(menu, "translategemma:12b", "Model 12B (more accurate)");
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Set up …", null, (s, e) => setup.Open());
        menu.Items.Add("Quit", null, (s, e) => Application.Exit());
        icon = new NotifyIcon { Text = "Local Translator (Ctrl+Alt+T)", Icon = DrawIcon(), ContextMenuStrip = menu, Visible = true };

        CreateHandle(new CreateParams());
        if (!RegisterHotKey(Handle, 1, 0x4000 | 2 | 1, (uint)Keys.T)) // no repeat, Ctrl, Alt
            icon.ShowBalloonTip(8000, "Local Translator", "Another program already uses Ctrl+Alt+T. The button next to selected text still works.", ToolTipIcon.Warning);
        hook = OnMouse;
        hookHandle = SetWindowsHookEx(14, hook, GetModuleHandle(null), 0); // WH_MOUSE_LL
        if (hookHandle == IntPtr.Zero)
            icon.ShowBalloonTip(8000, "Local Translator", "The button next to selected text is not available. Please use Ctrl+Alt+T.", ToolTipIcon.Warning);
        setup.OpenIfNeeded();
        Application.ApplicationExit += (s, e) =>
        {
            result.Dismiss();
            UnhookWindowsHookEx(hookHandle);
            UnregisterHotKey(Handle, 1);
            icon.Dispose();
        };
    }

    private static void AddModel(ContextMenuStrip menu, string model, string title)
    {
        var item = new ToolStripMenuItem(title);
        item.Click += (s, e) => Settings.Model = model;
        menu.Opening += (s, e) => item.Checked = Settings.Model == model;
        menu.Items.Add(item);
    }

    private static Icon DrawIcon()
    {
        using (var bitmap = new Bitmap(32, 32))
        {
            using (var g = Graphics.FromImage(bitmap)) FloatingButton.Draw(g, 32);
            return Icon.FromHandle(bitmap.GetHicon());
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x312) TranslateSelection(Cursor.Position); // WM_HOTKEY
        base.WndProc(ref m);
    }

    private async void TranslateSelection(Point point)
    {
        if (busy) return;
        busy = true;
        try
        {
            button.Hide();
            await Selection.KeysReleased();
            var text = await Selection.Marked() ?? await Selection.ViaClipboard();
            result.ShowText(text ?? "", point);
        }
        finally { busy = false; }
    }

    // Windows waits for this function on every mouse event, so it only passes clicks on.
    private IntPtr OnMouse(int code, IntPtr message, IntPtr data)
    {
        if (code >= 0 && (int)message == 0x201) ui.Post(_ => MouseDown(), null);
        if (code >= 0 && (int)message == 0x202) ui.Post(_ => MouseUp(), null);
        return CallNextHookEx(IntPtr.Zero, code, message, data);
    }

    private void MouseDown()
    {
        var point = Cursor.Position;
        clicks++;
        if (IsOurs(point)) return;
        isDouble = Environment.TickCount - downTime <= SystemInformation.DoubleClickTime && !Dragged(point);
        down = point;
        downTime = Environment.TickCount;
        button.Hide();
        // The model can take a while to load; a click must not cancel that.
        if (!result.IsTranslating) result.Dismiss();
    }

    private async void MouseUp()
    {
        var point = Cursor.Position;
        if (!Settings.ShowButton || IsOurs(point) || !(isDouble || Dragged(point))) return;
        var click = clicks;
        await Task.Delay(150); // give the app a moment to update its selection
        if (await Selection.Marked() == null || click != clicks || busy) return;
        Place.Below(button, point);
        button.Show();
    }

    private bool Dragged(Point point) { return Math.Abs(point.X - down.X) + Math.Abs(point.Y - down.Y) > 5; }

    private static bool IsOurs(Point point)
    {
        uint process;
        GetWindowThreadProcessId(WindowFromPoint(point), out process);
        using (var me = Process.GetCurrentProcess()) return process == me.Id;
    }

    private delegate IntPtr HookProc(int code, IntPtr message, IntPtr data);
    [DllImport("user32.dll")] private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
    [DllImport("user32.dll")] private static extern bool UnregisterHotKey(IntPtr window, int id);
    [DllImport("user32.dll")] private static extern IntPtr SetWindowsHookEx(int id, HookProc proc, IntPtr module, uint thread);
    [DllImport("user32.dll")] private static extern bool UnhookWindowsHookEx(IntPtr hook);
    [DllImport("user32.dll")] private static extern IntPtr CallNextHookEx(IntPtr hook, int code, IntPtr message, IntPtr data);
    [DllImport("user32.dll")] private static extern IntPtr WindowFromPoint(Point point);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr GetModuleHandle(string name);
}

static class Program
{
    [STAThread]
    static void Main()
    {
        bool first;
        using (new Mutex(true, "local.translator", out first))
        {
            if (!first)
            {
                MessageBox.Show("Local Translator is already running. You find it as a T icon at the bottom right of the taskbar, maybe behind the small arrow.", "Local Translator");
                return;
            }
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            List<Language> languages;
            try { languages = Core.Languages(); }
            catch (Exception e)
            {
                MessageBox.Show("local-translator-cli.exe is missing or does not start. It must be in the same folder.\n\n" + e.Message, "Local Translator");
                return;
            }
            var tray = new Tray(languages);
            Application.Run();
            GC.KeepAlive(tray);
        }
    }
}
