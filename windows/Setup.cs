using System;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Threading.Tasks;
using System.Windows.Forms;

/// Guides through everything the app needs: Ollama and the model.
class SetupForm : Form
{
    private enum Step { Waiting, Ollama, Model, Ready, Failed }

    private static readonly string Ollama = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Programs\Ollama\ollama app.exe");

    private readonly Label heading = new Label { AutoSize = true, Font = new Font("Segoe UI", 13, FontStyle.Bold) };
    private readonly Label body = new Label { AutoSize = true, MaximumSize = new Size(400, 0), Margin = new Padding(3, 12, 3, 12) };
    private readonly ProgressBar progress = new ProgressBar { Width = 400, Visible = false };
    private readonly Button button = new Button { AutoSize = true, Padding = new Padding(8, 3, 8, 3) };
    private readonly Timer timer = new Timer { Interval = 2000 };
    private Step step = Step.Waiting;
    private bool downloading, looking;
    private string failure;

    public SetupForm()
    {
        SuspendLayout(); // otherwise the size is not scaled on sharp screens
        Text = "Set up Local Translator";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = MinimizeBox = false;
        StartPosition = FormStartPosition.CenterScreen;
        Font = new Font("Segoe UI", 10);
        var rows = new FlowLayoutPanel
        {
            Dock = DockStyle.Fill, FlowDirection = FlowDirection.TopDown, WrapContents = false, Padding = new Padding(18),
        };
        rows.Controls.AddRange(new Control[] { heading, body, progress, button });
        Controls.Add(rows);
        AcceptButton = button;
        button.Click += (s, e) => Act();
        timer.Tick += (s, e) => Continue();
        AutoScaleDimensions = new SizeF(96, 96);
        AutoScaleMode = AutoScaleMode.Dpi;
        ClientSize = new Size(450, 240);
        ResumeLayout(false);
        PerformLayout();
    }

    protected override void OnFormClosing(FormClosingEventArgs e)
    {
        if (e.CloseReason == CloseReason.UserClosing) { e.Cancel = true; Hide(); }
        base.OnFormClosing(e);
    }

    protected override void OnVisibleChanged(EventArgs e)
    {
        base.OnVisibleChanged(e);
        timer.Enabled = Visible;
    }

    public void Open()
    {
        Show();
        Activate();
        Continue();
    }

    /// After login Ollama may start later than this app, so it gets some time.
    public async void OpenIfNeeded()
    {
        for (var tries = 0; ; tries++)
        {
            var found = await Look();
            if (found == Step.Ready) return;
            if (found != Step.Ollama || !File.Exists(Ollama) || tries == 10) break;
            if (tries == 0) Run(Ollama);
            await Task.Delay(2000);
        }
        Open();
    }

    private Task<Step> Look()
    {
        var found = new TaskCompletionSource<Step>();
        new Translation().Start("check --json --model " + Settings.Model, "", e =>
        {
            failure = e.message;
            found.TrySetResult(e.type == "done" ? Step.Ready : e.code == "no_engine" ? Step.Ollama
                : e.code == "no_model" ? Step.Model : Step.Failed);
        });
        return found.Task;
    }

    private async void Continue()
    {
        if (downloading || looking) return;
        looking = true;
        var found = await Look();
        looking = false;
        if (!downloading && found != step) ShowStep(found);
    }

    private void ShowStep(Step next)
    {
        step = next;
        progress.Visible = false;
        button.Enabled = true;
        switch (step)
        {
            case Step.Ollama:
                if (File.Exists(Ollama))
                    Set("Step 1 of 2: Start Ollama", "Ollama is installed, but it is not running.", "Start Ollama");
                else
                    Set("Step 1 of 2: Install Ollama", "Ollama is a free program that runs the translation model on your computer. Download it, install it, and come back. This window continues by itself.", "Download Ollama");
                break;
            case Step.Model:
                Set("Step 2 of 2: Download the language model", "This is needed only once and takes a while (about "
                    + (Settings.Model.EndsWith(":4b") ? "3.3" : "8.1") + " GB). After that, translations work without the internet.", "Download");
                break;
            case Step.Ready:
                Set("Everything is ready", "Select text in any program and click the small button next to it, or press Ctrl+Alt+T. You find the app as a T icon at the bottom right of the taskbar.", "Done");
                break;
            case Step.Failed:
                Set("Something is not working", failure, "Try again");
                break;
        }
    }

    private void Set(string title, string text, string action)
    {
        heading.Text = title;
        body.Text = text;
        button.Text = action;
    }

    private void Act()
    {
        if (step == Step.Ollama) Run(File.Exists(Ollama) ? Ollama : "https://ollama.com/download/windows");
        if (step == Step.Model) Download();
        if (step == Step.Ready) Hide();
        if (step == Step.Failed) { step = Step.Waiting; Continue(); }
    }

    private void Run(string target)
    {
        try { Process.Start(target); }
        catch (System.ComponentModel.Win32Exception e) { MessageBox.Show(e.Message + "\n\n" + target, Text); }
    }

    private void Download()
    {
        downloading = true;
        button.Enabled = false;
        progress.Value = 0;
        progress.Visible = true;
        new Translation().Start("setup --json --model " + Settings.Model, "", e =>
        {
            if (e.type == "progress")
            {
                progress.Value = Math.Max(0, Math.Min(100, e.percent));
                body.Text = "Downloading … " + e.percent + " %. You can keep using your computer.";
                return;
            }
            downloading = false;
            Show();
            if (e.type == "done") { step = Step.Waiting; Continue(); return; }
            progress.Visible = false;
            button.Enabled = true;
            button.Text = "Try again";
            body.Text = e.message;
        });
    }
}
