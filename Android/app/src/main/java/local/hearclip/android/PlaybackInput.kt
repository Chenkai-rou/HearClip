package local.hearclip.android

import android.annotation.SuppressLint
import android.media.*
import android.media.projection.MediaProjection
import android.os.SystemClock
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

interface Decoder : AutoCloseable {
    fun accept(pcm: FloatArray)
    fun finish()
}

/** Only AudioPlaybackCaptureConfiguration is an audio source. Never use a hardware input preset. */
class PlaybackInput(
    private val projection: MediaProjection,
    private val makeDecoder: ((Int) -> Decoder)?,
    private val ready: () -> Unit,
    private val level: (Signal) -> Unit,
    private val status: (String) -> Unit,
    private val failure: (String) -> Unit,
    private val finished: () -> Unit
) {
    private val queue = ArrayBlockingQueue<FloatArray>(256)
    private val stopping = AtomicBoolean(false)
    private val aborted = AtomicBoolean(false)
    private val closed = AtomicBoolean(false)

    fun stop() { stopping.set(true) }
    fun cancel() { aborted.set(true); stop() }
    private fun fail(message: String) {
        if (aborted.compareAndSet(false, true)) {
            stop()
            failure(message)
        }
    }

    @SuppressLint("MissingPermission") // Checked before user grants this MediaProjection.
    private fun open(): AudioRecord {
        val config = AudioPlaybackCaptureConfiguration.Builder(projection)
            .addMatchingUsage(AudioAttributes.USAGE_MEDIA)
            .addMatchingUsage(AudioAttributes.USAGE_GAME)
            .addMatchingUsage(AudioAttributes.USAGE_UNKNOWN)
            .build()
        for ((rate, mask) in listOf(
            16000 to AudioFormat.CHANNEL_IN_MONO,
            48000 to AudioFormat.CHANNEL_IN_STEREO,
            44100 to AudioFormat.CHANNEL_IN_STEREO
        )) {
            val minimum = AudioRecord.getMinBufferSize(rate, mask, AudioFormat.ENCODING_PCM_16BIT)
            if (minimum <= 0) continue
            val format = AudioFormat.Builder().setSampleRate(rate).setChannelMask(mask)
                .setEncoding(AudioFormat.ENCODING_PCM_16BIT).build()
            val r = try {
                AudioRecord.Builder().setAudioPlaybackCaptureConfig(config)
                    .setAudioFormat(format)
                    .setBufferSizeInBytes(maxOf(minimum * 3, rate * format.channelCount / 2))
                    .build()
            } catch (_: IllegalArgumentException) { continue }
              catch (_: UnsupportedOperationException) { continue }
            if (r.state == AudioRecord.STATE_INITIALIZED && r.sampleRate == rate &&
                r.channelCount == format.channelCount && r.audioFormat == AudioFormat.ENCODING_PCM_16BIT) return r
            r.release()
        }
        throw IllegalStateException("无法建立允许的播放音频格式")
    }

    fun start() {
        thread(name = "HearClip playback") {
            var recorder: AudioRecord? = null
            try {
                if (aborted.get()) return@thread
                val r = open()
                recorder = r
                if (aborted.get()) return@thread
                val rate = r.sampleRate
                val channels = r.channelCount
                val block = ShortArray(rate / 40 * channels)
                r.startRecording()
                check(r.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                ready()
                thread(name = "HearClip decode") { consume(rate) }
                var empty = 0
                while (!stopping.get()) {
                    val n = r.read(block, 0, block.size, AudioRecord.READ_BLOCKING)
                    if (n < 0 || n % channels != 0) {
                        if (!stopping.get()) fail("读取系统播放音频失败（$n），请重新开始。")
                        break
                    }
                    if (n == 0) {
                        if (++empty >= 100) { fail("没有收到播放帧，请重新授权并检查声源。"); break }
                        Thread.sleep(10)
                        continue
                    }
                    empty = 0
                    val mono = FloatArray(n / channels) { i ->
                        if (channels == 1) block[i] / 32768f
                        else (block[i * 2].toInt() + block[i * 2 + 1]) / 65536f
                    }
                    if (!queue.offer(mono)) { fail("音频处理积压，已停止。请关闭高负载应用后重试。"); break }
                }
            } catch (_: SecurityException) {
                fail("无法使用本次播放采集授权，请重新开始。")
            } catch (e: Exception) {
                fail("系统播放采集失败（${e.javaClass.simpleName}），请检查设备和播放来源。")
            } finally {
                runCatching { recorder?.stop() }
                recorder?.release()
                closed.set(true)
            }
        }
    }

    private fun consume(rate: Int) {
        val meter = SignalMeter(rate)
        val preRoll = ArrayDeque<FloatArray>()
        var decoder: Decoder? = null
        var lastReport = 0L
        var lastAudible = SystemClock.elapsedRealtime()
        var silent = false
        try {
            while (!aborted.get()) {
                val pcm = queue.poll(60, TimeUnit.MILLISECONDS)
                if (pcm == null) {
                    if (closed.get() && queue.isEmpty()) break
                    continue
                }
                meter.push(pcm)
                val reading = meter.reading()
                val now = SystemClock.elapsedRealtime()
                if (now - lastReport >= 200) {
                    level(reading)
                    lastReport = now
                }
                if (reading.db > -70) {
                    lastAudible = now
                    if (silent) { silent = false; status(if (makeDecoder == null) "已收到播放声，请核对来源" else "正在本机转写") }
                } else if (!silent && now - lastAudible > 3500) {
                    silent = true
                    status("当前无有效播放声，请检查是否在播放、声源是否允许采集")
                }
                // In test mode no model is created, and the PCM goes no further.
                if (makeDecoder == null) continue
                if (decoder == null) {
                    preRoll.addLast(pcm)
                    if (preRoll.size > 12) preRoll.removeFirst()
                    if (reading.audible == 0L) continue
                    status("已检测到播放声，正在载入本机模型…")
                    decoder = makeDecoder.invoke(rate)
                    if (aborted.get()) break
                    status("正在本机转写")
                    preRoll.forEach { decoder.accept(it) }
                    preRoll.clear()
                } else decoder.accept(pcm)
            }
            if (!aborted.get()) {
                level(meter.reading())
                decoder?.finish()
                if (!aborted.get()) finished()
            }
        } catch (_: OutOfMemoryError) { fail("内存不足，请关闭其他应用后重试。") }
          catch (_: LinkageError) { fail("无法载入本机识别引擎，请检查安装包和处理器架构。") }
          catch (e: Exception) {
            val stage = if (decoder == null) "识别模型初始化失败" else "本机语音识别中断"
            fail("$stage（${e.javaClass.simpleName}）")
        } finally {
            decoder?.close()
            queue.clear()
        }
    }
}
