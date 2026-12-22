using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Threading;
using System.Threading.Channels;
using System.Threading.Tasks;
using HearClip.Core;
using HearClip.Speech;

namespace HearClip;

internal record Packet(byte[] Pcm, int Frames, bool Gap, long SampleClock);
internal delegate void AudioSource(string? endpoint, ChannelWriter<Packet> queue,
    ManualResetEventSlim stop, CancellationToken abort, Action<PcmFormat, string> onReady);

// The COM producer copies small raw packets. A single consumer owns the model,
// the signal meter, and a short pre-roll (to keep the first phoneme).
internal sealed class CaptureRun(long id, string? endpoint, bool english, bool probe, Session session,
    AudioSource capture, Action<Action> post, Action<string, Signal> onLevel, string models = "models")
{
    readonly ManualResetEventSlim stop = new(false);
    readonly CancellationTokenSource abort = new();
    readonly TaskCompletionSource<(PcmFormat Format, string Name)> format =
        new(TaskCreationOptions.RunContinuationsAsynchronously);
    readonly Channel<Packet> fifo = Channel.CreateBounded<Packet>(new BoundedChannelOptions(256) {
        SingleReader = true, SingleWriter = true, FullMode = BoundedChannelFullMode.Wait
    });
    volatile bool cancelled;
    bool ended;
    public long Id => id;
    public Task Completion { get; private set; } = Task.CompletedTask;
    public void Start() => Completion = Execute();
    public void Stop(bool drain)
    {
        if (ended) return;
        if (!drain) { cancelled = true; abort.Cancel(); }
        stop.Set();
    }
    void OnUi(Action act) => post(() => { if (session.Active(id) && !cancelled) act(); });
    async Task Execute()
    {
        var producer = Task.Factory.StartNew(() => {
            try
            {
                capture(endpoint, fifo.Writer, stop, abort.Token, (fmt, name) =>
                {
                    OnUi(() => session.Ready(id));
                    format.TrySetResult((fmt, name));
                });
            }
            catch (OperationCanceledException) when (abort.IsCancellationRequested) { }
            catch (Exception e) { fifo.Writer.TryComplete(e); }
            finally
            {
                // A source which fails before reporting its mix format must unblock both awaits.
                fifo.Writer.TryComplete();
                format.TrySetCanceled();
            }
        }, CancellationToken.None, TaskCreationOptions.LongRunning, TaskScheduler.Default);
        string? issue = null;
        string? summary = null;
        bool complete = true;
        try
        {
            (summary, complete) = await Task.Run(Consume).ConfigureAwait(false);
            if (!stop.IsSet && !cancelled) issue = "播放采集意外停止，请重新开始。";
        }
        catch (Exception e)
        {
            if (!cancelled)
            {
                issue = e switch {
                    FileNotFoundException => "缺少离线语音资源，请重新安装。",
                    DllNotFoundException or BadImageFormatException => "本机识别引擎加载失败，请使用完整的 x64 安装包。",
                    IOException or InvalidOperationException or NotSupportedException => e.Message,
                    _ => $"系统声音处理异常（{e.GetType().Name}），请重试。"
                };
            }
        }
        finally
        {
            abort.Cancel(); stop.Set();
            await producer.ConfigureAwait(false);
        }
        // Queue this last on the same dispatcher as partials and the last decoded
        // chunk. Do not depend on the ambient SynchronizationContext of a tray event.
        var final = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        post(() =>
        {
            ended = true;
            abort.Dispose(); stop.Dispose();
            try
            {
                if (session.Active(id))
                {
                    if (issue != null) session.Fail(id, issue);
                    else session.Complete(id, complete, summary);
                }
                final.TrySetResult();
            }
            catch (Exception e) { final.TrySetException(e); }
        });
        await final.Task.ConfigureAwait(false);
    }

    async Task<(string?, bool)> Consume()
    {
        (PcmFormat Format, string Name) info;
        try { info = await format.Task.ConfigureAwait(false); }
        catch (OperationCanceledException)
        {
            await fifo.Reader.Completion.ConfigureAwait(false); // propagate the actual startup failure
            return (null, true);
        }
        var f = info.Format;
        var label = $"{info.Name} · {f}";
        var meter = new SignalMeter(f.Rate);
        var warm = new Queue<float[]>();
        int saved = 0;
        LocalDecoder? decoder = null;
        var report = Stopwatch.StartNew();
        var quiet = Stopwatch.StartNew();
        bool warned = false;
        long lastPacketTicks = 0;
        void Report()
        {
            var r = meter.Reading;
            OnUi(() => onLevel(label, r));
            report.Restart();
        }
        void Status(string message) => OnUi(() => session.Status(id, message));
        void CheckSilence()
        {
            if (quiet.ElapsedMilliseconds > 3500 && !warned)
            {
                warned = true;
                Status("未检测到有效播放声，请检查声源、输出设备和应用限制。");
            }
        }
        Report();
        try
        {
            while (true)
            {
                if (abort.IsCancellationRequested) return (null, true);
                if (!fifo.Reader.TryRead(out var packet))
                {
                    using var tick = CancellationTokenSource.CreateLinkedTokenSource(abort.Token);
                    tick.CancelAfter(300);
                    try
                    {
                        if (!await fifo.Reader.WaitToReadAsync(tick.Token).ConfigureAwait(false)) break;
                    }
                    catch (OperationCanceledException) when (!abort.IsCancellationRequested)
                    {
                        CheckSilence();
                        if (quiet.ElapsedMilliseconds > 500)
                        {
                            var view = meter.Reading with { Db = -96 };
                            OnUi(() => onLevel(label, view));
                        }
                    }
                    continue;
                }
                var audio = packet.Pcm.Length == 0 ? new float[packet.Frames] : f.Mono(packet.Pcm);
                meter.Push(audio, packet.Gap);
                var stats = meter.Reading;
                if (stats.Db > -70)
                {
                    quiet.Restart();
                    if (warned) Status(probe ? "已收到播放声，请核对来源。" : "正在本机转写");
                    warned = false;
                }
                else CheckSilence();
                if (report.ElapsedMilliseconds >= 140) Report();
                if (probe) continue;
                if (decoder == null)
                {
                    warm.Enqueue(audio); saved += audio.Length;
                    while (saved > f.Rate / 3 && warm.Count > 1) saved -= warm.Dequeue().Length;
                    if (!stats.Verified) continue;
                    Status("已收到播放声，正在载入本机模型…");
                    try
                    {
                        decoder = new LocalDecoder(models, english, f.Rate, (s,e,t) =>
                            OnUi(() => session.Result(id,s,e,t)));
                    }
                    catch (Exception e) when (e is not FileNotFoundException)
                    { throw new InvalidOperationException($"本机语音识别初始化失败（{e.GetType().Name}）。",e); }
                    Status("正在本机转写");
                    while (warm.TryDequeue(out var block) && !abort.IsCancellationRequested) decoder.Accept(block);
                }
                else
                {
                    // Some render devices send no packets at all between utterances.
                    // Recreate only enough silent context to close an endpoint.
                    if (lastPacketTicks > 0 && packet.SampleClock > lastPacketTicks + 2_000_000)
                    {
                        var gap = Math.Min(1.5, (packet.SampleClock - lastPacketTicks) / 10_000_000d);
                        decoder.Accept(new float[(int)(gap * f.Rate)]);
                    }
                    decoder.Accept(audio);
                }
                lastPacketTicks = packet.SampleClock + (long)packet.Frames * 10_000_000 / f.Rate;
            }
            if (!abort.IsCancellationRequested) decoder?.Finish();
            Report();
            var final = meter.Reading;
            return (final.High ? "已收到 440 → 880 Hz 两段测试音。" :
                final.Verified ? "有播放信号，请确认来自目标应用。" : "未检测到有效播放声，请核对输出和来源。", final.Gaps == 0);
        }
        finally { decoder?.Dispose(); }
    }
}
