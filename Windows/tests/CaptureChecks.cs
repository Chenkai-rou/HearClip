using HearClip;
using HearClip.Core;
using System.Collections.Concurrent;
using System.Diagnostics;

internal static class CaptureChecks
{
    record Outcome(Session Session, List<string> Writes, Signal Level);
    static void Expect(bool ok, string name)
    {
        if (!ok) throw new InvalidOperationException($"FAIL {name}");
        Console.WriteLine("PASS capture worker · " + name);
    }
    // Drive the same production worker without a WPF synchronization context or a real endpoint.
    // The queue simulates FIFO UI dispatch, including a UI busy until after audio has been queued.
    static Outcome Run(AudioSource source, bool probe = false, bool english = false,
        string models = "qa-models-intentionally-absent", bool cancelDuringStart = false)
    {
        using var events = new BlockingCollection<Action>();
        var owner = Environment.CurrentManagedThreadId;
        var writes = new List<string>();
        var session = new Session(new FakeClock(), text => { writes.Add(text); return true; });
        var id = session.Begin(probe)!.Value;
        var level = default(Signal);
        var run = new CaptureRun(id, "qa", english, probe, session, source, events.Add,
            (_,reading) => level = reading, models);
        var stopping = false;
        session.Changed += () =>
        {
            if (Environment.CurrentManagedThreadId != owner) throw new Exception("worker touched UI state");
            if (stopping || session.Phase != Phase.Listening) return;
            stopping = true;
            // The producer will release its last block only AFTER the stop signal.
            if (session.Stop(id) == null) throw new Exception("missing stop transition");
            run.Stop(true);
        };
        run.Start();
        if (cancelDuringStart)
        {
            stopping = true;
            session.Stop(id);
            run.Stop(false);
        }
        var watch = Stopwatch.StartNew();
        while (!run.Completion.IsCompleted || events.Count != 0)
        {
            if (watch.ElapsedMilliseconds > 12_000) throw new TimeoutException("capture queue");
            if (events.TryTake(out var action, 10)) action();
        }
        run.Completion.GetAwaiter().GetResult();
        if (session.Phase != Phase.Idle) throw new Exception("did not release session");
        return new(session, writes, level);
    }
    static AudioSource FileInput(string file, int outputRate = 16000)
    {
        byte[] wav = File.ReadAllBytes(file);
        int start = wav.AsSpan().IndexOf("data"u8) + 8;
        var raw = new PcmFormat(16000,1,16,false).Mono(wav.AsSpan(start,BitConverter.ToInt32(wav,start-4)));
        int total = (int)((long)raw.Length * outputRate / 16000);
        var format = new PcmFormat(outputRate,2,32,true);
        var packets = new List<Packet>();
        for (int n = 0; n < total; n += outputRate / 20)
        {
            int frames = Math.Min(outputRate / 20, total - n);
            var bytes = new byte[frames * format.FrameBytes];
            for (int j = 0; j < frames; j++)
            {
                var v = raw[(int)((long)(n+j) * 16000 / outputRate)];
                BitConverter.TryWriteBytes(bytes.AsSpan(j*8),v);
                BitConverter.TryWriteBytes(bytes.AsSpan(j*8+4),v);
            }
            packets.Add(new(bytes, frames, false, 1 + n * 10_000_000L / outputRate));
        }
        return (id, output, stop, abort, ready) => {
            if (id != "qa") throw new Exception("wrong endpoint");
            ready(format, "external test fixture");
            foreach (var p in packets.Take(packets.Count - 20))
                if (!output.TryWrite(p)) throw new IOException("overrun");
            stop.Wait(abort);
            foreach (var p in packets.TakeLast(20))
                if (!output.TryWrite(p)) throw new IOException("overrun");
        };
    }
    public static void RunFiles(string dir, string? samples)
    {
        var tone = FileInput(Path.Combine(dir,"probe.wav"),48000);
        var probe = Run(tone,probe:true);
        Expect(probe.Writes.Count == 0 && probe.Session.Warning == null &&
               probe.Level is { Frames: 192000, High: true, Low: true } &&
               probe.Session.Message.Contains("880"), "48k dual tone; no decoder and no clipboard");
        var missing = Run(tone);
        Expect(missing.Writes.Count == 0 && missing.Session.Warning?.Contains("缺少") == true,
            "audible input reports absent model");
        var silent = Run((_,q,stop,abort,ready) => {
            ready(new(44100,2,32,true),"silent");
            stop.Wait(abort);
            for (int i=0;i<100;i++) q.TryWrite(new([],441,false,i*100000L));
        });
        Expect(silent.Writes.Count == 0 && silent.Level is { Frames: 44100, Audible: 0 } &&
            silent.Session.Warning == null, "silent source leaves model unloaded and clipboard intact");
        var denied = Run((_,_,_,_,_) => throw new IOException("endpoint unavailable"));
        Expect(denied.Session.Warning == "endpoint unavailable" && denied.Writes.Count == 0,
            "startup error before mix format");
        var changed = Run((_,q,stop,abort,ready) => {
            ready(new(48000,2,32,true),"old device");
            stop.Wait(abort);
            q.TryComplete(new IOException("endpoint disconnected"));
        });
        Expect(changed.Session.Warning == "endpoint disconnected" && changed.Writes.Count == 0,
            "endpoint lost during drain");
        var cancelled = Run((_,_,stop,abort,ready) => {
            stop.Wait();
            ready(new(48000,2,32,true),"late device");
        }, cancelDuringStart:true);
        Expect(cancelled.Writes.Count == 0 && cancelled.Session.Warning == null &&
            cancelled.Session.Message.Contains("取消"), "cancelled startup cannot activate late device");
        if (samples == null) return;
        string models = Path.GetFullPath(Path.Combine(dir,"../models"));
        foreach (var (lane,end,rate) in new[]{("zh-CN","蓝色",48000),("en-US","BLUE",44100)})
        {
            var result = Run(FileInput(Path.Combine(samples,lane+".wav"),rate),english:lane=="en-US",models:models);
            Expect(result.Session.Warning == null && result.Writes.Count == 1 &&
                result.Writes.Single() == result.Session.Text && result.Session.Text.EndsWith(end,StringComparison.OrdinalIgnoreCase),
                $"{lane} {rate}Hz final second arrives after stop, final copy includes {end}");
        }
    }
}
