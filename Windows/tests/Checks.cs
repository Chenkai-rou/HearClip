using HearClip.Core;
using HearClip.Speech;
using System.Diagnostics;
using System.Text.Json;
internal static class Checks
{
    static int count;
    static void Assert(bool condition, string name)
    {
        count++;
        if (!condition) throw new Exception("FAIL " + name);
    }
    public static void Run(string dir)
    {
        var snapshots = new Dictionary<string, string>();
        using var data = JsonDocument.Parse(File.ReadAllBytes(Path.Combine(dir, "transcript-cases.json")));
        foreach (var c in data.RootElement.GetProperty("cases").EnumerateArray())
        {
            var b = new TranscriptBuffer(c.TryGetProperty("maxAge", out var age) ? age.GetDouble() : null);
            foreach (var e in c.GetProperty("events").EnumerateArray())
            {
                double N(string key) => e.GetProperty(key).GetDouble();
                if (e.GetProperty("op").GetString() == "clear") b.Clear(N("through"));
                else b.Update(N("start"), N("end"), e.GetProperty("text").GetString()!);
            }
            var fixtureId = c.GetProperty("id").GetString()!;
            snapshots.Add(fixtureId, b.Snapshot(c.GetProperty("at").GetDouble()));
            Assert(snapshots[fixtureId] == c.GetProperty("expected").GetString(), fixtureId);
        }
        File.WriteAllBytes(Path.Combine(dir, "results.json"), JsonSerializer.SerializeToUtf8Bytes(snapshots));
        Console.WriteLine($"PASS {count} transcript fixtures");
        count = 0;
        var bad = new TranscriptBuffer();
        bad.Update(0,1,"A");
        bad.Update(double.NaN,1,"bad"); bad.Update(0,double.PositiveInfinity,"bad"); bad.Clear(double.NaN);
        Assert(bad.Snapshot(1) == "A", "invalid time");
        var clock = new FakeClock();
        var writes = new List<(long, string)>();
        bool busy = false;
        var model = new Session(clock, value => {
            if (busy) return false;
            writes.Add((clock.NowMs, value));
            return true;
        });
        Assert(!model.Live, "default");
        model.SetLive(true);
        long id = model.Begin()!.Value;
        model.Ready(id);
        void Emit(long at, string text) { clock.At(at); model.Result(id,0,1,text); }
        Emit(0,"甲"); Emit(50,"甲乙"); Emit(150,"甲乙丙"); Emit(240,"甲乙丙丁");
        clock.At(250); Emit(300,"甲乙丙丁"); Emit(350,"甲乙丙丁戊");
        clock.At(400); model.SetLive(false);
        clock.At(500); clock.At(600); model.SetLive(true);
        Emit(650,"甲乙丙丁戊己"); var stale = clock.Jobs.Last();
        clock.At(680); Assert(model.Stop(id) == true, "finalize");
        Assert(model.Begin() == null && model.Stop(id) == null, "double stop or start");
        Emit(700,"甲乙丙丁戊己庚"); clock.At(720); model.Complete(id);
        var bId = model.Begin()!.Value;
        model.Ready(bId);
        clock.At(900); stale.Run(); model.Result(id,0,1,"late"); model.Fail(id,"late");
        Assert(writes.SequenceEqual(new (long,string)[]{(0,"甲"),(250,"甲乙丙丁"),(600,"甲乙丙丁戊"),(720,"甲乙丙丁戊己庚")}), "0/250/600/720");
        Assert(model.Phase == Phase.Listening && model.Text == "", "late result");
        model.Stop(bId); model.Complete(bId);
        Assert(writes.Count == 4 && model.CopyState == WriteState.Empty, "empty protection");
        id = model.Begin()!.Value;
        Assert(model.Stop(id) == false, "cancel preparing");
        model.Complete(id); model.Ready(id); model.Result(id,0,1,"late");
        Assert(writes.Count == 4 && model.Phase == Phase.Idle, "late permission");
        id = model.Begin()!.Value; model.Ready(id);
        Emit(950,"one"); Emit(970,"two"); model.Fail(id,"input"); clock.At(1300);
        Assert(writes.Count == 5 && model.Text == "two" && model.Warning == "input", "interrupt");
        busy = true; model.Copy(); clock.At(2000);
        Assert(model.CopyState == WriteState.Failed && writes.Count == 5, "retry bound");
        busy = false; model.Copy(); model.Clear();
        Assert(writes.Last().Item2 == "two" && model.Text == "", "manual retry and clear");
        id = model.Begin()!.Value; model.Ready(id); busy = true;
        Emit(2100,"old"); Emit(2120,"revised"); busy = false; clock.At(2140);
        Assert(writes.Last() == (2140, "revised"), "latest while busy");
        model.Stop(id); model.Complete(id);
        Assert(writes.TakeLast(2).All(w => w.Item2 == "revised") && writes.Count == 8, "duplicate final");
        id = model.Begin()!.Value; model.Ready(id); busy = true;
        Emit(2300,"no stale retry"); model.SetLive(false); busy = false; clock.At(2600);
        Assert(writes.Count == 8, "cancel retries");
        long abort = 0; model.Timeout += v => abort = v;
        model.Stop(id); clock.At(10600);
        Assert(abort == id && model.Phase == Phase.Idle && model.Warning != null && writes.Count == 9, "8s timeout");
        id = model.Begin(probe:true)!.Value; model.Ready(id); model.Result(id,0,1,"test");
        model.Stop(id); model.Complete(id);
        Assert(writes.Count == 9 && model.Text == "no stale retry", "isolated probe");
        var registered = new Dictionary<int,Chord>();
        var conflicts = new HashSet<Chord>{Pair.Default.Stop};
        var keys = new Shortcuts((slot,key) => !conflicts.Contains(key) && registered.TryAdd(slot,key),
            slot => registered.Remove(slot));
        Assert(!keys.Change(Pair.Default,true) && !keys.Enabled && registered.Count == 0, "no half registration");
        conflicts.Clear();
        Assert(keys.Change(Pair.Default,true) && keys.Enabled && registered.Count == 2, "normal register");
        var replacement = new Pair(new Chord(2,65), new Chord(3,66));
        conflicts.Add(replacement.Stop);
        Assert(!keys.Change(replacement,true) && keys.Enabled && keys.Keys == Pair.Default && registered.Count == 2, "rollback");
        Assert(!keys.Change(new Pair(replacement.Start,replacement.Start),true) && keys.Enabled, "same key");
        conflicts.Add(Pair.Default.Stop);
        Assert(!keys.Change(replacement,true) && !keys.Enabled && registered.Count == 0, "failed rollback disables");
        Assert(keys.Change(replacement,false) && registered.Count == 0, "save when disabled");
        Console.WriteLine($"PASS {count} lifecycle / timing / clipboard / shortcut checks");
    }

    public static void Speech(string root, string samples, int repeats)
    {
        foreach (bool en in new[] {false,true})
        {
            string lane = en ? "en-US" : "zh-CN";
            byte[] wav = File.ReadAllBytes(Path.Combine(samples, lane+".wav"));
            int start = wav.AsSpan().IndexOf("data"u8) + 8;
            int length = BitConverter.ToInt32(wav, start - 4);
            var raw = new PcmFormat(16000,1,16,false).Mono(wav.AsSpan(start,length));
            foreach (int rate in repeats > 1 ? new[]{16000} : new[]{16000,44100,48000})
            {
                var time = Stopwatch.StartNew();
                var result = new TranscriptBuffer();
                double firstMs = -1;
                using var engine = new LocalDecoder(root,en,rate,(s,e,t) => {
                    result.Update(s,e,t);
                    if (firstMs < 0) firstMs = time.Elapsed.TotalMilliseconds;
                });
                var pcm = Enumerable.Range(0, (int)((long)raw.Length*rate/16000))
                    .Select(i=>raw[(int)((long)i*16000/rate)]).ToArray();
                for (int i = 0; i < repeats; i++)
                {
                    foreach (var chunk in pcm.Chunk(rate/40)) engine.Accept(chunk);
                    if (repeats > 1) engine.Accept(new float[rate*2]);
                }
                var stop = time.Elapsed;
                engine.Finish();
                string text = result.Snapshot(double.MaxValue);
                Console.WriteLine($"FILE {lane} {rate}Hz x{repeats}, first {firstMs:F0} ms, process {stop.TotalMilliseconds:F0} ms, flush {(time.Elapsed-stop).TotalMilliseconds:F0} ms, chars {text.Length}");
                string[] keys = en ? ["Wednesday","nine","library","blue"] : ["星期三","九点","图书馆","蓝色"];
                if (repeats == 1) Console.WriteLine(text);
                foreach (var key in keys)
                    Assert(text.Contains(key, StringComparison.OrdinalIgnoreCase), lane+" keyword "+key);
                if (repeats == 1) Assert(text.Trim().EndsWith(keys[^1],StringComparison.OrdinalIgnoreCase), lane+" last word");
            }
        }
    }
}
