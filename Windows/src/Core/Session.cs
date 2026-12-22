namespace HearClip.Core;
public enum Phase { Idle, Preparing, Listening, Stopping }
public enum WriteState { None, Copied, Busy, Failed, Empty }
public interface IClock
{
    long NowMs { get; }
    IDisposable After(long ms, Action action);
}

// All methods run on the UI thread. Identity is checked at the receiving end,
// including after asynchronous clipboard retries and a final recognition drain.
public sealed class Session(IClock clock, Func<string, bool> write)
{
    private long epoch, edit;
    private TranscriptBuffer buffer = new();
    private IDisposable? pending, watchdog;
    private string? lastLive;
    private long next;
    private bool finalizing;
    public Phase Phase { get; private set; }
    public bool Probe { get; private set; }
    public bool Live { get; private set; }
    public string Text { get; private set; } = "";
    public string Message { get; private set; } = "只采集所选设备播放的声音";
    public string? Warning { get; private set; }
    public WriteState CopyState { get; private set; }
    public DateTime? CopiedAt { get; private set; }
    public event Action? Changed;
    public event Action<long>? Timeout;
    public bool Active(long id) => id == epoch && Phase != Phase.Idle;
    void Notify() => Changed?.Invoke();
    public long? Begin(bool probe = false)
    {
        if (Phase != Phase.Idle) return null;
        CancelWrite();
        Probe = probe;
        Phase = Phase.Preparing;
        finalizing = false;
        if (!probe) ResetText();
        Warning = null;
        Message = "正在连接播放设备…";
        long id = ++epoch;
        Notify();
        return id;
    }
    public void Ready(long id)
    {
        if (!Active(id) || Phase != Phase.Preparing) return;
        Phase = Phase.Listening;
        Message = Probe ? "请在其他应用播放测试音或目标声音" : "等待有效播放信号…";
        Notify();
    }
    public void Status(long id, string message)
    {
        if (!Active(id) || Phase == Phase.Stopping) return;
        Message = message;
        Notify();
    }
    public void Result(long id, double start, double end, string text)
    {
        if (!Active(id) || Probe || (Phase != Phase.Listening && !finalizing)) return;
        buffer.Update(start, end, text);
        Text = buffer.Snapshot(end);
        Schedule();
        Notify();
    }
    public bool? Stop(long id)
    {
        if (!Active(id) || Phase == Phase.Stopping) return null;
        finalizing = Phase == Phase.Listening && !Probe;
        Phase = Phase.Stopping;
        Message = finalizing ? "正在收齐末句…" : "正在停止…";
        CancelWrite();
        watchdog = clock.After(8000, () => {
            if (!Active(id) || Phase != Phase.Stopping) return;
            Timeout?.Invoke(id);
            Complete(id, false);
        });
        Notify();
        return finalizing;
    }
    public void Complete(long id, bool intact = true, string? probeSummary = null)
    {
        if (!Active(id) || Phase != Phase.Stopping) return;
        watchdog?.Dispose(); watchdog = null;
        Phase = Phase.Idle;
        if (finalizing)
        {
            finalizing = false;
            Message = Text.Length > 0 ? "本次转写已结束" : "没有识别到文字，剪贴板未改动";
            if (!intact) Warning = "收尾未完整完成，请检查末句。";
            Copy();
        }
        else
        {
            Message = Probe ? probeSummary ?? "已停止信号检测" : "已取消，剪贴板未改动";
            Notify();
        }
    }
    public void Fail(long id, string message)
    {
        if (!Active(id)) return;
        watchdog?.Dispose(); watchdog = null;
        CancelWrite();
        finalizing = false;
        Phase = Phase.Idle;
        Warning = message;
        Message = Text.Length == 0 ? "已停止" : "已停止，已有文字可重新复制";
        Notify();
    }
    public void Cancel()
    {
        watchdog?.Dispose(); watchdog = null;
        CancelWrite();
        Phase = Phase.Idle;
        ++epoch;
    }
    public void Clear()
    {
        if (Phase != Phase.Idle) return;
        CancelWrite(); ResetText();
        Warning = null;
        Message = "已清空文字，剪贴板未改动";
        Notify();
    }
    private void ResetText()
    {
        buffer = new();
        Text = "";
        CopiedAt = null;
        CopyState = WriteState.None;
    }
    public void SetLive(bool enabled)
    {
        if (enabled == Live) return;
        Live = enabled;
        if (!enabled && Phase == Phase.Listening) CancelWrite();
        if (enabled) Schedule();
        Notify();
    }
    private void CancelWrite()
    {
        edit++;
        pending?.Dispose(); pending = null;
        next = 0; lastLive = null;
        if (CopyState == WriteState.Busy) CopyState = WriteState.None;
    }
    private void Schedule()
    {
        if (!Live || Probe || Phase != Phase.Listening || pending != null ||
            Text == lastLive || Text.Trim().Length == 0) return;
        long due = next - clock.NowMs, token = edit;
        if (due <= 0) TryWrite(token, true, 0);
        else pending = clock.After(due, () => TryWrite(token, true, 0));
    }
    public void Copy()
    {
        CancelWrite();
        TryWrite(edit, false, 0);
    }
    private void TryWrite(long token, bool live, int retry)
    {
        if (token != edit) return;
        pending = null;
        if (live && (!Live || Phase != Phase.Listening || Probe || Text == lastLive))
        {
            if (CopyState == WriteState.Busy) CopyState = WriteState.None;
            Notify();
            return;
        }
        string value = Text.Trim();
        if (value.Length == 0) CopyState = WriteState.Empty;
        else if (write(value))
        {
            if (live) { next = clock.NowMs + 250; lastLive = Text; }
            CopiedAt = DateTime.Now;
            CopyState = WriteState.Copied;
        }
        else if (retry < 5)
        {
            CopyState = WriteState.Busy;
            pending = clock.After(40 * (retry + 1), () => TryWrite(token, live, retry + 1));
        }
        else CopyState = WriteState.Failed;
        Notify();
    }
}
