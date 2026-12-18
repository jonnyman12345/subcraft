package local.subcraft.android

import android.content.Context
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder

data class SpeechConfig(
    var model: String = "base",
    var language: String = "auto",
    var translate: Boolean = true,
    var target: String = "zh",
    var llmBaseURL: String = "",
    var llmApiKey: String = "",
    var llmModel: String = "",
    var llmFast: Boolean = true,
    var systemPrompt: String = "",
)

object ConfigStore {
    private const val PREFS = "subcraft"
    private const val KEY = "speech_config"

    fun load(ctx: Context): SpeechConfig {
        val s = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null) ?: return SpeechConfig()
        return try {
            val o = JSONObject(s)
            SpeechConfig(
                model = o.optString("model", "base"),
                language = o.optString("language", "auto"),
                translate = o.optBoolean("translate", true),
                target = o.optString("target", "zh"),
                llmBaseURL = o.optString("llmBaseURL", ""),
                llmApiKey = o.optString("llmApiKey", ""),
                llmModel = o.optString("llmModel", ""),
                llmFast = o.optBoolean("llmFast", true),
                systemPrompt = o.optString("systemPrompt", ""),
            )
        } catch (_: Throwable) {
            SpeechConfig()
        }
    }

    fun save(ctx: Context, c: SpeechConfig) {
        val o = JSONObject().apply {
            put("model", c.model)
            put("language", c.language)
            put("translate", c.translate)
            put("target", c.target)
            put("llmBaseURL", c.llmBaseURL)
            put("llmApiKey", c.llmApiKey)
            put("llmModel", c.llmModel)
            put("llmFast", c.llmFast)
            put("systemPrompt", c.systemPrompt)
        }
        ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, o.toString()).apply()
    }
}

/** Decode the first audio track of a video Uri to 16 kHz mono 16-bit PCM WAV. */
object AudioExtractor {
    private class ShortBuf(cap: Int = 16_000 * 30) {
        private var a = ShortArray(cap)
        var size = 0
        fun add(v: Short) {
            if (size == a.size) a = a.copyOf(a.size * 2)
            a[size++] = v
        }
        operator fun get(i: Int): Short = a[i]
    }

    private fun MediaFormat.intOr(key: String, def: Int) = if (containsKey(key)) getInteger(key) else def
    private fun MediaFormat.longOr(key: String, def: Long) = if (containsKey(key)) getLong(key) else def

    fun extractWav(context: Context, uri: Uri, out: File): Double {
        run {
            val ex = MediaExtractor()
            if (uri.scheme == "file") {
                ex.setDataSource(uri.path!!)
            } else {
                ex.setDataSource(context, uri, null)
            }
            var track = -1
            var mime = ""
            for (i in 0 until ex.trackCount) {
                val f = ex.getTrackFormat(i)
                val m = f.getString(MediaFormat.KEY_MIME) ?: continue
                if (m.startsWith("audio/")) {
                    track = i
                    mime = m
                    break
                }
            }
            if (track < 0) {
                ex.release()
                throw IllegalStateException("这个视频没有音轨")
            }
            val fmt = ex.getTrackFormat(track)
            var sampleRate = fmt.intOr(MediaFormat.KEY_SAMPLE_RATE, 44100)
            var channels = fmt.intOr(MediaFormat.KEY_CHANNEL_COUNT, 1)
            val durUs = fmt.longOr(MediaFormat.KEY_DURATION, 0L)
            ex.selectTrack(track)
            val codec = MediaCodec.createDecoderByType(mime)
            codec.configure(fmt, null, null, 0)
            codec.start()
            val mono = ShortBuf()
            val info = MediaCodec.BufferInfo()
            var inEOS = false
            var outEOS = false
            try {
                while (!outEOS) {
                    if (!inEOS) {
                        val idx = codec.dequeueInputBuffer(10_000)
                        if (idx >= 0) {
                            val buf = codec.getInputBuffer(idx)!!
                            val size = ex.readSampleData(buf, 0)
                            if (size < 0) {
                                codec.queueInputBuffer(idx, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                                inEOS = true
                            } else {
                                codec.queueInputBuffer(idx, 0, size, ex.sampleTime, 0)
                                ex.advance()
                            }
                        }
                    }
                    val outIdx = codec.dequeueOutputBuffer(info, 10_000)
                    when {
                        outIdx >= 0 -> {
                            if (info.size > 0) {
                                val buf = codec.getOutputBuffer(outIdx)!!
                                buf.position(info.offset)
                                buf.limit(info.offset + info.size)
                                val sb = buf.order(ByteOrder.LITTLE_ENDIAN).asShortBuffer()
                                val arr = ShortArray(sb.remaining())
                                sb.get(arr)
                                val ch = channels.coerceAtLeast(1)
                                val frames = arr.size / ch
                                for (f in 0 until frames) {
                                    var sum = 0
                                    for (c in 0 until ch) sum += arr[f * ch + c]
                                    mono.add((sum / ch).toShort())
                                }
                            }
                            codec.releaseOutputBuffer(outIdx, false)
                            if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) outEOS = true
                        }
                        outIdx == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                            val of = codec.outputFormat
                            sampleRate = of.intOr(MediaFormat.KEY_SAMPLE_RATE, sampleRate)
                            channels = of.intOr(MediaFormat.KEY_CHANNEL_COUNT, channels)
                        }
                    }
                }
            } finally {
                codec.stop()
                codec.release()
                ex.release()
            }
            if (mono.size == 0) throw IllegalStateException("没有解码到音频数据")
            val ratio = 16000.0 / sampleRate.coerceAtLeast(1)
            val outLen = (mono.size * ratio).toInt().coerceAtLeast(1)
            val pcm = ByteArray(outLen * 2)
            for (i in 0 until outLen) {
                val pos = i / ratio
                val i0 = pos.toInt().coerceIn(0, mono.size - 1)
                val i1 = (i0 + 1).coerceAtMost(mono.size - 1)
                val frac = pos - i0
                val v = (mono[i0] * (1 - frac) + mono[i1] * frac).toInt().coerceIn(-32768, 32767)
                pcm[i * 2] = (v and 0xFF).toByte()
                pcm[i * 2 + 1] = ((v shr 8) and 0xFF).toByte()
            }
            out.parentFile?.mkdirs()
            FileOutputStream(out).use { fos ->
                fos.write(wavHeader(pcm.size, 16000))
                fos.write(pcm)
            }
            return durUs / 1_000_000.0
        }
    }

    private fun wavHeader(dataLen: Int, rate: Int): ByteArray {
        val h = ByteBuffer.allocate(44).order(ByteOrder.LITTLE_ENDIAN)
        h.put("RIFF".toByteArray())
        h.putInt(36 + dataLen)
        h.put("WAVE".toByteArray())
        h.put("fmt ".toByteArray())
        h.putInt(16)
        h.putShort(1)
        h.putShort(1)
        h.putInt(rate)
        h.putInt(rate * 2)
        h.putShort(2)
        h.putShort(16)
        h.put("data".toByteArray())
        h.putInt(dataLen)
        return h.array()
    }
}

/** Bundled / downloadable ggml whisper models. */
object Models {
    private const val HF = "https://hf-mirror.com/ggerganov/whisper.cpp/resolve/main/"
    const val BASE_ASSET = "models/ggml-base-q5_1.bin"
    private const val BASE_SIZE = 59_707_625L

    val options = listOf(
        Triple("base", "Base（内置 · 离线）", BASE_SIZE),
        Triple("small", "Small（下载 181 MB）", 190_085_487L),
        Triple("large", "Large-v3 Turbo（下载 547 MB）", 574_041_195L),
    )

    /** Lite 版 APK 不打包模型：Base 也改为首次使用时下载。 */
    fun options(ctx: Context): List<Triple<String, String, Long>> {
        val baseLabel = if (assetAvailable(ctx)) "Base（内置 · 离线）" else "Base（下载 57 MB）"
        return listOf(
            Triple("base", baseLabel, BASE_SIZE),
            Triple("small", "Small（下载 181 MB）", 190_085_487L),
            Triple("large", "Large-v3 Turbo（下载 547 MB）", 574_041_195L),
        )
    }

    fun assetAvailable(ctx: Context): Boolean =
        try {
            ctx.assets.open(BASE_ASSET).use { true }
        } catch (_: Throwable) {
            false
        }

    fun label(model: String): String = options.firstOrNull { it.first == model }?.second ?: model

    fun fileFor(ctx: Context, model: String): File {
        val dir = File(ctx.filesDir, "models").apply { mkdirs() }
        val name = when (model) {
            "small" -> "ggml-small-q5_1.bin"
            "large" -> "ggml-large-v3-turbo-q5_0.bin"
            else -> "ggml-base-q5_1.bin"
        }
        return File(dir, name)
    }

    suspend fun ensure(ctx: Context, model: String, onProgress: (Double) -> Unit): File {
        val out = fileFor(ctx, model)
        if (out.exists() && out.length() > 1_000_000) return out
        if (model == "base") {
            if (assetAvailable(ctx)) {
                copyAsset(ctx, out, onProgress)
                return out
            }
            download(HF + out.name, out, BASE_SIZE, onProgress)
            return out
        }
        val total = when (model) {
            "small" -> 190_085_487L
            else -> 574_041_195L
        }
        download(HF + out.name, out, total, onProgress)
        return out
    }

    private suspend fun copyAsset(ctx: Context, out: File, onProgress: (Double) -> Unit) {
        val part = File(out.parentFile, out.name + ".part")
        ctx.assets.open(BASE_ASSET).use { input ->
            FileOutputStream(part).use { fos ->
                val buf = ByteArray(256 * 1024)
                var done = 0L
                var last = -1
                while (true) {
                    currentCoroutineContext().ensureActive()
                    val n = input.read(buf)
                    if (n < 0) break
                    fos.write(buf, 0, n)
                    done += n
                    val pct = (done * 100 / BASE_SIZE).toInt()
                    if (pct != last) {
                        last = pct
                        onProgress(done.toDouble() / BASE_SIZE)
                    }
                }
            }
        }
        if (part.length() < 1_000_000) {
            part.delete()
            throw IllegalStateException("内置模型复制失败")
        }
        if (out.exists()) out.delete()
        if (!part.renameTo(out)) throw IllegalStateException("无法保存模型文件")
        onProgress(1.0)
    }

    private suspend fun download(url: String, out: File, total: Long, onProgress: (Double) -> Unit) {
        val part = File(out.parentFile, out.name + ".part")
        if (part.exists()) part.delete()
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.instanceFollowRedirects = true
        conn.connectTimeout = 20_000
        conn.readTimeout = 30_000
        try {
            conn.connect()
            if (conn.responseCode !in 200..299) throw IllegalStateException("下载模型失败：HTTP ${conn.responseCode}")
            conn.inputStream.use { input ->
                FileOutputStream(part).use { fos ->
                    val buf = ByteArray(256 * 1024)
                    var done = 0L
                    var last = -1
                    while (true) {
                        currentCoroutineContext().ensureActive()
                        val n = input.read(buf)
                        if (n < 0) break
                        fos.write(buf, 0, n)
                        done += n
                        val pct = (done * 100 / total).toInt()
                        if (pct != last) {
                            last = pct
                            onProgress(done.toDouble() / total)
                        }
                    }
                }
            }
        } finally {
            conn.disconnect()
        }
        if (part.length() < 1_000_000) {
            part.delete()
            throw IllegalStateException("模型下载不完整")
        }
        if (out.exists()) out.delete()
        if (!part.renameTo(out)) throw IllegalStateException("无法保存模型文件")
        onProgress(1.0)
    }
}

object LlmClient {
    private fun base(cfg: SpeechConfig) = cfg.llmBaseURL.trim().trimEnd('/')

    private fun http(method: String, url: String, key: String, body: String? = null): String {
        val conn = URL(url).openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 15_000
        conn.readTimeout = 240_000
        if (key.isNotBlank()) conn.setRequestProperty("Authorization", "Bearer ${key.trim()}")
        if (body != null) {
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json; charset=utf-8")
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
        }
        val code = conn.responseCode
        val stream = if (code in 200..299) conn.inputStream else conn.errorStream
        val text = stream?.bufferedReader(Charsets.UTF_8)?.use { it.readText() } ?: ""
        conn.disconnect()
        if (code !in 200..299) throw IllegalStateException("接口返回 $code：${text.take(200)}")
        return text
    }

    fun fetchModels(cfg: SpeechConfig): List<String> {
        val b = base(cfg)
        if (b.isBlank()) throw IllegalStateException("请先填写接口地址")
        val res = http("GET", "$b/models", cfg.llmApiKey)
        val arr = JSONObject(res).optJSONArray("data") ?: JSONArray()
        return (0 until arr.length()).mapNotNull {
            arr.optJSONObject(it)?.optString("id")?.takeIf { s -> s.isNotBlank() }
        }
    }

    private fun chat(cfg: SpeechConfig, system: String, user: String): String {
        val b = base(cfg)
        if (b.isBlank()) throw IllegalStateException("请先填写接口地址")
        if (cfg.llmModel.isBlank()) throw IllegalStateException("请先填写模型名称")
        val body = JSONObject().apply {
            put("model", cfg.llmModel.trim())
            put(
                "messages",
                JSONArray().apply {
                    put(JSONObject().put("role", "system").put("content", system))
                    put(JSONObject().put("role", "user").put("content", user))
                },
            )
            put("temperature", 0.2)
            put("max_tokens", 4096)
            put("stream", false)
            if (cfg.llmFast) put("reasoning_effort", "none")
        }
        val res = http("POST", "$b/chat/completions", cfg.llmApiKey, body.toString())
        val content = JSONObject(res)
            .optJSONArray("choices")?.optJSONObject(0)
            ?.optJSONObject("message")?.optString("content") ?: ""
        if (content.isBlank()) throw IllegalStateException("接口未返回文本")
        return content
    }

    fun translateBatch(cfg: SpeechConfig, texts: List<String>, targetName: String): List<String> {
        val custom = cfg.systemPrompt.trim()
        val baseText = "你是专业的影视字幕翻译。把用户提供的每条字幕翻译成$targetName，保持口语自然、简洁，人名地名保留，不要合并或拆分条目。"
        val rule = "只返回 JSON 字符串数组，长度必须与输入相同，不要任何解释或 Markdown。"
        val system = if (custom.isEmpty()) baseText + rule
        else "$custom\n\n请把用户提供的每条字幕翻译成$targetName。$rule"
        val user = JSONArray().apply { texts.forEach { put(it) } }.toString()
        var last: Throwable? = null
        repeat(2) {
            try {
                val content = chat(cfg, system, user).trim()
                return parseStringArray(content, texts.size)
            } catch (e: Throwable) {
                last = e
            }
        }
        throw last ?: IllegalStateException("翻译失败")
    }

    suspend fun translateAll(
        cfg: SpeechConfig,
        texts: List<String>,
        targetName: String,
        onProgress: (Double, Int, Int) -> Unit,
    ): List<String> {
        val out = ArrayList<String>(texts.size)
        var i = 0
        val batch = 20
        while (i < texts.size) {
            currentCoroutineContext().ensureActive()
            val slice = texts.subList(i, minOf(i + batch, texts.size))
            val t = translateBatch(cfg, slice, targetName)
            if (t.size != slice.size) throw IllegalStateException("翻译结果条数不匹配")
            out.addAll(t)
            i += slice.size
            onProgress(i.toDouble() / texts.size, i, texts.size)
        }
        return out
    }

    fun parseStringArray(raw: String, expected: Int): List<String> {
        var s = raw.trim()
        if (s.startsWith("```")) {
            s = s.substringAfter('\n', s)
            if (s.endsWith("```")) s = s.dropLast(3)
            s = s.trim()
        }
        val a = s.indexOf('[')
        val b = s.lastIndexOf(']')
        if (a >= 0 && b > a) {
            try {
                val ja = JSONArray(s.substring(a, b + 1))
                if (ja.length() == expected) {
                    return (0 until ja.length()).map { ja.optString(it).trim() }
                }
            } catch (_: Throwable) {
            }
        }
        val lines = s.lines().map { it.trim() }.filter { it.isNotEmpty() }
        if (lines.size == expected) {
            return lines.map { l ->
                l.replaceFirst(Regex("^\\s*\\d+[.、:：)]\\s*"), "").removePrefix("- ").trim('"', '“', '”')
            }
        }
        throw IllegalStateException("翻译结果格式无法解析")
    }
}

/** Rough script check used to skip translation when the speech already matches the target. */
fun looksLikeTarget(text: String, target: String): Boolean {
    var han = 0
    var kana = 0
    var hangul = 0
    var latin = 0
    for (ch in text) {
        val c = ch.code
        when {
            c in 0x4E00..0x9FFF -> han++
            c in 0x3040..0x30FF -> kana++
            c in 0xAC00..0xD7AF -> hangul++
            ch in 'A'..'Z' || ch in 'a'..'z' -> latin++
        }
    }
    val letters = han + kana + hangul + latin
    if (letters == 0) return false
    return if (target == "zh") {
        han.toDouble() / letters > 0.55 && kana == 0 && hangul == 0
    } else {
        latin.toDouble() / letters > 0.8
    }
}
