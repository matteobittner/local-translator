using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;
using Microsoft.Win32;

/// Settings that survive a restart.
static class Settings
{
    private const string Key = @"HKEY_CURRENT_USER\Software\LocalTranslator";
    public static string Target
    {
        get { return Registry.GetValue(Key, "target", null) as string ?? "de"; }
        set { Registry.SetValue(Key, "target", value); }
    }
    public static string Model
    {
        get
        {
            return Registry.GetValue(Key, "model", null) as string
                ?? Environment.GetEnvironmentVariable("LOCAL_TRANSLATOR_MODEL") ?? "translategemma:4b";
        }
        set { Registry.SetValue(Key, "model", value); }
    }
    public static string Alternative { get { return Registry.GetValue(Key, "alternative", null) as string ?? "en"; } }
    public static bool ShowButton
    {
        get { return Registry.GetValue(Key, "showButton", null) as string != "0"; }
        set { Registry.SetValue(Key, "showButton", value ? "1" : "0"); }
    }
}

static class Place
{
    /// Places a window below a point and keeps it on the screen of that point.
    public static void Below(Form form, Point point)
    {
        var area = Screen.FromPoint(point).WorkingArea;
        var y = point.Y + 14;
        if (y + form.Height > area.Bottom) y = point.Y - form.Height - 10;
        form.Location = new Point(
            Math.Max(area.Left, Math.Min(point.X + 8, area.Right - form.Width)),
            Math.Max(area.Top, Math.Min(y, area.Bottom - form.Height)));
    }
}

/// The small round button that appears next to marked text.
class FloatingButton : Form
{
    private readonly Timer timer = new Timer { Interval = 6000 };

    public FloatingButton()
    {
        FormBorderStyle = FormBorderStyle.None;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        AccessibleName = "Translate";
        Cursor = Cursors.Hand;
        using (var g = CreateGraphics()) Size = new Size((int)(32 * g.DpiX / 96), (int)(32 * g.DpiX / 96));
        var circle = new GraphicsPath();
        circle.AddEllipse(ClientRectangle);
        Region = new Region(circle);
        timer.Tick += (s, e) => Hide();
    }

    // Never activated: the app with the marked text stays in front.
    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams
    {
        get
        {
            var p = base.CreateParams;
            p.ExStyle |= 0x08000000 | 0x80 | 0x8; // no activate, tool window, topmost
            return p;
        }
    }

    protected override void WndProc(ref Message m)
    {
        if (m.Msg == 0x21) { m.Result = (IntPtr)3; return; } // WM_MOUSEACTIVATE: MA_NOACTIVATE
        base.WndProc(ref m);
    }

    protected override void OnPaint(PaintEventArgs e) { Draw(e.Graphics, ClientSize.Width); }

    protected override void OnVisibleChanged(EventArgs e)
    {
        base.OnVisibleChanged(e);
        timer.Stop();
        if (Visible) timer.Start();
    }

    public static void Draw(Graphics g, int size)
    {
        g.SmoothingMode = SmoothingMode.AntiAlias;
        g.FillEllipse(Brushes.RoyalBlue, 0, 0, size - 1, size - 1);
        using (var font = new Font("Segoe UI", size * 0.55f, FontStyle.Bold, GraphicsUnit.Pixel))
        using (var center = new StringFormat { Alignment = StringAlignment.Center, LineAlignment = StringAlignment.Center })
            g.DrawString("T", font, Brushes.White, new RectangleF(0, 0, size, size), center);
    }
}

/// The window with the translation.
class ResultPanel : Form
{
    private readonly ComboBox from = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 150, AccessibleName = "From" };
    private readonly ComboBox to = new ComboBox { DropDownStyle = ComboBoxStyle.DropDownList, Width = 150, AccessibleName = "To" };
    private readonly TextBox output = new TextBox
    {
        Multiline = true, ReadOnly = true, WordWrap = true, ScrollBars = ScrollBars.Vertical,
        Dock = DockStyle.Fill, BorderStyle = BorderStyle.None, AccessibleName = "Translation",
    };
    private readonly Button copy = new Button { Text = "Copy", AutoSize = true };
    private readonly Button read = new Button { Text = "Read aloud", AutoSize = true };
    private readonly List<Language> languages;
    private Translation translation;
    private string text = "";
    /// Called when Ollama or the model is missing.
    public Action SetupNeeded = () => { };

    public bool IsTranslating { get { return translation != null; } }

    public ResultPanel(List<Language> languages)
    {
        SuspendLayout(); // otherwise the size is not scaled on sharp screens
        this.languages = languages;
        Text = "Local Translator";
        FormBorderStyle = FormBorderStyle.SizableToolWindow;
        ShowInTaskbar = false;
        StartPosition = FormStartPosition.Manual;
        KeyPreview = true;
        Font = new Font("Segoe UI", 9);
        output.Font = new Font("Segoe UI", 11);

        from.Items.Add(new Language { code = "auto", name = "Automatic" });
        from.Items.AddRange(languages.ToArray());
        to.Items.AddRange(languages.ToArray());
        from.SelectionChangeCommitted += (s, e) => Translate();
        to.SelectionChangeCommitted += (s, e) => { Settings.Target = Code(to); Translate(); };
        copy.Click += (s, e) =>
        {
            try { Clipboard.SetText(output.Text); Dismiss(); }
            catch (System.Runtime.InteropServices.ExternalException)
            {
                MessageBox.Show(this, "The clipboard is in use right now. Please try again.", Text);
            }
        };

        read.Click += (s, e) => ReadAloud();

        var header = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
        header.Controls.AddRange(new Control[] {
            from, new Label { Text = "→", AutoSize = true, Margin = new Padding(3, 6, 3, 0) }, to });
        var footer = new FlowLayoutPanel { AutoSize = true, Anchor = AnchorStyles.Right, WrapContents = false };
        footer.Controls.AddRange(new Control[] { read, copy });
        var rows = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(8), ColumnCount = 1, RowCount = 3 };
        rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        rows.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        rows.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        rows.Controls.Add(header, 0, 0);
        rows.Controls.Add(output, 0, 1);
        rows.Controls.Add(footer, 0, 2);
        Controls.Add(rows);
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(400, 230);
        ResumeLayout(false);
        PerformLayout();
    }

    protected override bool ShowWithoutActivation { get { return true; } }
    protected override CreateParams CreateParams
    {
        get { var p = base.CreateParams; p.ExStyle |= 0x8; return p; } // topmost
    }

    protected override void OnKeyDown(KeyEventArgs e)
    {
        if (e.KeyCode == Keys.Escape) Dismiss();
        base.OnKeyDown(e);
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Dismiss(); }
        base.OnFormClosing(e);
    }

    public void ShowText(string marked, Point point)
    {
        text = marked;
        from.SelectedIndex = 0;
        Select(to, Settings.Target);
        Place.Below(this, point);
        Show();
        Translate();
    }

    public void Dismiss()
    {
        Stop();
        Hide();
    }

    private void Stop()
    {
        if (translation != null) translation.Cancel();
        translation = null;
        Speaker.Stop();
    }

    /// A second click stops.
    private void ReadAloud()
    {
        if (Speaker.IsSpeaking) { Speaker.Stop(); return; }
        try
        {
            if (!Speaker.Speak(output.Text, Code(to)))
                MessageBox.Show(this, "Windows has no voice for " + to.SelectedItem + ". You can add voices in the Windows settings under Time & language > Speech.", Text);
        }
        catch (System.Runtime.InteropServices.COMException)
        {
            MessageBox.Show(this, "The text could not be read aloud. Please check that a loudspeaker or headphones are connected.", Text);
        }
    }

    private void Translate()
    {
        Stop();
        output.Text = "Translating …";
        copy.Enabled = read.Enabled = false;
        NameFirst("Automatic");
        var result = "";
        var run = translation = new Translation();
        run.Start("translate --json --from " + Code(from) + " --to " + Code(to) + " --alt " + Settings.Alternative
            + " --model " + Settings.Model, text, e =>
        {
            if (translation != run) return;
            switch (e.type)
            {
                case "start":
                    var found = languages.Find(l => l.code == e.from);
                    if (Code(from) == "auto" && found != null) NameFirst(found.name + " (detected)");
                    Select(to, e.to);
                    break;
                case "delta":
                    result += e.text;
                    output.Text = result.Replace("\n", "\r\n");
                    break;
                case "done":
                    translation = null;
                    copy.Enabled = read.Enabled = true;
                    break;
                case "error":
                    translation = null;
                    output.Text = e.message;
                    if (e.code == "no_engine" || e.code == "no_model") { Hide(); SetupNeeded(); }
                    break;
            }
        });
    }

    /// Renames the entry for automatic detection.
    private void NameFirst(string name)
    {
        var index = from.SelectedIndex;
        from.Items[0] = new Language { code = "auto", name = name };
        from.SelectedIndex = index;
    }

    private static string Code(ComboBox box) { return ((Language)box.SelectedItem).code; }

    private void Select(ComboBox box, string code)
    {
        box.SelectedIndex = Math.Max(0, languages.FindIndex(l => l.code == code));
    }
}
