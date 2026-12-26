// Written in C# 5, the version of the compiler that ships with Windows.
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

class Language
{
    public string code { get; set; }
    public string name { get; set; }
    public override string ToString() { return name; }
}

class Event
{
    public string type { get; set; }
    public string from { get; set; }
    public string to { get; set; }
    public string text { get; set; }
    public string code { get; set; }
    public string message { get; set; }
}

/// Runs the shared Go program that lies next to the app.
static class Core
{
    // Named apart from the app itself, which is LocalTranslator.exe.
    public static readonly string Program = Path.Combine(Application.StartupPath, "local-translator-cli.exe");

    public static Process Start(string arguments)
    {
        return Process.Start(new ProcessStartInfo(Program, arguments)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            StandardOutputEncoding = Encoding.UTF8,
        });
    }

    public static List<Language> Languages()
    {
        using (var process = Start("languages"))
            return new JavaScriptSerializer().Deserialize<List<Language>>(process.StandardOutput.ReadToEnd());
    }
}

/// One running translation. Events arrive on the thread that started it.
class Translation
{
    private Process process;
    private bool cancelled;

    public async void Start(string text, string from, string to, string alternative, string model, Action<Event> onEvent)
    {
        var finished = false;
        try
        {
            using (process = Core.Start("translate --json --from " + from + " --to " + to + " --alt " + alternative
                + " --model " + model))
            {
                var bytes = Encoding.UTF8.GetBytes(text);
                await process.StandardInput.BaseStream.WriteAsync(bytes, 0, bytes.Length);
                process.StandardInput.Close();
                string line;
                while ((line = await process.StandardOutput.ReadLineAsync()) != null && !cancelled)
                {
                    var e = new JavaScriptSerializer().Deserialize<Event>(line);
                    finished = finished || e.type == "done" || e.type == "error";
                    onEvent(e);
                }
            }
        }
        catch (Exception e)
        {
            Debug.WriteLine(e);
        }
        process = null;
        if (!finished && !cancelled)
            onEvent(new Event { type = "error", message = "The translation program stopped unexpectedly." });
    }

    public void Cancel()
    {
        cancelled = true;
        try { if (process != null) process.Kill(); }
        catch (InvalidOperationException) { } // already gone
        catch (System.ComponentModel.Win32Exception) { } // just exiting
    }
}
