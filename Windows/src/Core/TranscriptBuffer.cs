using System.Globalization;
namespace HearClip.Core;
public sealed class TranscriptBuffer(double? maxAge = null)
{
    private record Segment(double Start, double End, string Text, int Count);
    readonly List<Segment> items = new();
    double watermark = double.NegativeInfinity;
    public static string Suffix(string text)
    {
        if (text.Length <= 3000) return text;
        var indices = StringInfo.ParseCombiningCharacters(text);
        return indices.Length <= 3000 ? text : text[indices[^3000]..];
    }
    public void Update(double start, double end, string text)
    {
        text = text.Trim();
        if (!double.IsFinite(start) || !double.IsFinite(end) || start < 0 ||
            end < start || start < watermark || text.Length == 0) return;
        items.RemoveAll(x => Math.Abs(x.Start - start) < .001 || (x.Start < end && x.End > start));
        text = Suffix(text);
        var seg = new Segment(start, end, text, new StringInfo(text).LengthInTextElements);
        int insert = items.FindIndex(x => x.Start > start);
        if (insert < 0) items.Add(seg); else items.Insert(insert, seg);
        if (maxAge is double age) items.RemoveAll(x => x.End < end - age);
        var count = items.Sum(x => x.Count);
        while (items.Count > 1 && count > 6000)
        {
            count -= items[0].Count;
            items.RemoveAt(0);
        }
    }
    public string Snapshot(double at) => Suffix(string.Join('\n',
        items.Where(x => !maxAge.HasValue || x.End >= at - maxAge.Value).Select(x => x.Text)));
    public void Clear(double through)
    {
        if (!double.IsFinite(through)) return;
        items.Clear();
        watermark = through;
    }
}
