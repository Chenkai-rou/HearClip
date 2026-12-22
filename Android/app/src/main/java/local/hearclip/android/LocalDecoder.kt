package local.hearclip.android

import android.content.res.AssetManager
import com.k2fsa.sherpa.onnx.*

/** Synchronous, worker-confined. The sample rate is the source's actual rate.
 * sherpa's feature extractor resamples incoming PCM to the model's 16 kHz. */
class LocalDecoder(
    assets: AssetManager, english: Boolean, private val rate: Int,
    private val onText: (Double, Double, String) -> Unit
) : Decoder {
    private val recognizer: OnlineRecognizer
    private val stream: OnlineStream
    private var consumed = 0L
    private var segmentStart = 0L
    private var last = ""
    init {
        val base = if (english) "models/en" else "models/zh"
        val model = OnlineModelConfig().apply {
            transducer = OnlineTransducerModelConfig().apply {
                encoder = "$base/encoder.int8.onnx"
                decoder = "$base/decoder.onnx"
                joiner = "$base/joiner.int8.onnx"
            }
            tokens = "$base/tokens.txt"
            numThreads = 2
            provider = "cpu"
            debug = false
        }
        val config = OnlineRecognizerConfig().apply {
            featConfig = FeatureConfig().apply { sampleRate = 16000; featureDim = 80 }
            modelConfig = model
            enableEndpoint = true
            endpointConfig = EndpointConfig(
                EndpointRule(false, 2.4f, 0f),
                EndpointRule(true, 1.1f, 0f),
                EndpointRule(false, 0f, 25f))
            decodingMethod = "greedy_search"
        }
        recognizer = OnlineRecognizer(assets, config)
        try { stream = recognizer.createStream() }
        catch (e: Throwable) { recognizer.release(); throw e }
    }
    private fun decode(final: Boolean) {
        var changed = false
        while (recognizer.isReady(stream)) {
            recognizer.decode(stream)
            changed = true
        }
        if (!changed && !final) return
        val value = recognizer.getResult(stream).text.trim()
        if (value.isNotEmpty() && value != last) {
            last = value
            onText(segmentStart.toDouble() / rate, consumed.toDouble() / rate, value)
        }
        if (!final && recognizer.isEndpoint(stream)) {
            recognizer.reset(stream)
            segmentStart = consumed
            last = ""
        }
    }
    override fun accept(pcm: FloatArray) {
        stream.acceptWaveform(pcm, rate)
        consumed += pcm.size
        decode(false)
    }
    override fun finish() {
        // Supply right context without lengthening the user's timeline.
        stream.acceptWaveform(FloatArray(rate * 8 / 10), rate)
        stream.inputFinished()
        decode(true)
    }
    override fun close() { stream.release(); recognizer.release() }
}
