using System;
using System.ComponentModel;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using HearClip.Core;
using Forms = System.Windows.Forms;

namespace HearClip;
public partial class MainWindow : Window
{
    readonly Session model = new(new UiClock(), Shell.Copy);
    readonly Forms.NotifyIcon tray = new();
    readonly Forms.ToolStripMenuItem menuStart = new("开始监听");
    readonly Forms.ToolStripMenuItem menuStop = new("结束并复制");
    readonly Forms.ToolStripMenuItem menuCopy = new("重新复制");
    readonly Forms.ToolStripMenuItem menuKeys = new("启用全局快捷键");
    readonly Forms.ToolStripMenuItem menuStatus = new() { Enabled = false };
    readonly Forms.ToolStripMenuItem menuWarning = new() { Enabled = false };
    readonly Preferences saved = Preferences.Load();
    readonly Shortcuts keys;
    CaptureRun? run;
    IntPtr hwnd;
    HwndSource? source;
    int editing;
    bool initialized, exiting, refreshing, allowClose;
    string? selectedId;
    string? deviceIssue;
    string? keyTip;
    string? saveIssue;
    string signal = "";
    bool english => LanguageChoice.SelectedIndex == 1;
    Output? output => Devices.SelectedItem as Output;

    public MainWindow()
    {
        InitializeComponent();
        Height = Math.Min(Height, SystemParameters.WorkArea.Height - 20);
        keys = new Shortcuts((slot, chord) => Shell.RegisterHotKey(hwnd, slot,
            (uint)chord.Mods | 0x4000, (uint)chord.Key), slot => Shell.UnregisterHotKey(hwnd,slot));
        model.Changed += Render;
        model.Timeout += id => { if (run?.Id == id) run.Stop(false); };
        SourceInitialized += InitializeShell;
    }
    void InitializeShell(object? sender, EventArgs args)
    {
        hwnd = new WindowInteropHelper(this).Handle;
        source = HwndSource.FromHwnd(hwnd);
        source?.AddHook(Messages);
        selectedId = saved.Endpoint;
        LanguageChoice.SelectedIndex = saved.English ? 1 : 0;
        keys.Change(saved.Keys, false);
        if (saved.KeysEnabled) keys.Change(saved.Keys, true);
        SetupTray();
        RefreshDevices();
        initialized = true;
        Save(); Render();
    }
    void SetupTray()
    {
        tray.Icon = System.Drawing.Icon.ExtractAssociatedIcon(Environment.ProcessPath!) ?? System.Drawing.SystemIcons.Application;
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add("显示窗口", null, (_,_) => Reveal());
        menu.Items.Add(menuStatus);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(menuStart); menuStart.Click += (_,_) => Begin(false);
        menu.Items.Add(menuStop); menuStop.Click += (_,_) => Stop();
        menu.Items.Add(menuCopy); menuCopy.Click += (_,_) => model.Copy();
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(menuKeys); menuKeys.Click += (_,_) => SetKeys(!keys.Enabled);
        menu.Items.Add(menuWarning);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add("退出", null, (_,_) => Quit());
        tray.ContextMenuStrip = menu;
        tray.DoubleClick += (_,_) => Reveal();
        tray.Text = "听题剪贴板";
        tray.Visible = true;
    }
    public void Reveal()
    {
        if (exiting) return;
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }
    void Save()
    {
        if (!initialized) return;
        saveIssue = new Preferences(english, keys.Enabled, keys.Keys, selectedId).Save()
            ? null : "当前设置生效，但无法写入偏好文件。";
    }
    void RefreshDevices()
    {
        refreshing = true;
        try
        {
            var options = Loopback.ListOutputs();
            Devices.ItemsSource = options;
            var match = options.FirstOrDefault(x => x.Id == selectedId);
            deviceIssue = options.Count == 0 ? "找不到正在工作的播放设备，请连接后刷新。" :
                match == null && selectedId != null ? "上次的输出不可用，请重新选择播放设备。" : null;
            Devices.SelectedItem = match ?? (selectedId == null ? options.FirstOrDefault() : null);
            if (output != null) selectedId = output.Id;
        }
        catch (Exception e)
        {
            Devices.ItemsSource = null;
            deviceIssue = $"无法读取播放设备（0x{e.HResult:X8}），请重新连接并刷新。";
        }
        finally { refreshing = false; }
    }
    void Begin(bool probe)
    {
        if (exiting || editing != 0 || model.Phase != Phase.Idle) return;
        RefreshDevices();
        if (output is not Output selected) { Render(); Reveal(); return; }
        signal = "";
        LevelMeter.Value = 0;
        if (model.Begin(probe) is not long id) return;
        run = new CaptureRun(id, selected.Id, english, probe, model, Loopback.Capture,
            action => Dispatcher.BeginInvoke(action), (label, r) => {
            signal = $"{label}  ·  {r.Frames} 帧 / 有声 {r.Audible}  ·  {r.Db:F0} dBFS" +
                (probe ? $"  ·  {r.ToneText}" : "") + (r.Gaps > 0 ? $"  ·  断帧 {r.Gaps}" : "");
            LevelMeter.Value = Math.Clamp(70 + r.Db, 0, 70);
            AudioInfo.Text = signal;
        });
        var current = run;
        current.Start();
        Follow(current);
    }
    async void Follow(CaptureRun current)
    {
        string? error = null;
        try { await current.Completion.ConfigureAwait(false); }
        catch (Exception e) { error = $"音频处理已中断（{e.GetType().Name}）。"; }
        if (Dispatcher.HasShutdownStarted) return;
        _ = Dispatcher.BeginInvoke(() =>
        {
            if (run != current || exiting) return;
            if (error != null) model.Fail(current.Id, error);
            run = null;
            RefreshDevices(); Render();
            if (!IsVisible && model.Warning != null) Reveal();
        });
    }
    void Stop()
    {
        if (run == null) return;
        bool preparing = model.Phase == Phase.Preparing;
        if (model.Stop(run.Id) is not null) run.Stop(!preparing);
    }
    void SetKeys(bool enabled)
    {
        editing = 0; keyTip = null;
        keys.Change(keys.Keys, enabled);
        Save(); Render();
    }
    IntPtr Messages(IntPtr window, int msg, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (msg != 0x0312 || !keys.Enabled || exiting) return IntPtr.Zero;
        var chord = new Chord((int)((long)lParam & 7), (int)(((long)lParam >> 16) & 0xffff));
        if (editing != 0) Commit(chord);
        else if (wParam.ToInt32() == 1 && chord == keys.Keys.Start) Begin(false);
        else if (wParam.ToInt32() == 2 && chord == keys.Keys.Stop) Stop();
        handled = true;
        return IntPtr.Zero;
    }
    void KeyPressed(object sender, KeyEventArgs e)
    {
        if (editing == 0) return;
        e.Handled = true;
        var key = e.Key == Key.System ? e.SystemKey : e.Key;
        if (key == Key.Escape) { editing = 0; keyTip = null; Render(); return; }
        if (e.IsRepeat || key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt
            or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin) return;
        Commit(new Chord((int)Keyboard.Modifiers, KeyInterop.VirtualKeyFromKey(key)));
    }
    void Commit(Chord chord)
    {
        if (!chord.Valid) { keyTip = "请用单独 1 / 2 或 Ctrl、Alt 配合字母、数字、F1–F11。Esc 取消。"; Render(); return; }
        var pair = editing == 1 ? keys.Keys with { Start = chord } : keys.Keys with { Stop = chord };
        editing = 0; keyTip = null;
        keys.Change(pair, keys.Enabled);
        Save(); Render();
    }
    void Render()
    {
        if (!initialized || exiting) return;
        var idle = model.Phase == Phase.Idle;
        var ready = idle && editing == 0;
        var active = model.Phase is Phase.Preparing or Phase.Listening;
        string phase = model.Phase switch {
            Phase.Listening => model.Probe ? "检测中" : "监听中", Phase.Preparing => "准备中",
            Phase.Stopping => "收尾中", _ => "空闲"
        };
        PhaseLabel.Text = phase;
        tray.Text = "听题剪贴板 · " + phase;
        menuStatus.Text = phase + "  " + (english ? "English (US)" : "中文（普通话）");
        Devices.IsEnabled = LanguageChoice.IsEnabled = RefreshButton.IsEnabled = ready;
        StartButton.IsEnabled = ProbeButton.IsEnabled = menuStart.Enabled = ready && output != null;
        StopButton.IsEnabled = menuStop.Enabled = active;
        menuStop.Text = model.Phase == Phase.Preparing ? "取消" : model.Probe && !idle ? "结束检测" : "结束并复制";
        StopButton.Content = menuStop.Text;
        StartKey.IsEnabled = StopKey.IsEnabled = idle;
        ClearButton.IsEnabled = ready && model.Text.Length > 0;
        CopyButton.IsEnabled = menuCopy.Enabled = model.Text.Length > 0 && model.Phase != Phase.Stopping;
        LiveSwitch.IsEnabled = !(model.Probe && !idle);
        HotSwitch.IsChecked = menuKeys.Checked = keys.Enabled;
        menuWarning.Visible = keys.Warning != null;
        menuWarning.Text = keys.Warning ?? "";
        StartKey.Content = editing == 1 ? "按新键…" : keys.Keys.Start.ToString();
        StopKey.Content = editing == 2 ? "按新键…" : keys.Keys.Stop.ToString();
        KeyInfo.Text = keyTip ?? keys.Warning ?? (editing != 0 ? "按下新快捷键，Esc 取消。" :
            "单独 1 / 2 会占用数字输入。可关闭或改为 Ctrl、Alt 组合键，Esc 取消。");
        SaveInfo.Text = saveIssue;
        SaveInfo.Visibility = saveIssue == null ? Visibility.Collapsed : Visibility.Visible;
        Message.Text = model.Message;
        AudioInfo.Text = signal.Length == 0 ? "检测声音只显示信号，请单独播放目标来源。" : signal;
        ErrorText.Text = string.Join(" ", new[]{deviceIssue, model.Warning}.Where(x => !string.IsNullOrEmpty(x)));
        ErrorText.Visibility = ErrorText.Text.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
        if (idle) LevelMeter.Value = 0;
        var display = model.Text.ReplaceLineEndings("\r\n");
        if (Transcript.Text != display)
        {
            Transcript.Text = display;
            Transcript.ScrollToEnd();
        }
        Placeholder.Visibility = model.Text.Length == 0 ? Visibility.Visible : Visibility.Collapsed;
        Counter.Text = $"{new StringInfo(model.Text).LengthInTextElements} / 3000";
        CopyInfo.Text = model.CopyState switch {
            WriteState.Copied => $"已复制  {model.CopiedAt:HH:mm:ss}",
            WriteState.Busy => "剪贴板被占用，正在重试…",
            WriteState.Failed => "写入失败，请重新复制。", _ => ""
        };
        CopyInfo.Foreground = (Brush)FindResource(model.CopyState == WriteState.Failed ? "Rust" : "Jade");
        if (model.CopyState == WriteState.Failed && !IsVisible) Reveal();
    }
    void StartClicked(object s, RoutedEventArgs e) => Begin(false);
    void StopClicked(object s, RoutedEventArgs e) => Stop();
    void ProbeClicked(object s, RoutedEventArgs e) => Begin(true);
    void ClearClicked(object s, RoutedEventArgs e) { signal = ""; model.Clear(); }
    void CopyClicked(object s, RoutedEventArgs e) => model.Copy();
    void HotClicked(object s, RoutedEventArgs e) => SetKeys(HotSwitch.IsChecked == true);
    void LiveClicked(object s, RoutedEventArgs e) => model.SetLive(LiveSwitch.IsChecked == true);
    void ChangeStart(object s, RoutedEventArgs e) { editing = 1; keyTip = null; Render(); }
    void ChangeStop(object s, RoutedEventArgs e) { editing = 2; keyTip = null; Render(); }
    void RefreshClicked(object s, RoutedEventArgs e) { RefreshDevices(); Save(); Render(); }
    void DeviceChanged(object s, SelectionChangedEventArgs e)
    {
        if (!initialized || refreshing) return;
        selectedId = output?.Id; deviceIssue = null; signal = ""; Save(); Render();
    }
    void LanguageChanged(object s, SelectionChangedEventArgs e) { if (initialized) { Save(); Render(); } }
    void LostFocusWindow(object? s, EventArgs e) { if (editing != 0) { editing = 0; keyTip = null; Render(); } }
    void ClosingWindow(object? s, CancelEventArgs e)
    {
        if (allowClose) return;
        e.Cancel = true;
        Hide();
    }
    async void Quit()
    {
        if (exiting) return;
        if (model.Phase == Phase.Stopping) { Reveal(); Message.Text = "正在收尾，请稍后退出。"; return; }
        exiting = true;
        keys.Disable(); model.Cancel();
        source?.RemoveHook(Messages);
        if (run != null)
        {
            var task = run.Completion; run.Stop(false);
            await System.Threading.Tasks.Task.WhenAny(task, System.Threading.Tasks.Task.Delay(2500));
        }
        tray.Visible = false;
        tray.ContextMenuStrip?.Dispose();
        tray.Icon?.Dispose();
        tray.Dispose();
        allowClose = true;
        Close();
    }
}
