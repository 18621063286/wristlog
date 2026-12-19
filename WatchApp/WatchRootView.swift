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
        let parts = FaceClock.parts(date)
        VStack(spacing: -6) {
            Text(parts.hour)
                .font(.system(size: 64, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.72, green: 0.86, blue: 0.42))
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(parts.minute)
                .font(.system(size: 64, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.48))
                .frame(maxWidth: .infinity, alignment: .trailing)
            HStack {
                Text(PlainFaceDay.short(from: date))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                Spacer()
                FaceWhisper(recording: recording, elapsed: elapsed)
            }
            .padding(.top, 8)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

private struct DayFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(PlainFaceDay.short(from: date))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.48))
                Spacer()
                Text(PlainFaceTime.string(from: date))
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.white)
            }
            .padding(.trailing, 10)
            VStack(alignment: .leading, spacing: 8) {
                Text(PlainFaceDay.string(from: date))
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white)
                FaceWhisper(recording: recording, elapsed: elapsed)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
        .padding(.top, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black)
    }
}

private struct InkFace: View {
    let date: Date
    let recording: Bool
    let elapsed: String

    var body: some View {
        VStack(spacing: 6) {
            Text(PlainFaceDay.short(from: date))
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.48))
            AnalogDial(date: date)
                .frame(width: 132, height: 132)
            FaceWhisper(recording: recording, elapsed: elapsed)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

private struct AnalogDial: View {
    let date: Date

    var body: some View {
        let calendar = Calendar.current
        let hour = Double(calendar.component(.hour, from: date) % 12)
        let minute = Double(calendar.component(.minute, from: date))
        let second = Double(calendar.component(.second, from: date))
        let hourAngle = hour * 30 + minute * 0.5
        let minuteAngle = minute * 6 + second * 0.1

        ZStack {
            ForEach(0..<12, id: \.self) { index in
                Capsule()
                    .fill(index % 3 == 0 ? Color.white : Color.white.opacity(0.35))
                    .frame(width: index % 3 == 0 ? 3.5 : 2.5, height: index % 3 == 0 ? 11 : 7)
                    .offset(y: -54)
                    .rotationEffect(.degrees(Double(index) * 30))
            }
            Capsule()
                .fill(Color.white)
                .frame(width: 3.5, height: 34)
                .offset(y: -14)
                .rotationEffect(.degrees(hourAngle))
            Capsule()
                .fill(Color.white)
                .frame(width: 2.5, height: 48)
                .offset(y: -20)
                .rotationEffect(.degrees(minuteAngle))
            Circle()
                .fill(Color(red: 0.96, green: 0.62, blue: 0.48))
                .frame(width: 6, height: 6)
        }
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

    static func short(from date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "EEE d"
        return formatter.string(from: date)
    }
}

private enum FaceClock {
    static func parts(_ date: Date) -> (hour: String, minute: String) {
        let calendar = Calendar.current
        return (
            String(calendar.component(.hour, from: date)),
            String(format: "%02d", calendar.component(.minute, from: date))
        )
    }
}
