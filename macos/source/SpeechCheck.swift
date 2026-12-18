import Foundation
import AppKit

@main struct SpeechCheck {
    @MainActor static func main() async throws {
        let args = CommandLine.arguments
        guard args.count >= 3 else { throw Issue("usage: SpeechCheck <video> <outdir>") }
        let video = URL(fileURLWithPath: args[1])
        let outDir = URL(fileURLWithPath: args[2], isDirectory: true)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.finishLaunching()

        let engine = SpeechEngine()
        let env = ProcessInfo.processInfo.environment
        let translate = env["SPEECH_TRANSLATE"] != "0"
        engine.config.model = env["SPEECH_MODEL"] ?? "openai_whisper-small_216MB"
        engine.config.language = env["SPEECH_LANG"] ?? "auto"
        engine.config.translate = translate
        engine.config.target = env["SPEECH_TARGET"] ?? "zh"
        engine.config.llmBaseURL = env["LLM_BASE_URL"] ?? "http://127.0.0.1:18500/v1"
        engine.config.llmAPIKey = env["LLM_API_KEY"] ?? ""
        engine.config.llmModel = env["LLM_MODEL"] ?? "qwen4-35b-a3b-ud-q4_k_xl"
        engine.config.llmFast = env["LLM_FAST"] != "0"
        engine.config.modelEndpoint = env["SPEECH_ENDPOINT"] ?? "https://hf-mirror.com"
        engine.config.systemPrompt = env["SPEECH_SYSTEM_PROMPT"] ?? ""

        if env["LLM_TEST"] == "1" {
            await engine.testConnection()
            print("LLM connection:", engine.connectionText)
            guard engine.connectionText.hasPrefix("连接成功") else { throw Issue("LLM connection test failed") }
        }

        let e = Editor()
        e.loadMovie(video)
        for _ in 0..<150 {
            if !e.loading && e.movie != nil { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard e.movie != nil else { throw Issue("video load failed: " + e.message) }
        for _ in 0..<60 {
            if e.frames.count == 16 { break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        print("Video duration:", e.duration, "thumbnails:", e.frames.count)
        if env["SPEECH_EXPECT_FRAMES"] == "1", e.frames.count == 0 { throw Issue("no timeline thumbnails") }

        let t0 = Date()
        await engine.run(editor: e)
        print(String(format: "Elapsed: %.1fs", Date().timeIntervalSince(t0)))
        print("Summary:", engine.resultSummary)
        print("Bundled model used:", engine.usingBundledModel)
        if env["SPEECH_EXPECT_BUNDLED"] == "1", !engine.usingBundledModel {
            throw Issue("expected bundled model to be used")
        }
        print("Error:", engine.errorText.isEmpty ? "(none)" : engine.errorText)
        print("Cues:", e.rows.count)
        for c in e.rows.prefix(8) {
            print(String(format: "%.2f --> %.2f", c.start, c.end), "|", c.text, "|", c.sub)
        }
        guard engine.errorText.isEmpty else { throw Issue("speech run reported error: " + engine.errorText) }
        guard e.rows.count >= 2 else { throw Issue("too few cues") }
        if translate {
            guard e.rows.contains(where: { $0.text.range(of: "\\p{Han}", options: .regularExpression) != nil }) else {
                throw Issue("no translated Chinese text found")
            }
        }
        if env["SPEECH_RENDER_MP4"] == "1" {
            let out = outDir.appendingPathComponent("render-check.mp4")
            try? FileManager.default.removeItem(at: out)
            try renderVideo(e.movie!, out, encode(e.rows, format: "ass", style: e.style, aspect: e.ratio))
            guard FileManager.default.fileExists(atPath: out.path) else { throw Issue("render failed") }
            let sz = (try? FileManager.default.attributesOfItem(atPath: out.path)[.size] as? NSNumber)?.intValue ?? 0
            print("Rendered MP4 from", e.movie!.lastPathComponent, "size", sz)
        }
        let srt = encode(e.rows, format: "srt", style: e.style, aspect: e.ratio)
        try srt.write(to: outDir.appendingPathComponent("speech-check.srt"), atomically: true, encoding: .utf8)
        if let parsed = parseSubs(srt) {
            guard parsed.count == e.rows.count else { throw Issue("SRT roundtrip mismatch") }
        } else {
            throw Issue("SRT roundtrip failed")
        }
        print("SpeechCheck OK")
    }
}
