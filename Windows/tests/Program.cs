using HearClip.Core;
using System.Text.Json;
static void Check(bool ok, string name) { if (!ok) throw new Exception("FAIL " + name); }
string dir = args.Length > 0 ? args[0] : "QA";
byte[] wav = File.ReadAllBytes(Path.Combine(dir, "probe.wav"));
int audioOffset = wav.AsSpan().IndexOf("data"u8) + 8;
var fmt = new PcmFormat(16000, 1, 16, false);
float[] samples = fmt.Mono(wav.AsSpan(audioOffset));
var meter = new SignalMeter(16000);
foreach (var packet in samples.Chunk(257)) meter.Push(packet);
Check(meter.Reading is { Frames: 64000, Low: true, High: true, Audible: 32000 }, "two-tone");
var reversed = new SignalMeter(16000);
reversed.Push(samples.Reverse().ToArray());
Check(!reversed.Reading.High, "tone order");
var quiet = new SignalMeter(48000);
quiet.Push(new float[48000]);
Check(!quiet.Reading.Verified, "silence");
foreach (int rate in new[] { 44100, 48000, 96000 })
{
    var stereo = new PcmFormat(rate, 2, 32, true);
    var data = new byte[rate * 2 * 8];
    for (int n = 0; n < rate * 2; n++)
        BitConverter.TryWriteBytes(data.AsSpan(n * 8), (float)Math.Sin(Math.Tau * (n < rate ? 440 : 880) * n / rate));
    var test = new SignalMeter(rate);
    foreach (var packet in stereo.Mono(data).Chunk(811)) test.Push(packet);
    Check(test.Reading.High, $"resampled stereo {rate}");
}
Check(new PcmFormat(48000,1,24,false).Mono([0,0,128])[0] == -1, "PCM24");
Check(new PcmFormat(48000,1,32,false).Mono([0,0,0,128])[0] == -1, "PCM32");
Check(new PcmFormat(48000,1,8,false).Mono([128])[0] == 0, "PCM8");
Check(new PcmFormat(48000,1,32,true).Mono(BitConverter.GetBytes(float.NaN))[0] == 0, "float NaN");
Check(new PcmFormat(48000,6,16,false,63).Mono([0,0,0,0,0,0,255,127,0,0,0,0])[0] == 0, "LFE");
Console.WriteLine($"PASS PCM / Goertzel · synthetic file only · {meter.Reading}");
Checks.Run(dir);
if (args.Length > 1) Checks.Speech(Path.GetFullPath(Path.Combine(dir,"../models")), args[1], args.Length > 2 ? int.Parse(args[2]) : 1);
CaptureChecks.RunFiles(dir, args.Length > 1 ? args[1] : null);
