import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var controller: WatchController

    var body: some View {
        TabView {
            RecordingPage()
            SyncPage()
            FacePage()
        }
        .tabViewStyle(.verticalPage)
    }
}

private struct RecordingPage: View {
    @EnvironmentObject private var controller: WatchController

    var body: some View {
        VStack(spacing: 8) {
            Text(controller.isRecording ? "正在录音" : "腕记")
                .font(.headline)
            Text(controller.elapsedText)
                .font(.system(.title2, design: .monospaced))
            Text(controller.statusText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Text(controller.isRecording ? "轻点标记 · 长按结束" : "轻点开始")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .gesture(
            LongPressGesture(minimumDuration: 1).onEnded { _ in
                if controller.isRecording {
                    controller.stop()
                }
            }
        )
        .simultaneousGesture(
            TapGesture().onEnded {
                if controller.isRecording {
                    controller.addMark()
                } else {
                    Task { await controller.start() }
                }
            }
        )
        .padding(.horizontal, 6)
    }
}

private struct SyncPage: View {
    @EnvironmentObject private var controller: WatchController

    var body: some View {
        VStack(spacing: 8) {
            Text("同步")
                .font(.headline)
            Text(controller.todayText)
                .font(.caption)
            Text(controller.pendingText)
                .font(.caption)
                .foregroundStyle(.secondary)
            Button("立即同步") {
                controller.syncNow()
            }
            Text(controller.versionText)
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 6)
    }
}

private struct FacePage: View {
    @EnvironmentObject private var controller: WatchController

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(spacing: 8) {
                Text(context.date.formatted(date: .omitted, time: .shortened))
                    .font(.system(size: 34, weight: .medium, design: .rounded))
                Text(controller.isRecording ? "录音中 \(controller.elapsedText)" : "未在录音")
                    .font(.caption2)
                    .foregroundStyle(controller.isRecording ? .red : .secondary)
            }
        }
    }
}
