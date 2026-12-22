using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows;
using System.Windows.Threading;
using HearClip.Core;

namespace HearClip;
internal static partial class Shell
{
    [DllImport("user32.dll", SetLastError = true)]
    internal static extern bool RegisterHotKey(IntPtr hWnd, int id, uint modifiers, uint key);
    [DllImport("user32.dll", SetLastError = true)]
    internal static extern bool UnregisterHotKey(IntPtr hWnd, int id);

    // Deliberately one OLE attempt per UI dispatch. The session owns bounded
    // nonblocking retries and keeps the newest text if clipboard access is busy.
    public static bool Copy(string value)
    {
        try
        {
            string text = value.ReplaceLineEndings("\r\n");
            System.Windows.Forms.Clipboard.SetDataObject(new System.Windows.Forms.DataObject(
                System.Windows.Forms.DataFormats.UnicodeText, text), true, 0, 0);
            return true;
        }
        catch (ExternalException) { return false; }
        catch (System.Threading.ThreadStateException) { return false; }
    }

    [STAThread]
    public static void Main()
    {
        using var mutex = new Mutex(true, @"Local\HearClip.Desktop.Single", out bool first);
        using var wake = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\HearClip.Desktop.Show");
        if (!first) { wake.Set(); return; }
        Directory.SetCurrentDirectory(AppContext.BaseDirectory);
        var app = new Application { ShutdownMode = ShutdownMode.OnMainWindowClose };
        var window = new MainWindow();
        var listener = ThreadPool.RegisterWaitForSingleObject(wake, (_,_) =>
            app.Dispatcher.BeginInvoke(window.Reveal), null, Timeout.Infinite, false);
        try { app.Run(window); }
        finally { listener.Unregister(null); mutex.ReleaseMutex(); }
    }
}
internal sealed class UiClock : IClock
{
    public long NowMs => Environment.TickCount64;
    public IDisposable After(long ms, Action action) => new Alarm(ms, action);
    sealed class Alarm : IDisposable
    {
        readonly DispatcherTimer timer;
        public Alarm(long ms, Action action)
        {
            timer = new DispatcherTimer(DispatcherPriority.Normal) { Interval = TimeSpan.FromMilliseconds(ms) };
            timer.Tick += (_,_) => { timer.Stop(); action(); };
            timer.Start();
        }
        public void Dispose() => timer.Stop();
    }
}
