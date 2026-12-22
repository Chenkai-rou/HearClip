using SherpaOnnx;

namespace HearClip.Speech;

/// Each instance and its stream are confined to one worker. The versioned native
/// feature extractor accepts a source rate and resamples to the model's 16 kHz.
public sealed class LocalDecoder : IDisposable
{
    readonly OnlineRecognizer recognizer;
    readonly OnlineStream stream;
    readonly int rate;
    readonly Action<double, double, string> emit;
    long segmentStart, samples;
    string last = "";
    public LocalDecoder(string models, bool english, int sourceRate, Action<double, double, string> emit)
    {
        rate = sourceRate;
        this.emit = emit;
        var path = Path.Combine(models, english ? "en" : "zh");
        string FilePath(string name)
        {
            var file = Path.Combine(path, name);
            if (!File.Exists(file) || new FileInfo(file).Length == 0)
                throw new FileNotFoundException("离线语音资源缺失，请重新安装。");
            return file;
        }
        var config = new OnlineRecognizerConfig();
        config.FeatConfig.SampleRate = 16000;
        config.FeatConfig.FeatureDim = 80;
        config.ModelConfig.Transducer.Encoder = FilePath("encoder.int8.onnx");
        config.ModelConfig.Transducer.Decoder = FilePath("decoder.onnx");
        config.ModelConfig.Transducer.Joiner = FilePath("joiner.int8.onnx");
        config.ModelConfig.Tokens = FilePath("tokens.txt");
        config.ModelConfig.Provider = "cpu";
        config.ModelConfig.NumThreads = 2;
        config.ModelConfig.Debug = 0;
        config.EnableEndpoint = 1;
        config.Rule1MinTrailingSilence = 2.4f;
        config.Rule2MinTrailingSilence = 1.1f;
        config.Rule3MinUtteranceLength = 25;
        config.DecodingMethod = "greedy_search";
        recognizer = new OnlineRecognizer(config);
        try
        {
            stream = recognizer.CreateStream();
            // The first spoken phoneme can coincide with the first loopback packet.
            // Provide neutral left context without adding it to the user timeline.
            if (english) stream.AcceptWaveform(rate, new float[rate / 5]);
        }
        catch { recognizer.Dispose(); throw; }
    }
    public void Accept(float[] pcm)
    {
        stream.AcceptWaveform(rate, pcm);
        samples += pcm.Length;
        Decode(false);
    }
    public void Finish()
    {
        // Right context is not speech time. Keep the last chunk on the input timeline.
        stream.AcceptWaveform(rate, new float[rate * 8 / 10]);
        stream.InputFinished();
        Decode(true);
    }
    private void Decode(bool final)
    {
        bool changed = false;
        while (recognizer.IsReady(stream))
        {
            recognizer.Decode(stream);
            changed = true;
        }
        if (!changed && !final) return;
        string text = recognizer.GetResult(stream).Text.Trim();
        if (text.Length > 0 && text != last)
        {
            emit((double)segmentStart / rate, (double)samples / rate, text);
            last = text;
        }
        if (!final && recognizer.IsEndpoint(stream))
        {
            recognizer.Reset(stream);
            segmentStart = samples;
            last = "";
        }
    }
    public void Dispose() { stream.Dispose(); recognizer.Dispose(); }
}
