using System;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Automation;
using System.Windows.Forms;

/// Reads the marked text of whichever app is in front.
static class Selection
{
    /// Asks the front app through the accessibility interface.
    public static async Task<string> Marked()
    {
        var read = Task.Run(() =>
        {
            try
            {
                object pattern;
                var focused = AutomationElement.FocusedElement;
                if (focused == null || !focused.TryGetCurrentPattern(TextPattern.Pattern, out pattern)) return null;
                var ranges = ((TextPattern)pattern).GetSelection();
                var text = ranges.Length > 0 ? ranges[0].GetText(-1) : null;
                return string.IsNullOrWhiteSpace(text) ? null : text;
            }
            catch (Exception) { return null; } // the other app may fail in any way
        });
        // An app that hangs must not block the translator.
        return await Task.WhenAny(read, Task.Delay(700)) == read ? read.Result : null;
    }

    /// For apps that do not answer: copy, read the text and put the old
    /// clipboard back. Used only when the user asked for a translation.
    /// shortcut: the text shows up in the clipboard history (Win+V), if that is on.
    public static async Task<string> ViaClipboard()
    {
        try
        {
            var saved = CopyOf(Clipboard.GetDataObject());
            var before = GetClipboardSequenceNumber();
            // Ctrl+Insert copies like Ctrl+C, but does not stop programs in a terminal.
            keybd_event(ControlKey, 0, 0, UIntPtr.Zero);
            keybd_event(InsertKey, 0, Extended, UIntPtr.Zero);
            keybd_event(InsertKey, 0, Extended | KeyUp, UIntPtr.Zero);
            keybd_event(ControlKey, 0, KeyUp, UIntPtr.Zero);
            for (var tries = 0; GetClipboardSequenceNumber() == before; tries++)
            {
                if (tries == 40) return null; // a late copy would replace the clipboard for good
                await Task.Delay(50);
            }
            await Task.Delay(50); // some apps write several formats one by one
            var text = Clipboard.GetText();
            if (saved.GetFormats().Length > 0) Clipboard.SetDataObject(saved, true, 10, 50);
            else Clipboard.Clear();
            return text;
        }
        catch (ExternalException) { return null; } // another app holds the clipboard
    }

    private static DataObject CopyOf(IDataObject old)
    {
        var copy = new DataObject();
        if (old == null) return copy;
        foreach (var format in old.GetFormats(false))
        {
            try
            {
                var data = old.GetData(format, false);
                if (data != null) copy.SetData(format, false, data);
            }
            catch (Exception) { } // one unreadable format must not lose the others
        }
        return copy;
    }

    /// The keys of the shortcut would turn Ctrl+Insert into something else.
    public static async Task KeysReleased()
    {
        while (Down(Keys.ControlKey) || Down(Keys.Menu) || Down(Keys.T)) await Task.Delay(20);
    }

    private static bool Down(Keys key) { return GetAsyncKeyState((int)key) < 0; }

    private const byte ControlKey = 0x11, InsertKey = 0x2D;
    private const uint Extended = 1, KeyUp = 2;
    [DllImport("user32.dll")] private static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
    [DllImport("user32.dll")] private static extern short GetAsyncKeyState(int key);
    [DllImport("user32.dll")] private static extern uint GetClipboardSequenceNumber();
}
