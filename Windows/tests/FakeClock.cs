using HearClip.Core;
internal sealed class FakeClock : IClock
{
    internal sealed class Job(long at, Action work) : IDisposable
    {
        public long At => at;
        public bool Done { get; private set; }
        public void Dispose() => Done = true;
        public void Run() { Done = true; work(); }
    }
    public long NowMs { get; private set; }
    public List<Job> Jobs { get; } = new();
    public IDisposable After(long ms, Action action)
    {
        var job = new Job(NowMs + ms, action);
        Jobs.Add(job);
        return job;
    }
    public void At(long time)
    {
        while (Jobs.Where(x => !x.Done && x.At <= time).OrderBy(x => x.At).FirstOrDefault() is Job next)
        { NowMs = next.At; next.Run(); }
        NowMs = time;
    }
}
