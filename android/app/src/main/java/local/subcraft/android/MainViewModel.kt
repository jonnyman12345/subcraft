package local.subcraft.android

import android.app.Application
import android.net.Uri
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import dev.ffmpegkit.whisper.Whisper
import dev.ffmpegkit.whisper.WhisperConfig
import dev.ffmpegkit.whisper.WhisperModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.Locale

class MainViewModel(app: Application) : AndroidViewModel(app) {
    var videoUri by mutableStateOf<Uri?>(null); private set
    var videoName by mutableStateOf(""); private set
    var duration by mutableStateOf(0.0); private set
    var cues by mutableStateOf<List<Cue>>(emptyList()); private set
    var selectedId by mutableStateOf<Long?>(null)
    var status by mutableStateOf(""); private set
    var error by mutableStateOf<String?>(null); private set

    var config by mutableStateOf(ConfigStore.load(app)); private set
    var speechRunning by mutableStateOf(false); private set
    var speechPhase by mutableStateOf(""); private set
    var speechProgress by mutableStateOf<Float?>(null); private set
    var speechSummary by mutableStateOf(""); private set
    var speechError by mutableStateOf(""); private set
    var connectionText by mutableStateOf(""); private set
    var connectionTesting by mutableStateOf(false); private set
    var canUndo by mutableStateOf(false); private set
    var canRedo by mutableStateOf(false); private set

    private val history = ArrayDeque<Snapshot>()
    private val future = ArrayDeque<Snapshot>()
    private var speechJob: Job? = null

    fun notify(s: String) {
        if (s.isNotEmpty()) {
            status = s
            error = null
        }
    }

    fun clearMessages() {
        status = ""
        error = null
    }

    fun openVideo(uri: Uri, name: String) {
        videoUri = uri
        videoName = name.ifBlank { uri.lastPathSegment ?: "视频" }
        duration = 0.0
        cues = emptyList()
        selectedId = null
        status = ""
        error = null
        speechSummary = ""
        speechError = ""
        connectionText = ""
        history.clear()
        future.clear()
        syncHistory()
    }

    fun onPlayerDuration(d: Double) {
        if (d.isFinite() && d > 0 && d != duration) duration = d
    }

    fun updateConfig(c: SpeechConfig) {
        config = c
        ConfigStore.save(getApplication(), c)
    }

    private fun syncHistory() {
        canUndo = history.isNotEmpty()
        canRedo = future.isNotEmpty()
    }

    private fun mark() {
        history.addLast(Snapshot(cues, selectedId))
        if (history.size > 60) history.removeFirst()
        future.clear()
        syncHistory()
    }

    fun undo() {
        val s = history.removeLastOrNull() ?: return
        future.addLast(Snapshot(cues, selectedId))
        cues = s.cues
        selectedId = s.selectedId
        status = ""
        error = null
        syncHistory()
    }

    fun redo() {
        val s = future.removeLastOrNull() ?: return
        history.addLast(Snapshot(cues, selectedId))
        cues = s.cues
        selectedId = s.selectedId
        status = ""
        error = null
        syncHistory()
    }

    fun addCue(at: Double) {
        val sel = cues.firstOrNull { it.id == selectedId }
        val start = (sel?.end ?: at).coerceAtLeast(0.0)
        val next = cues.filter { it.start >= start }.minOfOrNull { it.start } ?: Double.MAX_VALUE
        val limit = if (duration > 0) duration else start + 3.0
        val stop = minOf(limit, next, start + 3.0)
        if (stop - start < 0.1) {
            error = "这里没有空位，请把播放位置移到空白处或缩短已有字幕。"
            return
        }
        val c = Cue(Subs.newId(), start, stop, "新字幕")
        mark()
        cues = (cues + c).sortedBy { it.start }
        selectedId = c.id
        status = ""
        error = null
    }

    /** Returns an error message, or null on success. */
    fun updateCue(c: Cue): String? {
        val msg = Subs.validate(c, cues, duration, c.id)
        if (msg != null) return msg
        mark()
        cues = cues.map { if (it.id == c.id) c else it }.sortedBy { it.start }
        selectedId = c.id
        status = ""
        error = null
        return null
    }

    fun deleteCue(id: Long) {
        mark()
        cues = cues.filter { it.id != id }
        if (selectedId == id) selectedId = null
        status = ""
    }

    fun importSubs(text: String): String? {
        val parsed = Subs.parse(text) ?: return "未找到有效的 UTF-8 SRT / VTT 字幕"
        if (duration > 0 && parsed.last().end > duration + 0.1) return "字幕时长超过视频。请先打开对应视频。"
        if (parsed.zipWithNext().any { (a, b) -> a.end > b.start + 0.1 }) return "字幕存在时间重叠，请先校正后再导入。"
        mark()
        cues = parsed
        selectedId = parsed.first().id
        status = "已导入 ${parsed.size} 条"
        return null
    }

    fun exportText(vtt: Boolean): String = if (vtt) Subs.encodeVtt(cues) else Subs.encodeSrt(cues)

    fun testConnection() {
        if (connectionTesting) return
        connectionTesting = true
        connectionText = ""
        viewModelScope.launch(Dispatchers.IO) {
            val result = try {
                val ids = LlmClient.fetchModels(config)
                if (ids.isNotEmpty()) "连接成功，发现 ${ids.size} 个模型（如 ${ids.first()}）"
                else "连接成功，但接口没有返回模型"
            } catch (e: Throwable) {
                "连接失败：${e.message ?: e.javaClass.simpleName}"
            }
            withContext(Dispatchers.Main) {
                connectionText = result
                connectionTesting = false
            }
        }
    }

    fun startSpeech() {
        val uri = videoUri ?: return
        if (speechRunning) return
        val cfg = config
        if (cfg.translate && (cfg.llmBaseURL.isBlank() || cfg.llmModel.isBlank())) {
            speechError = "请先在「大模型接口」填写接口地址和模型名称，或关闭「识别后翻译」"
            return
        }
        speechRunning = true
        speechError = ""
        speechSummary = ""
        speechProgress = null
        speechPhase = "准备…"
        speechJob = viewModelScope.launch {
            val ctx = getApplication<Application>()
            var model: WhisperModel? = null
            try {
                val wav = File(ctx.cacheDir, "asr-input.wav")
                speechPhase = "提取音频…"
                withContext(Dispatchers.IO) { AudioExtractor.extractWav(ctx, uri, wav) }
                currentCoroutineContext().ensureActive()

                val modelFile = withContext(Dispatchers.IO) {
                    Models.ensure(ctx, cfg.model) { p ->
                        viewModelScope.launch(Dispatchers.Main) {
                            if (speechRunning) {
                                val label = if (cfg.model == "base" && Models.assetAvailable(ctx)) "复制内置模型" else "下载语音模型"
                                speechPhase = "$label ${(p * 100).toInt()}%"
                                speechProgress = p.toFloat()
                            }
                        }
                    }
                }
                currentCoroutineContext().ensureActive()

                speechPhase = "加载语音模型…"
                speechProgress = null
                model = withContext(Dispatchers.IO) { Whisper.loadModel(ctx, modelFile.absolutePath) }
                currentCoroutineContext().ensureActive()

                speechPhase = "本机识别中…"
                val threads = Runtime.getRuntime().availableProcessors().coerceIn(4, 8)
                val result = withContext(Dispatchers.Default) {
                    Whisper.transcribe(
                        model!!,
                        wav.absolutePath,
                        WhisperConfig(language = cfg.language, translate = false, threads = threads),
                    )
                }
                currentCoroutineContext().ensureActive()

                val limit = if (duration > 0) duration else Double.MAX_VALUE
                var out = Subs.fromSegments(
                    result.segments.map { Triple(it.startMs / 1000.0, it.endMs / 1000.0, it.text) },
                    limit,
                )
                if (out.isEmpty()) throw IllegalStateException("没有识别到语音。请确认视频里有清晰的人声。")

                var translated = 0
                var note = ""
                if (cfg.translate) {
                    val fullText = out.joinToString(" ") { it.text }
                    if (looksLikeTarget(fullText, cfg.target)) {
                        note = "识别语言与翻译目标相同，已跳过翻译"
                    } else {
                        val targetName = if (cfg.target == "zh") "简体中文" else "English"
                        try {
                            speechPhase = "翻译中…"
                            val texts = out.map { it.text }
                            val translatedTexts = withContext(Dispatchers.IO) {
                                LlmClient.translateAll(cfg, texts, targetName) { frac, done, total ->
                                    viewModelScope.launch(Dispatchers.Main) {
                                        if (speechRunning) {
                                            speechPhase = "翻译中 $done / $total…"
                                            speechProgress = frac.toFloat()
                                        }
                                    }
                                }
                            }
                            out = out.mapIndexed { i, c -> Cue(c.id, c.start, c.end, translatedTexts[i], c.text) }
                            translated = translatedTexts.size
                        } catch (e: CancellationException) {
                            throw e
                        } catch (e: Throwable) {
                            note = "翻译失败：${e.message ?: "未知错误"}（已保留识别结果）"
                        }
                    }
                }

                mark()
                cues = out
                selectedId = out.first().id
                status = "已识别 ${out.size} 条" + if (translated > 0) " · 已翻译" else ""
                speechSummary = "识别完成：${out.size} 条字幕" + if (translated > 0) "，已翻译 $translated 条" else ""
                speechError = note
            } catch (e: CancellationException) {
                speechError = "已取消"
            } catch (e: Throwable) {
                speechError = e.message ?: e.javaClass.simpleName
            } finally {
                try {
                    model?.let { Whisper.releaseModel(it) }
                } catch (_: Throwable) {
                }
                speechRunning = false
                speechPhase = ""
                speechProgress = null
            }
        }
    }

    fun cancelSpeech() {
        speechJob?.cancel()
    }

    fun clock(sec: Double): String {
        if (!sec.isFinite() || sec <= 0) return "00:00"
        val s = sec.toInt()
        return String.format(Locale.US, "%02d:%02d", s / 60, s % 60)
    }

    override fun onCleared() {
        speechJob?.cancel()
        super.onCleared()
    }
}
