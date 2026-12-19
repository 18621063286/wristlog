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
        FaceCanvas(imageName: "face-plain") {
            VStack(spacing: 4) {
                Text(PlainFaceTime.string(from: date))
                    .font(.system(size: 40, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.96, green: 0.93, blue: 0.86))
                Text(PlainFaceDay.string(from: date))
                    .font(.caption2)
                    .foregroundStyle(Color(red: 0.78, green: 0.70, blue: 0.55))
                FaceWhisper(recording: recording, elapsed: elapsed)
            }
        }
    }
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

        FaceCanvas(imageName: "face-day") {
            ZStack {
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color(red: 0.86, green: 0.74, blue: 0.48), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(16)
                VStack(spacing: 3) {
                    Text(PlainFaceTime.string(from: date))
                        .font(.system(size: 30, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(red: 0.96, green: 0.93, blue: 0.86))
                    Text(PlainFaceDay.string(from: date))
                        .font(.system(size: 11))
                        .foregroundStyle(Color(red: 0.78, green: 0.70, blue: 0.55))
                    FaceWhisper(recording: recording, elapsed: elapsed)
                }
            }
        }
    }
}

private struct InkFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        FaceCanvas(imageName: "face-ink") {
            VStack(spacing: 4) {
                Text(PlainFaceTime.string(from: date))
                    .font(.system(size: 36, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.97, green: 0.94, blue: 0.88))
                Text(PlainFaceDay.string(from: date))
                    .font(.caption2)
                    .foregroundStyle(Color(red: 0.82, green: 0.76, blue: 0.64))
                FaceWhisper(recording: recording, elapsed: elapsed)
                Spacer(minLength: 36)
            }
            .padding(.top, 28)
        }
    }
}

private struct FaceCanvas<Content: View>: View {
    let imageName: String
    @ViewBuilder var content: Content

    var body: some View {
        ZStack {
            FaceArt.image(imageName)
                .resizable()
                .scaledToFill()
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .clipped()
    }
}

private struct FaceWhisper: View {
    let recording: Bool
    let elapsed: String

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(recording ? Color(red: 0.90, green: 0.78, blue: 0.52) : Color.clear)
                .overlay {
                    Circle().stroke(Color(red: 0.90, green: 0.78, blue: 0.52).opacity(recording ? 0.95 : 0.45), lineWidth: 1)
                }
                .frame(width: 6, height: 6)
            if recording {
                Text(FaceElapsed.compact(elapsed))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(red: 0.86, green: 0.78, blue: 0.62))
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
