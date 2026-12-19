import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct PhoneRootView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        TabView {
            DaysView()
                .tabItem { Label("日子", systemImage: "calendar") }
            SearchView()
                .tabItem { Label("搜索", systemImage: "magnifyingglass") }
            ChatView()
                .tabItem { Label("对话", systemImage: "bubble.left.and.bubble.right") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape") }
        }
        .task { await store.processPending() }
    }
}

struct DaysView: View {
    @EnvironmentObject private var store: PhoneStore
    @State private var importing = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text(store.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if store.days.isEmpty {
                    Text("还没有录音。在 Apple Watch 上打开腕记，轻点开始。")
                        .foregroundStyle(.secondary)
                }
                ForEach(store.days, id: \.self) { day in
                    NavigationLink {
                        DayDetailView(dayKey: day)
                    } label: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(day).font(.headline)
                            HourBars(scores: store.hourScores(on: day))
                            if let recap = store.recap(for: day) {
                                Text(recap.text)
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("日子")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("导入音频") { importing = true }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
                if case .success(let url) = result {
                    store.importAudio(from: url)
                }
            }
            .refreshable { await store.processPending() }
        }
    }
}

struct HourBars: View {
    let scores: [Int]

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<24, id: \.self) { hour in
                let score = scores.indices.contains(hour) ? scores[hour] : 0
                RoundedRectangle(cornerRadius: 1)
                    .fill(score == 0 ? Color.secondary.opacity(0.15) : Color.accentColor.opacity(0.35 + Double(score) / 160))
                    .frame(height: max(4, CGFloat(score) * 0.28))
            }
        }
        .frame(height: 28, alignment: .bottom)
        .accessibilityLabel("24 小时内容密度")
    }
}

struct DayDetailView: View {
    @EnvironmentObject private var store: PhoneStore
    let dayKey: String
    @State private var showExport = false

    var body: some View {
        List {
            if let recap = store.recap(for: dayKey) {
                Section("当日回顾") {
                    Text(recap.text)
                }
            } else {
                Section {
                    Button("生成当日回顾") {
                        Task { await store.nudgeRecap(dayKey: dayKey) }
                    }
                }
            }
            let highlights = store.highlights(on: dayKey)
            if !highlights.isEmpty {
                Section("高光") {
                    ForEach(highlights) { item in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.timeLabel).font(.caption).foregroundStyle(.secondary)
                            if !item.quote.isEmpty { Text("“\(item.quote)”") }
                            Text(item.note).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("小时") {
                ForEach(store.hours(on: dayKey), id: \.self) { key in
                    NavigationLink {
                        HourDetailView(hourKey: key)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "%02d:00", key.hour)).font(.headline)
                            Text(store.hourPreview(for: key))
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    }
                    .swipeActions {
                        Button("删除", role: .destructive) {
                            store.deleteHour(key)
                        }
                    }
                }
            }
        }
        .navigationTitle(dayKey)
        .toolbar {
            Button("导出") {
                showExport = true
            }
        }
        .sheet(isPresented: $showExport) {
            let markdown = store.exportMarkdown(dayKey: dayKey)
            NavigationStack {
                ScrollView {
                    Text(markdown.isEmpty ? "这一天还没有可导出的内容。" : markdown)
                        .foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .textSelection(.enabled)
                }
                .navigationTitle("Markdown")
                .toolbar {
                    ShareLink(item: markdown)
                }
            }
        }
    }
}

struct HourDetailView: View {
    @EnvironmentObject private var store: PhoneStore
    let hourKey: HourKey
    @State private var player: AVAudioPlayer?
    @State private var playError: String?
    @State private var editing: TranscriptSegment?
    @State private var draft = ""

    var body: some View {
        List {
            Section {
                Button(player?.isPlaying == true ? "暂停" : "回听这一小时") {
                    Task { await togglePlayback() }
                }
                if let playError {
                    Text(playError).foregroundStyle(.red)
                }
            }
            if !store.marks(in: hourKey).isEmpty {
                Section("标记") {
                    ForEach(store.marks(in: hourKey)) { mark in
                        Text(mark.createdAt.formatted(date: .omitted, time: .standard))
                    }
                }
            }
            Section("转写") {
                let pieces = store.transcriptPieces(for: hourKey)
                if pieces.isEmpty {
                    Text("还没有文字。")
                }
                ForEach(pieces) { piece in
                    Text(piece.text.isEmpty ? "（安静或空白）" : piece.text)
                        .contextMenu {
                            Button("编辑") {
                                editing = piece
                                draft = piece.text
                            }
                        }
                }
            }
            Section("总结") {
                Text(store.summary(for: hourKey)?.text ?? "这一小时结束后，如果已填写 API Key，会自动生成总结。")
                Button("重新生成这一小时") {
                    Task { await store.regenerateHour(hourKey) }
                }
            }
        }
        .navigationTitle(String(format: "%02d:00", hourKey.hour))
        .sheet(item: $editing) { piece in
            NavigationStack {
                TextEditor(text: $draft)
                    .padding()
                    .navigationTitle("修改转写")
                    .toolbar {
                        Button("保存") {
                            store.updateTranscript(sessionID: piece.sessionID, index: piece.index, text: draft)
                            editing = nil
                        }
                    }
            }
        }
    }

    private func togglePlayback() async {
        if let player, player.isPlaying {
            player.pause()
            return
        }
        do {
            let url = try await store.assembledHourAudio(for: hourKey)
            player = try AVAudioPlayer(contentsOf: url)
            player?.play()
            playError = nil
        } catch {
            playError = error.localizedDescription
        }
    }
}

struct SearchView: View {
    @EnvironmentObject private var store: PhoneStore
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(store.search(query)) { hit in
                VStack(alignment: .leading, spacing: 4) {
                    Text(hit.title).font(.headline)
                    Text(hit.snippet).font(.footnote).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            .navigationTitle("搜索")
            .searchable(text: $query, prompt: "搜原话、总结或回顾")
        }
    }
}

struct ChatView: View {
    @EnvironmentObject private var store: PhoneStore
    @State private var question = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                TextField("问今天或这几天的记录", text: $question, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                Button("提问") {
                    Task { await store.ask(question) }
                }
                .disabled(question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                ScrollView {
                    Text(store.chatAnswer.isEmpty ? "回答会引用已有转写。没有配置 API Key 时无法提问。" : store.chatAnswer)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Spacer()
            }
            .padding()
            .navigationTitle("对话")
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        NavigationStack {
            Form {
                Section("本地转写") {
                    Toggle("自动转写", isOn: $store.autoTranscribe)
                    LabeledContent("语言") {
                        TextField("zh-CN", text: $store.localeIdentifier)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    Text("默认用 Apple 的本地语音模型。安静片段不转写，但时间轴会保留。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("云端总结") {
                    Picker("服务商", selection: Binding(
                        get: { store.provider },
                        set: { store.provider = $0 }
                    )) {
                        ForEach(AIProvider.allCases) { provider in
                            Text(provider.title).tag(provider)
                        }
                    }
                    LabeledContent("API 地址") {
                        TextField("https://api.deepseek.com/v1", text: $store.baseURL)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    LabeledContent("模型名") {
                        TextField("deepseek-chat", text: $store.model)
                            .multilineTextAlignment(.trailing)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    SecureField("API Key", text: $store.apiKey)
                    Toggle("自动高光和小时总结", isOn: $store.autoSummaries)
                    Toggle("自动当日回顾", isOn: $store.autoReflection)
                    TextField("当日回顾提示词，可留空", text: $store.reflectionPrompt, axis: .vertical)
                    Text("总结只发送文字，不发送原音。Key 存在这台 iPhone 的钥匙串里。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("存档") {
                    Picker("保留原音", selection: $store.retentionDays) {
                        Text("7 天").tag(7)
                        Text("30 天").tag(30)
                        Text("一直保留").tag(0)
                    }
                    Text("只删除已经转写过的原音。文字会留下。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("保存") {
                    store.saveSettings()
                }
            }
            .navigationTitle("设置")
        }
    }
}
