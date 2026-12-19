import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

struct PhoneRootView: View {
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
                ForEach(store.days, id: \.self) { day in
                    NavigationLink(day) {
                        DayDetailView(dayKey: day)
                    }
                }
            }
            .navigationTitle("腕记")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("导入音频") { importing = true }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink("设置") { SettingsView() }
                }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
                if case .success(let url) = result {
                    store.importAudio(from: url)
                }
            }
            .task {
                await store.processPending()
            }
            .refreshable {
                await store.processPending()
            }
        }
    }
}

struct DayDetailView: View {
    @EnvironmentObject private var store: PhoneStore
    let dayKey: String

    var body: some View {
        List {
            if let recap = store.recap(for: dayKey) {
                Section("当日回顾") {
                    Text(recap.text)
                }
            }
            ForEach(store.hours(on: dayKey), id: \.self) { key in
                NavigationLink {
                    HourDetailView(hourKey: key)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(String(format: "%02d:00", key.hour))
                            .font(.headline)
                        Text(store.transcript(for: key).isEmpty ? "尚未转写" : store.transcript(for: key))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
        }
        .navigationTitle(dayKey)
    }
}

struct HourDetailView: View {
    @EnvironmentObject private var store: PhoneStore
    let hourKey: HourKey
    @State private var player: AVAudioPlayer?
    @State private var playError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Button(player?.isPlaying == true ? "暂停" : "回听这一小时") {
                    Task { await togglePlayback() }
                }
                if let playError {
                    Text(playError).foregroundStyle(.red)
                }
                if !store.marks(in: hourKey).isEmpty {
                    Text("标记")
                        .font(.headline)
                    ForEach(store.marks(in: hourKey)) { mark in
                        Text(mark.createdAt.formatted(date: .omitted, time: .standard))
                    }
                }
                Text("转写")
                    .font(.headline)
                Text(store.transcript(for: hourKey).isEmpty ? "还没有文字。" : store.transcript(for: hourKey))
                Text("总结")
                    .font(.headline)
                Text(store.summary(for: hourKey)?.text ?? "这一小时结束后，如果已填写 API Key，会自动生成总结。")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .navigationTitle(String(format: "%02d:00", hourKey.hour))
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

struct SettingsView: View {
    @EnvironmentObject private var store: PhoneStore

    var body: some View {
        Form {
            Section("本地转写") {
                LabeledContent("语言") {
                    TextField("zh-CN", text: $store.localeIdentifier)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                Text("默认用 Apple 的本地语音模型。首次使用可能需要下载语言模型。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("云端总结") {
                LabeledContent("API 地址") {
                    TextField("https://api.openai.com/v1", text: $store.baseURL)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                LabeledContent("模型名") {
                    TextField("gpt-4.1-mini", text: $store.model)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                SecureField("API Key", text: $store.apiKey)
                Text("总结只发送文字，不发送原音。Key 存在这台 iPhone 的钥匙串里。")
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
