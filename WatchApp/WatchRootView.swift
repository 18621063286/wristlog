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
            switch controller.watchFace {
            case .wave:
                WaveFace(date: context.date, recording: controller.isRecording, elapsed: controller.elapsedText)
            case .duration:
                DurationFace(recording: controller.isRecording, elapsed: controller.elapsedText)
            case .clock:
                ClockFace(date: context.date, recording: controller.isRecording)
            }
        }
    }
}

private struct WaveFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        VStack(spacing: 10) {
            Text(date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 28, weight: .medium, design: .rounded))
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<9, id: \.self) { index in
                    let height = recording ? CGFloat(8 + (index % 4) * 6) : 6
                    Capsule()
                        .fill(recording ? Color.red : Color.secondary)
                        .frame(width: 4, height: height)
                }
            }
            Text(recording ? elapsed : "未在录音")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

private struct DurationFace: View {
    let recording: Bool
    let elapsed: String

    var body: some View {
        VStack(spacing: 8) {
            Text(recording ? elapsed : "00:00:00")
                .font(.system(size: 28, weight: .semibold, design: .monospaced))
            Text(recording ? "录音时长" : "未在录音")
                .font(.caption2)
                .foregroundStyle(recording ? .red : .secondary)
        }
    }
}

private struct ClockFace: View {
    let date: Date
    let recording: Bool

    var body: some View {
        VStack(spacing: 8) {
            Text(date.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 34, weight: .medium, design: .rounded))
            Text(recording ? "录音中" : "未在录音")
                .font(.caption2)
                .foregroundStyle(recording ? .red : .secondary)
        }
    }
}
