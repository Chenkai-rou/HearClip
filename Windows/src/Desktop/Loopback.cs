using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Channels;
using HearClip.Core;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace HearClip;

internal record Output(string? Id, string Name)
{
    public override string ToString() => Name;
}


// One worker owns all COM objects for the lifetime of a single capture.
// DataFlow.Render is checked even for persisted or explicitly selected IDs.
internal static class Loopback
{
    public static List<Output> ListOutputs()
    {
        using var e = new MMDeviceEnumerator();
        var list = new List<Output>();
        if (e.HasDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia))
        {
            using var current = e.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            list.Add(new(null, $"默认 · {current.FriendlyName}"));
        }
        string? communications = null;
        if (e.HasDefaultAudioEndpoint(DataFlow.Render, Role.Communications))
        {
            using var voice = e.GetDefaultAudioEndpoint(DataFlow.Render, Role.Communications);
            communications = voice.ID;
        }
        foreach (var device in e.EnumerateAudioEndPoints(DataFlow.Render, DeviceState.Active))
        {
            using (device)
                list.Add(new(device.ID, device.FriendlyName + (communications == device.ID ? "  · 通信" : "")));
        }
        return list;
    }

    static PcmFormat Describe(WaveFormat w)
    {
        var floating = w.Encoding == WaveFormatEncoding.IeeeFloat;
        int mask = 0;
        if (w is WaveFormatExtensible ex)
        {
            floating = ex.SubFormat == new Guid("00000003-0000-0010-8000-00aa00389b71");
            if (!floating && ex.SubFormat != new Guid("00000001-0000-0010-8000-00aa00389b71"))
                throw new NotSupportedException("该输出使用非 PCM 音频格式。");
            // NAudio 2 serializes a 4-byte length prefix then WAVEFORMATEXTENSIBLE.
            using var data = new MemoryStream();
            using var writer = new BinaryWriter(data);
            ex.Serialize(writer);
            mask = BitConverter.ToInt32(data.GetBuffer(), checked((int)data.Length - 20));
        }
        else if (!floating && w.Encoding != WaveFormatEncoding.Pcm)
            throw new NotSupportedException("该输出使用非 PCM 音频格式。");
        var fmt = new PcmFormat(w.SampleRate, w.Channels, w.BitsPerSample, floating, mask);
        fmt.Validate();
        if (w.BlockAlign != fmt.FrameBytes) throw new NotSupportedException("不支持该设备的声道对齐方式。");
        return fmt;
    }

    public static void Capture(string? endpoint, ChannelWriter<Packet> queue,
        ManualResetEventSlim stop, CancellationToken abort, Action<PcmFormat, string> onReady)
    {
        Exception? failure = null;
        try
        {
            using var enumerator = new MMDeviceEnumerator();
            using var device = endpoint == null
                ? enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia)
                : enumerator.GetDevice(endpoint);
            if (device.DataFlow != DataFlow.Render || device.State != DeviceState.Active)
                throw new InvalidOperationException("选中的播放设备不可用，请刷新后重选。");
            string id = device.ID;
            using var client = device.AudioClient;
            var mix = client.MixFormat;
            var format = Describe(mix);
            client.Initialize(AudioClientShareMode.Shared, AudioClientStreamFlags.Loopback,
                1_000_000, 0, mix, Guid.Empty);
            var capture = client.AudioCaptureClient;
            long received = 0;
            void Drain()
            {
                while (!abort.IsCancellationRequested && capture.GetNextPacketSize() > 0)
                {
                    var ptr = capture.GetBuffer(out int frames, out var flags, out _, out long stamp);
                    if (frames <= 0) break;
                    try
                    {
                        bool silent = (flags & AudioClientBufferFlags.Silent) != 0;
                        bool gap = received != 0 && (flags & AudioClientBufferFlags.DataDiscontinuity) != 0;
                        var bytes = silent ? Array.Empty<byte>() : new byte[checked(frames * format.FrameBytes)];
                        if (!silent)
                        {
                            if (ptr == IntPtr.Zero) throw new IOException("系统返回了空的播放缓冲区。");
                            Marshal.Copy(ptr, bytes, 0, bytes.Length);
                        }
                        if (!queue.TryWrite(new Packet(bytes, frames, gap, stamp)))
                            throw new IOException("音频处理积压，已停止。请关闭高负载应用后重试。");
                        received += frames;
                    }
                    finally { capture.ReleaseBuffer(frames); }
                }
            }
            if (stop.IsSet || abort.IsCancellationRequested) return;
            client.Start();
            try
            {
                onReady(format, device.FriendlyName);
                var watch = Stopwatch.StartNew();
                while (!stop.Wait(6, abort))
                {
                    Drain();
                    if (watch.ElapsedMilliseconds < 700) continue;
                    watch.Restart();
                    if (device.State != DeviceState.Active)
                        throw new IOException("播放设备已断开，请选择新输出后重新开始。");
                    if (endpoint == null)
                    {
                        using var now = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
                        if (now.ID != id) throw new IOException($"默认输出已切换至 {now.FriendlyName}，请重新开始。");
                    }
                }
            }
            finally { client.Stop(); }
            if (!abort.IsCancellationRequested) Drain();
        }
        catch (OperationCanceledException) when (abort.IsCancellationRequested) { }
        catch (Exception ex)
        {
            failure = ex is COMException
                ? new IOException($"系统播放采集失败（0x{ex.HResult:X8}），请确认输出设备仍在工作后重新开始。")
                : ex;
        }
        finally { queue.TryComplete(failure); }
    }
}
