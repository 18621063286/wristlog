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
                InkFace(date: context.date, recording: controller.isRecording, elapsed: controller.elapsedText)
            case .duration:
                DayFace(date: context.date, recording: controller.isRecording, elapsed: controller.elapsedText)
            case .clock:
                PlainFace(date: context.date, recording: controller.isRecording, elapsed: controller.elapsedText)
            }
        }
    }
}

private struct PlainFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        VStack(spacing: 6) {
            Text(Self.time.string(from: date))
                .font(.system(size: 42, weight: .medium, design: .rounded))
                .monospacedDigit()
            Text(Self.day.string(from: date))
                .font(.caption)
                .foregroundStyle(.secondary)
            FaceWhisper(recording: recording, elapsed: elapsed)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private static let time: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let day: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEEE"
        return formatter
    }()
}

private struct DayFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        let calendar = Calendar.current
        let hour = calendar.component(.hour, from: date)
        let minute = calendar.component(.minute, from: date)
        let progress = (Double(hour) * 60 + Double(minute)) / (24 * 60)

        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 6)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Color.white.opacity(0.85), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 2) {
                Text(PlainFaceTime.string(from: date))
                    .font(.system(size: 28, weight: .medium, design: .rounded))
                    .monospacedDigit()
                Text(PlainFaceDay.string(from: date))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                FaceWhisper(recording: recording, elapsed: elapsed)
            }
        }
        .padding(18)
    }
}

private struct InkFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        let second = Calendar.current.component(.second, from: date)
        VStack(spacing: 8) {
            Text(PlainFaceTime.string(from: date))
                .font(.system(size: 36, weight: .medium, design: .rounded))
                .monospacedDigit()
            InkStroke(progress: Double(second) / 60)
                .frame(height: 24)
                .padding(.horizontal, 18)
            Text(PlainFaceDay.string(from: date))
                .font(.caption2)
                .foregroundStyle(.secondary)
            FaceWhisper(recording: recording, elapsed: elapsed)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct FaceWhisper: View {
    let recording: Bool
    let elapsed: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(recording ? Color.white.opacity(0.9) : Color.clear)
                .overlay {
                    Circle().stroke(Color.white.opacity(recording ? 0.9 : 0.35), lineWidth: 1)
                }
                .frame(width: 6, height: 6)
            if recording {
                Text(FaceElapsed.compact(elapsed))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel(recording ? "进行中 \(FaceElapsed.compact(elapsed))" : "未开始")
    }
}

private enum FaceElapsed {
    static func compact(_ elapsed: String) -> String {
        let parts = elapsed.split(separator: ":").compactMap { Int($0) }
        guard parts.count == 3 else { return elapsed }
        if parts[0] > 0 {
            return String(format: "%d:%02d", parts[0], parts[1])
        }
        return String(format: "%d:%02d", parts[1], parts[2])
    }
}

private struct InkStroke: View {
    let progress: Double

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let stroke = Path { path in
                path.move(to: CGPoint(x: 0, y: proxy.size.height * 0.62))
                path.addCurve(
                    to: CGPoint(x: width, y: proxy.size.height * 0.38),
                    control1: CGPoint(x: width * 0.28, y: proxy.size.height * 0.08),
                    control2: CGPoint(x: width * 0.72, y: proxy.size.height * 0.92)
                )
            }
            stroke
                .stroke(Color.white.opacity(0.18), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            stroke
                .trim(from: 0, to: max(0.04, progress))
                .stroke(Color.white.opacity(0.92), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
        }
    }
}

private enum PlainFaceTime {
    static func string(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }
}

private enum PlainFaceDay {
    static func string(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 EEE"
        return formatter.string(from: date)
    }
}
