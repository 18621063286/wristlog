import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct PhoneRootView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        TodayView()
            .task { await store.processPending() }
    }
}

struct TodayView: View {
    @EnvironmentObject private var store: PhoneStore
    @State private var importing = false
    @State private var showChat = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text(Date().formatted(.dateTime.month().day().weekday(.wide)))
                        .font(.largeTitle.bold())
                    Text(store.todayRecordedText)
                        .foregroundStyle(.secondary)
                    Text(store.processingText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if store.followWatchFace {
                        FacePreview(style: store.watchFace, recordedText: store.todayRecordedText)
                    }
                    Text("今天的足迹")
                        .font(.headline)
                    if store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("今天的足迹还没整理完")
                                .font(.headline)
                            Text("原因：配置文本模型 Key 后即可整理。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Button("配置文本模型") { showSettings = true }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
                    } else if let recap = store.recap(for: store.todayKey) {
                        Text(recap.text)
                    } else {
                        Text("开始录音，记录今天值得留住的时刻。")
                            .foregroundStyle(.secondary)
                    }
                    Text(store.statusText)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
            }
            .navigationTitle("腕记")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        SearchView()
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        NavigationLink("录音列表") { DaysView() }
                        Button("设置") { showSettings = true }
                        NavigationLink("反馈") { FeedbackView() }
                        Button("导入音频") { importing = true }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 12) {
                    Button {
                        store.requestWatchStart()
                    } label: {
                        Label("开始录音", systemImage: "mic.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        showChat = true
                    } label: {
                        Label("记忆对话", systemImage: "bubble.left")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .padding()
                .background(.bar)
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
                if case .success(let url) = result {
                    store.importAudio(from: url)
                }
            }
            .sheet(isPresented: $showChat) { ChatView() }
            .sheet(isPresented: $showSettings) { SettingsView() }
            .refreshable { await store.processPending() }
        }
    }
}

struct FacePreview: View {
    let style: WatchFaceStyle
    let recordedText: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(style.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(Date().formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            Spacer()
            Text(previewHint)
                .font(.caption)
                .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.48))
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 18))
        .accessibilityHint(recordedText)
    }

    private var previewHint: String {
        switch style {
        case .clock: return "大数字"
        case .duration: return "模块"
        case .wave: return "指针"
        }
    }
}

struct FeedbackView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        Form {
            TextField("想记下的问题或建议", text: $store.feedbackDraft, axis: .vertical)
            Text("反馈只留在这台手机，不会自动发出。")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .navigationTitle("反馈")
    }
}

struct DaysView: View {
    @EnvironmentObject private var store: PhoneStore
    @State private var importing = false

    var body: some View {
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
        .navigationTitle("录音列表")
        .refreshable { await store.processPending() }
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
                    VStack(alignment: .leading, spacing: 4) {
                        if !piece.speakerName.isEmpty {
                            Text(piece.speakerName)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Text(piece.text.isEmpty ? "（安静或空白）" : piece.text)
                    }
                    .contextMenu {
                        Button("编辑") {
                            editing = piece
                            draft = piece.text
                        }
                        Button("标为我") {
                            store.updateSpeaker(sessionID: piece.sessionID, index: piece.index, name: "我")
                        }
                        Button("清除说话人") {
                            store.updateSpeaker(sessionID: piece.sessionID, index: piece.index, name: "")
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
                Section("手表与上下文") {
                    NavigationLink("手表设置") { WatchSettingsView() }
                    NavigationLink("位置与日历") { PlaceCalendarSettingsView() }
                    NavigationLink("声纹识别") { VoiceSettingsView() }
                }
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

struct WatchSettingsView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        Form {
            Section("连接与传输") {
                LabeledContent("Apple Watch", value: store.watchStatusText)
                if !store.watchReachable {
                    Text("请在手表上打开腕记")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Button("刷新连接状态") { store.refreshWatchState() }
                NavigationLink("传输列表") { TransferListView() }
            }
            Section("手表外观") {
                Picker("选择表盘", selection: Binding(
                    get: { store.watchFace },
                    set: { store.watchFace = $0; store.saveSettings() }
                )) {
                    ForEach(WatchFaceStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                }
                Toggle("手机首页跟随表盘", isOn: $store.followWatchFace)
            }
            Section("手表录音设置") {
                Picker("同步完成后清理手表录音", selection: $store.cleanupHours) {
                    Text("立即").tag(0)
                    Text("1 小时").tag(1)
                    Text("24 小时").tag(24)
                }
                Toggle("充电时停止录音", isOn: $store.stopWhenCharging)
                Toggle("录完立即传输", isOn: $store.transferImmediately)
                Text("可先在 iPhone 修改，手表连上后会自动同步。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Button("保存并同步到手表") { store.saveSettings() }
        }
        .navigationTitle("手表设置")
        .onAppear { store.refreshWatchState() }
    }
}

struct TransferListView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        List(store.transferRows) { row in
            VStack(alignment: .leading, spacing: 4) {
                Text(row.startedAt.formatted(date: .abbreviated, time: .shortened))
                Text("手表 \(row.watchSeconds) 秒 · 手机 \(row.phoneSeconds) 秒")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if row.missingCount > 0 {
                    Text("还缺 \(row.missingCount) 段")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                }
                Button("重试这条录音") {
                    store.retryTransfer(sessionID: row.sessionID)
                }
            }
        }
        .navigationTitle("传输列表")
    }
}

struct PlaceCalendarSettingsView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        Form {
            Section {
                Text("日程来自 Apple。位置仅在使用时获取。经你授权后，仅在明确询问时向当前模型发送必要摘要，不会加入每日回顾。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Toggle("位置", isOn: Binding(
                    get: { store.locationEnabled },
                    set: { enabled in
                        if enabled { store.enableLocation() } else { store.locationEnabled = false; store.saveSettings() }
                    }
                ))
                Toggle("日历", isOn: Binding(
                    get: { store.calendarEnabled },
                    set: { enabled in
                        if enabled {
                            Task { await store.enableCalendar() }
                        } else {
                            store.calendarEnabled = false
                            store.saveSettings()
                        }
                    }
                ))
            }
            Section("对话时使用") {
                Toggle("明确询问时使用个人摘要", isOn: $store.usePlaceWhenAsked)
                Toggle("明确询问时使用日程摘要", isOn: $store.useCalendarWhenAsked)
                Text("当前模型服务商：\(store.provider.title)。切换服务商后需要重新确认。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("本机查看") {
                NavigationLink("查看当前摘要") {
                    ScrollView {
                        Text(store.currentContextSummary())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding()
                    }
                    .navigationTitle("当前摘要")
                }
            }
            Button("保存") { store.saveSettings() }
        }
        .navigationTitle("位置与日历")
    }
}

struct VoiceSettingsView: View {
    @EnvironmentObject private var store: PhoneStore
    @State private var otherName = ""

    var body: some View {
        Form {
            Section("我的声音") {
                Button("录制我的声音") {
                    Task { await store.enrollVoice(name: "我", isSelf: true) }
                }
            }
            Section("其他人") {
                TextField("名字", text: $otherName)
                Button("添加其他人的声音") {
                    let name = otherName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !name.isEmpty else { return }
                    Task { await store.enrollVoice(name: name, isSelf: false) }
                }
                ForEach(store.archive.voiceProfiles.filter { !$0.isSelf }) { profile in
                    Text(profile.name)
                }
            }
            Section {
                Toggle("录音结束后识别说话人", isOn: $store.identifySpeakers)
                Text("声纹样本保存在本机。手动修改的说话人姓名会随导出文字保存。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Stepper(value: $store.voiceThreshold, in: 0.2...0.9, step: 0.05) {
                    Text(String(format: "声纹匹配阈值 %.2f", store.voiceThreshold))
                }
                Text("阈值越低越容易匹配，也更容易误认。调整后可在录音详情再次识别说话人。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("模型许可") {
                NavigationLink("本机声纹算法说明") {
                    ScrollView {
                        Text("腕记在本机把录音切成若干频段能量，再和已保存的声音样本比较相似度。样本不上传。这不是第三方声纹模型，也不做重叠人声分离。识别结果可能出错，请以原音为准。")
                            .padding()
                    }
                    .navigationTitle("算法说明")
                }
            }
            Button("保存") { store.saveSettings() }
        }
        .navigationTitle("声纹识别")
    }
}
