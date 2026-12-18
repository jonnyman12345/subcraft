import SwiftUI
import AppKit

struct SpeechSheet: View {
    @ObservedObject var e: Editor
    @ObservedObject var engine: SpeechEngine
    @Environment(\.dismiss) private var close

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "waveform.badge.mic").font(.system(size: 22)).foregroundStyle(Color.blueInk)
                VStack(alignment: .leading, spacing: 2) {
                    Text("语音识别与翻译").font(.title3.bold())
                    Text("WhisperKit 在本机识别 · 翻译调用你设置的大模型接口").font(.caption).foregroundStyle(Color.dim)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("识别语言")
                    Spacer()
                    Picker("", selection: $engine.config.language) {
                        ForEach(SpeechEngine.languages) { l in Text(l.title).tag(l.id) }
                    }.labelsHidden().frame(width: 170)
                }
                HStack {
                    Text("识别模型")
                    Spacer()
                    Picker("", selection: $engine.config.model) {
                        ForEach(SpeechEngine.models) { m in Text(m.title).tag(m.id) }
                    }.labelsHidden().frame(width: 170)
                }
                if let m = SpeechEngine.models.first(where: { $0.id == engine.config.model }) {
                    Text(SpeechEngine.bundledModelURL(for: m.id) != nil ? "已内置在本应用中 · 无需下载，可离线使用" : m.detail + " · 首次使用会下载到本机，之后离线可用").font(.caption).foregroundStyle(Color.dim)
                }
                Toggle("识别后翻译", isOn: $engine.config.translate)
                if engine.config.translate {
                    HStack {
                        Text("翻译为")
                        Spacer()
                        Picker("", selection: $engine.config.target) {
                            Text("简体中文").tag("zh")
                            Text("English").tag("en")
                        }.labelsHidden().frame(width: 170)
                    }
                }
            }.toggleStyle(.switch).controlSize(.small)

            Divider()

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("大模型接口").font(.subheadline.bold())
                    Spacer()
                    Text("OpenAI 兼容 /chat/completions").font(.caption).foregroundStyle(Color.dim)
                }
                TextField("接口地址，例如 https://api.deepseek.com/v1", text: $engine.config.llmBaseURL)
                SecureField("API Key（本地服务可留空）", text: $engine.config.llmAPIKey)
                TextField("模型名称，例如 deepseek-chat", text: $engine.config.llmModel)
                VStack(alignment: .leading, spacing: 4) {
                    Text("系统提示词（可选）").font(.caption).foregroundStyle(Color.dim)
                    TextField("留空使用默认字幕翻译提示词；可写风格、术语或语气要求…", text: $engine.config.systemPrompt, axis: .vertical).lineLimit(2...4)
                }
                HStack(spacing: 10) {
                    Toggle("快速模式（发送 reasoning_effort=none）", isOn: $engine.config.llmFast)
                    Spacer()
                    Button(engine.testing ? "测试中…" : "测试连接") {
                        Task { await engine.testConnection() }
                    }.disabled(engine.testing || engine.running)
                }
                if !engine.connectionText.isEmpty {
                    Text(engine.connectionText).font(.caption).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
                }
                Text("支持任意 OpenAI 兼容接口（DeepSeek、OpenAI、本地 Strata 等）。若接口不认快速模式参数，请把它关掉。").font(.caption).foregroundStyle(Color.dim).fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            if engine.running {
                VStack(alignment: .leading, spacing: 7) {
                    if let p = engine.progress {
                        ProgressView(value: p)
                    } else {
                        ProgressView().controlSize(.small)
                    }
                    Text(engine.phase).font(.caption).foregroundStyle(Color.dim)
                }
            }
            if !engine.resultSummary.isEmpty {
                Label(engine.resultSummary, systemImage: "checkmark.circle.fill").foregroundStyle(Color(rgb: "7ED9A0")).font(.subheadline)
            }
            if !engine.errorText.isEmpty {
                Text(engine.errorText).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 10) {
                Text("识别结果会替换当前字幕，可撤销").font(.caption).foregroundStyle(Color.dim)
                Spacer()
                Button("关闭") { close() }.keyboardShortcut(.cancelAction).disabled(engine.running)
                Button(engine.running ? "识别中…" : "开始识别") { start() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(engine.running || e.movie == nil || e.loading || e.busy)
            }
        }
        .padding(22)
        .frame(width: 540)
        .background(Color.surface)
        .preferredColorScheme(.dark)
        .textFieldStyle(.roundedBorder)
    }

    private func start() {
        if !e.rows.isEmpty {
            let box = NSAlert()
            box.messageText = "替换当前字幕？"
            box.informativeText = "识别结果将替换现有的 \(e.rows.count) 条字幕（可用撤销恢复）。"
            box.addButton(withTitle: "取消")
            box.addButton(withTitle: "替换并开始")
            guard box.runModal() == NSApplication.ModalResponse.alertSecondButtonReturn else { return }
        }
        engine.start(editor: e)
    }
}
