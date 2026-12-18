package local.subcraft.android

import android.net.Uri
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import dev.ffmpegkit.whisper.Whisper
import dev.ffmpegkit.whisper.WhisperConfig
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.File

@RunWith(AndroidJUnit4::class)
class CorePipelineTest {
    @Test
    fun extractTranscribeTranslate() = runBlocking {
        val inst = InstrumentationRegistry.getInstrumentation()
        val ctx = inst.targetContext
        val args = InstrumentationRegistry.getArguments()

        // 1. copy the test webm (VP9 + Opus) from the test APK assets
        val video = File(ctx.cacheDir, "test.webm")
        inst.context.assets.open("test.webm").use { input -> video.outputStream().use { input.copyTo(it) } }

        // 2. decode audio track to 16 kHz mono WAV
        val wav = File(ctx.cacheDir, "test.wav")
        val dur = AudioExtractor.extractWav(ctx, Uri.fromFile(video), wav)
        println("TEST duration=$dur wav=${wav.length()}")
        assertTrue("wav too small", wav.length() > 16000L * 2)

        // 3. on-device whisper.cpp (bundled base model)
        val modelFile = Models.ensure(ctx, "base") { }
        assertTrue("model missing", modelFile.length() > 1_000_000)
        val model = Whisper.loadModel(ctx, modelFile.absolutePath)
        val result = Whisper.transcribe(
            model, wav.absolutePath,
            WhisperConfig(language = "auto", translate = false, threads = 4),
        )
        Whisper.releaseModel(model)
        println("TEST text=${result.text}")
        println("TEST segments=" + result.segments.joinToString { "${it.startMs}-${it.endMs}:${it.text}" })
        assertTrue("no segments", result.segments.isNotEmpty())
        val lower = result.text.lowercase()
        assertTrue(
            "unexpected text: ${result.text}",
            lower.contains("hello") || lower.contains("speech") || lower.contains("recognition"),
        )

        // 4. LLM translation through the emulator's host loopback
        val key = args.getString("llmKey") ?: ""
        if (key.isNotEmpty()) {
            val base = args.getString("llmBase") ?: "http://10.0.2.2:18500/v1"
            val cfg = SpeechConfig(
                llmBaseURL = base,
                llmApiKey = key,
                llmModel = args.getString("llmModel") ?: "qwen4-35b-a3b-ud-q4_k_xl",
                llmFast = true,
            )
            val out = LlmClient.translateBatch(
                cfg,
                listOf("Hello everyone. Today we are testing local speech recognition."),
                "简体中文",
            )
            println("TEST translation=$out")
            assertTrue(out.size == 1 && out[0].any { it.code in 0x4E00..0x9FFF })
        }

        // 5. cues + SRT roundtrip
        val cues = Subs.fromSegments(result.segments.map { Triple(it.startMs / 1000.0, it.endMs / 1000.0, it.text) }, dur)
        val srt = Subs.encodeSrt(cues)
        val parsed = Subs.parse(srt)
        assertTrue("srt roundtrip failed", parsed != null && parsed.size == cues.size)
        println("TEST OK cues=${cues.size}")
    }
}
