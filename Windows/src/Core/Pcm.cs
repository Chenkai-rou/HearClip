using System.Buffers.Binary;
namespace HearClip.Core;

public readonly record struct PcmFormat(int Rate, int Channels, int Bits, bool Floating, int Mask = 0)
{
    public int FrameBytes => Channels * (Bits / 8);
    public override string ToString() => $"{Rate} Hz · {Channels} 声道 · {(Floating ? "Float" : "PCM")}{Bits}";
    public void Validate()
    {
        if (Rate is < 8000 or > 384000 || Channels is < 1 or > 32 ||
            (Floating ? Bits is not (32 or 64) : Bits is not (8 or 16 or 24 or 32)))
            throw new NotSupportedException($"不支持输出格式 {this}");
    }

    public float[] Mono(ReadOnlySpan<byte> data)
    {
        Validate();
        if (data.Length % FrameBytes != 0) throw new InvalidDataException("播放帧不完整");
        var samples = new float[data.Length / FrameBytes];
        // Standard WAVEFORMATEXTENSIBLE layout orders channels by ascending bit.
        // Omit the low frequency effects channel while preserving the speech centre channel.
        int lfe = (Mask & 8) != 0 ? System.Numerics.BitOperations.PopCount((uint)Mask & 7) : -1;
        int mixed = lfe >= 0 && lfe < Channels && Channels > 1 ? Channels - 1 : Channels;
        for (int i = 0, offset = 0; i < samples.Length; i++)
        {
            double sum = 0;
            for (int ch = 0; ch < Channels; ch++, offset += Bits / 8)
            {
                if (ch == lfe && mixed < Channels) continue;
                var b = data.Slice(offset);
                double v = (Floating, Bits) switch
                {
                    (true, 32) => BinaryPrimitives.ReadSingleLittleEndian(b),
                    (true, 64) => BinaryPrimitives.ReadDoubleLittleEndian(b),
                    (false, 8) => (b[0] - 128) / 128d,
                    (false, 16) => BinaryPrimitives.ReadInt16LittleEndian(b) / 32768d,
                    (false, 24) => ((b[0] << 8 | b[1] << 16 | b[2] << 24) >> 8) / 8388608d,
                    _ => BinaryPrimitives.ReadInt32LittleEndian(b) / 2147483648d
                };
                if (double.IsFinite(v)) sum += v;
            }
            samples[i] = (float)Math.Clamp(sum / mixed, -1, 1);
        }
        return samples;
    }
}

public readonly record struct Signal(long Frames, long Audible, double Db, bool Low, bool High, int Gaps)
{
    public bool Verified => Audible > 0;
    public string ToneText => High ? "440 → 880 Hz ✓" : Low ? "440 Hz ✓" : "等待双音";
}

// 50 ms Goertzel windows. A single click, a UI chime or an isolated frequency
// never qualifies as a completed two-tone test. No input audio leaves the worker.
public sealed class SignalMeter
{
    readonly int size;
    readonly double c1, c2;
    long frames, audible;
    double x1, x2, y1, y2, power, db = -96;
    int index, lowCount, highCount, gaps, sinceLow = 999;
    bool low, high;
    public SignalMeter(int rate)
    {
        size = rate / 20;
        c1 = 2 * Math.Cos(Math.Tau * 440 / rate);
        c2 = 2 * Math.Cos(Math.Tau * 880 / rate);
    }
    public Signal Reading => new(frames, audible, db, low, high, gaps);
    public void Push(ReadOnlySpan<float> pcm, bool gap = false)
    {
        if (gap) gaps++;
        foreach (var v in pcm)
        {
            ++frames;
            power += v * v;
            (x1, x2) = (v + c1 * x1 - x2, x1);
            (y1, y2) = (v + c2 * y1 - y2, y1);
            if (++index < size) continue;
            db = Math.Max(-96, 10 * Math.Log10(Math.Max(1e-10, power / size)));
            if (db > -70) audible += size;
            var a = 2 * (x1*x1 + x2*x2 - c1*x1*x2);
            var b = 2 * (y1*y1 + y2*y2 - c2*y1*y2);
            lowCount = db > -70 && a > 0.72 * size * power ? lowCount + 1 : 0;
            if (lowCount >= 6) { low = true; sinceLow = 0; }
            else if (sinceLow < 100) sinceLow++;
            highCount = sinceLow <= 50 && db > -70 && b > 0.72 * size * power ? highCount + 1 : 0;
            if (highCount >= 6) high = true;
            index = 0;
            x1 = x2 = y1 = y2 = power = 0;
        }
    }
}
