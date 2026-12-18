import Foundation
import SwiftUI
import WhisperKit

struct SpeechConfig: Codable, Equatable {
    var model = "openai_whisper-large-v3-v20240930_turbo_632MB"
    var language = "auto"
    var translate = true
    var target = "zh"
    var llmBaseURL = ""
    var llmAPIKey = ""
    var llmModel = ""
    var llmFast = true
    var modelEndpoint = "https://hf-mirror.com"
    var systemPrompt = ""

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        model = try c.decodeIfPresent(String.self, forKey: .model) ?? "openai_whisper-large-v3-v20240930_turbo_632MB"
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "auto"
        translate = try c.decodeIfPresent(Bool.self, forKey: .translate) ?? true
        target = try c.decodeIfPresent(String.self, forKey: .target) ?? "zh"
        llmBaseURL = try c.decodeIfPresent(String.self, forKey: .llmBaseURL) ?? ""
        llmAPIKey = try c.decodeIfPresent(String.self, forKey: .llmAPIKey) ?? ""
        llmModel = try c.decodeIfPresent(String.self, forKey: .llmModel) ?? ""
        llmFast = try c.decodeIfPresent(Bool.self, forKey: .llmFast) ?? true
        modelEndpoint = try c.decodeIfPresent(String.self, forKey: .modelEndpoint) ?? "https://hf-mirror.com"
        systemPrompt = try c.decodeIfPresent(String.self, forKey: .systemPrompt) ?? ""
    }
}

struct SpeechModelChoice: Identifiable {
    let id: String
    let title: String
    let detail: String
}

struct SpeechLanguageChoice: Identifiable {
    let id: String
    let title: String
}

@MainActor final class SpeechEngine: ObservableObject {
    static let storeKey = "SubCraft.SpeechConfig"
    static let models: [SpeechModelChoice] = [
        .init(id: "openai_whisper-large-v3-v20240930_turbo_632MB", title: "Large-v3 Turbo", detail: "推荐 · 约 616 MB · 准确且快"),
        .init(id: "openai_whisper-small_216MB", title: "Small", detail: "轻量 · 约 207 MB · 速度快"),
        .init(id: "openai_whisper-base", title: "Base", detail: "极速 · 约 140 MB"),
        .init(id: "openai_whisper-large-v3-v20240930", title: "Large-v3", detail: "高精度 · 约 1.5 GB · 较慢")
    ]
    static let languages: [SpeechLanguageChoice] = [
        .init(id: "auto", title: "自动检测"),
        .init(id: "zh", title: "中文"),
        .init(id: "en", title: "English"),
        .init(id: "ja", title: "日本語"),
        .init(id: "ko", title: "한국어")
    ]

    @Published var config: SpeechConfig { didSet { save() } }
    @Published var running = false
    @Published var phase = ""
    @Published var progress: Double? = nil
    @Published var resultSummary = ""
    @Published var errorText = ""
    @Published var connectionText = ""
    @Published var testing = false
    @Published var usingBundledModel = false

    private var whisper: WhisperKit?

    init() {
        if let s = UserDefaults.standard.string(forKey: Self.storeKey),
           let data = s.data(using: .utf8),
           let c = try? JSONDecoder().decode(SpeechConfig.self, from: data) {
            self.config = c
        } else {
            self.config = SpeechConfig()
        }
    }

    func save() {
        if let data = try? JSONEncoder().encode(config), let s = String(data: data, encoding: .utf8) {
            UserDefaults.standard.set(s, forKey: Self.storeKey)
        }
    }

    static var modelBase: URL {
        let fm = FileManager.default
        let base = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("SubCraft/Models", isDirectory: true)
        try? fm.createDirectory(at: base, withIntermediateDirectories: true)
        return base
    }

    nonisolated static func bundledModelURL(for model: String, resourceURL: URL? = Bundle.main.resourceURL) -> URL? {
        guard let base = resourceURL?.appendingPathComponent("Models", isDirectory: true) else { return nil }
        let dir = base.appendingPathComponent(model, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir), isDir.boolValue else { return nil }
        return dir
    }

    nonisolated static func bundledTokenizerURL(resourceURL: URL? = Bundle.main.resourceURL) -> URL? {
        guard let base = resourceURL?.appendingPathComponent("Models/Tokenizer", isDirectory: true) else { return nil }
        let file = base.appendingPathComponent("tokenizer.json")
        return FileManager.default.fileExists(atPath: file.path) ? base : nil
    }

    // MARK: - Pipeline

    func start(editor: Editor) {
        guard !running else { return }
        Task { await self.run(editor: editor) }
    }

    func run(editor: Editor) async {
        guard !running, let movie = editor.movie else { return }
        running = true
        errorText = ""
        resultSummary = ""
        connectionText = ""
        phase = ""
        progress = nil
        defer { running = false }

        let cfg = config
        let duration = editor.duration
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("SubCraft-ASR-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }

            if cfg.translate {
                guard !cfg.llmBaseURL.trimmingCharacters(in: .whitespaces).isEmpty,
                      !cfg.llmModel.trimmingCharacters(in: .whitespaces).isEmpty else {
                    throw Issue("请先在「大模型接口」中填写接口地址和模型名称，或关闭“识别后翻译”。")
                }
            }

            phase = "提取音频…"
            let wav = dir.appendingPathComponent("audio.wav")
            try Self.extractAudio(from: movie, to: wav)
            try Task.checkCancellation()

            phase = "准备语音模型…"
            let bundledModel = Self.bundledModelURL(for: cfg.model)
            usingBundledModel = bundledModel != nil
            let folder: URL
            if let bundledModel {
                folder = bundledModel
                phase = "加载内置语音模型…"
            } else {
                folder = try await WhisperKit.download(
                    variant: cfg.model,
                    downloadBase: Self.modelBase,
                    endpoint: cfg.modelEndpoint
                ) { [weak self] p in
                    let f = p.fractionCompleted
                    Task { @MainActor [weak self] in
                        guard let self, self.running else { return }
                        self.progress = f
                        self.phase = "下载语音模型 \(Int(f * 100))%"
                    }
                }
            }
            try Task.checkCancellation()

            phase = "加载语音模型…"
            progress = nil
            let kit = try await WhisperKit(WhisperKitConfig(
                model: cfg.model,
                modelFolder: folder.path,
                tokenizerFolder: bundledModel != nil ? Self.bundledTokenizerURL() : nil,
                verbose: false,
                logLevel: .error,
                prewarm: false,
                load: true,
                download: false
            ))
            self.whisper = kit
            try Task.checkCancellation()

            phase = "本机识别中…"
            let results = try await kit.transcribe(
                audioPath: wav.path,
                decodeOptions: DecodingOptions(
                    task: .transcribe,
                    language: cfg.language == "auto" ? nil : cfg.language,
                    detectLanguage: cfg.language == "auto",
                    skipSpecialTokens: true
                )
            )
            guard let result = results.first else { throw Issue("没有识别到语音。") }
            var cues = Self.makeCues(from: result.segments, limit: duration)
            guard !cues.isEmpty else { throw Issue("没有识别到语音。请确认视频里有清晰的人声。") }

            var translated = 0
            var note = ""
            if cfg.translate {
                let targetName = cfg.target == "zh" ? "简体中文" : "English"
                let src = result.language.lowercased()
                let alreadyTarget = (src.hasPrefix("zh") && cfg.target == "zh") || (src.hasPrefix("en") && cfg.target == "en")
                if alreadyTarget {
                    note = "识别语言与翻译目标相同，已跳过翻译"
                } else {
                    do {
                        let texts = cues.map { $0.text }
                        let out = try await translateAll(texts, cfg: cfg, targetName: targetName)
                        for i in cues.indices {
                            cues[i] = Cue(cues[i].start, cues[i].end, out[i], cues[i].text)
                        }
                        translated = out.count
                    } catch {
                        note = "翻译失败：\(error.localizedDescription)（已保留识别结果）"
                    }
                }
            }

            editor.applySpeech(cues, summary: "已识别 \(cues.count) 条" + (translated > 0 ? " · 已翻译" : ""))
            resultSummary = "识别完成：\(cues.count) 条字幕" + (translated > 0 ? "，已翻译 \(translated) 条" : "")
            if !note.isEmpty { errorText = note }
            progress = nil
            phase = ""
        } catch {
            if Task.isCancelled {
                errorText = "已取消"
            } else {
                errorText = error.localizedDescription
            }
            phase = ""
            progress = nil
        }
    }

    // MARK: - Audio

    static func extractAudio(from video: URL, to wav: URL) throws {
        let fm = FileManager.default
        guard let ffmpeg = ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"].first(where: { fm.isExecutableFile(atPath: $0) }) else {
            throw Issue("本机未找到 FFmpeg，无法从视频提取音频。")
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: ffmpeg)
        p.arguments = ["-nostdin", "-v", "error", "-y", "-i", video.path, "-vn", "-ac", "1", "-ar", "16000", "-c:a", "pcm_s16le", wav.path]
        let err = Pipe()
        p.standardError = err
        try p.run()
        let data = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, fm.fileExists(atPath: wav.path) else {
            throw Issue("音频提取失败：" + String(decoding: data.prefix(300), as: UTF8.self))
        }
    }

    // MARK: - Cues

    nonisolated static func cleanText(_ raw: String) -> String {
        var s = raw.replacingOccurrences(of: "<\\|[^|]*\\|>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated static func makeCues(from segments: [TranscriptionSegment], limit: Double) -> [Cue] {
        var out: [Cue] = []
        for seg in segments {
            let text = cleanText(seg.text)
            guard !text.isEmpty else { continue }
            var a = Double(seg.start)
            var b = Double(seg.end)
            guard a.isFinite, b.isFinite, b > a else { continue }
            a = max(0, min(a, limit))
            b = max(a, min(b, limit))
            if let last = out.last, a < last.end {
                // 与上一条重叠：收紧上一条的结束时间，保持严格递增
                if b <= last.end { continue }
                a = last.end
            }
            guard b - a >= 0.04 else { continue }
            out.append(Cue(a, b, text))
        }
        return out
    }

    // MARK: - LLM interface

    func fetchModels() async throws -> [String] {
        let base = config.llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty, let url = URL(string: base + "/models") else { throw Issue("接口地址无效。") }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 30
        if !config.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            req.setValue("Bearer " + config.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "Authorization")
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw Issue("接口无响应。") }
        guard (200..<300).contains(http.statusCode) else {
            throw Issue("接口返回 \(http.statusCode)：\(String(decoding: data.prefix(200), as: UTF8.self))")
        }
        struct ModelList: Decodable { struct Item: Decodable { let id: String }; let data: [Item] }
        let list = try JSONDecoder().decode(ModelList.self, from: data)
        return list.data.map { $0.id }
    }

    func testConnection() async {
        testing = true
        connectionText = ""
        defer { testing = false }
        do {
            let ids = try await fetchModels()
            if let first = ids.first {
                connectionText = "连接成功，发现 \(ids.count) 个模型（如 \(first)）"
                if config.llmModel.trimmingCharacters(in: .whitespaces).isEmpty {
                    config.llmModel = first
                }
            } else {
                connectionText = "连接成功，但接口没有返回模型"
            }
        } catch {
            connectionText = "连接失败：\(error.localizedDescription)"
        }
    }

    private struct ChatResponse: Decodable {
        struct Choice: Decodable { struct Msg: Decodable { let content: String? }; let message: Msg }
        let choices: [Choice]
    }

    private func chat(system: String, user: String, cfg: SpeechConfig, fast: Bool) async throws -> String {
        let base = cfg.llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !base.isEmpty, let url = URL(string: base + "/chat/completions") else { throw Issue("接口地址无效。") }
        var body: [String: Any] = [
            "model": cfg.llmModel.trimmingCharacters(in: .whitespacesAndNewlines),
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "temperature": 0.2,
            "max_tokens": 4096,
            "stream": false
        ]
        if fast { body["reasoning_effort"] = "none" }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 240
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !cfg.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            req.setValue("Bearer " + cfg.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "Authorization")
        }
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw Issue("接口无响应。") }
        guard (200..<300).contains(http.statusCode) else {
            let msg = String(decoding: data.prefix(300), as: UTF8.self)
            throw Issue("接口返回 \(http.statusCode)：\(msg)")
        }
        let decoded = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = decoded.choices.first?.message.content, !content.isEmpty else {
            throw Issue("接口未返回文本。")
        }
        return content
    }

    private func translateAll(_ texts: [String], cfg: SpeechConfig, targetName: String) async throws -> [String] {
        let batchSize = 20
        var out: [String] = []
        var index = 0
        while index < texts.count {
            try Task.checkCancellation()
            let slice = Array(texts[index..<min(index + batchSize, texts.count)])
            phase = "翻译 \(index + 1)–\(index + slice.count) / \(texts.count)…"
            progress = Double(index) / Double(max(1, texts.count))
            let translated = try await translateBatch(slice, cfg: cfg, targetName: targetName)
            out.append(contentsOf: translated)
            index += slice.count
        }
        return out
    }

    private func translateBatch(_ texts: [String], cfg: SpeechConfig, targetName: String) async throws -> [String] {
        let custom = cfg.systemPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let base = "你是专业的影视字幕翻译。把用户提供的每条字幕翻译成\(targetName)，保持口语自然、简洁，人名地名保留，不要合并或拆分条目。"
        let rule = "只返回 JSON 字符串数组，长度必须与输入相同，不要任何解释或 Markdown。"
        let system = custom.isEmpty ? base + rule : "\(custom)\n\n请把用户提供的每条字幕翻译成\(targetName)。" + rule
        let userData = try JSONEncoder().encode(texts)
        let user = String(decoding: userData, as: UTF8.self)
        var lastError: Error = Issue("翻译失败。")
        for _ in 0..<2 {
            do {
                let content = try await chat(system: system, user: user, cfg: cfg, fast: cfg.llmFast)
                return try Self.parseStringArray(content, expected: texts.count)
            } catch {
                lastError = error
                if Task.isCancelled { throw CancellationError() }
            }
        }
        throw lastError
    }

    nonisolated static func parseStringArray(_ raw: String, expected: Int) throws -> [String] {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            if let nl = s.firstIndex(of: "\n") { s = String(s[s.index(after: nl)...]) }
            if s.hasSuffix("```") { s = String(s.dropLast(3)) }
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let a = s.firstIndex(of: "["), let b = s.lastIndex(of: "]"), a < b {
            let sub = String(s[a...b])
            if let data = sub.data(using: .utf8),
               let arr = try? JSONDecoder().decode([String].self, from: data),
               arr.count == expected {
                return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            }
        }
        // 兜底：按行解析（兼容 "1. xxx" 这类输出）
        let lines = s.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if lines.count == expected {
            return lines.map { line in
                var l = line
                if let r = l.range(of: "^\\s*\\d+[\\.、:：\\)]\\s*", options: .regularExpression) {
                    l.removeSubrange(r)
                }
                if l.hasPrefix("- ") { l.removeFirst(2) }
                return l.trimmingCharacters(in: CharacterSet(charactersIn: "\"“”"))
            }
        }
        throw Issue("翻译结果格式无法解析。")
    }
}
