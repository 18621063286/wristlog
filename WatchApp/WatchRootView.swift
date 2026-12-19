import SwiftUI

struct WatchRootView: View {
    @EnvironmentObject private var controller: WatchController

    var body: some View {
        VStack(spacing: 10) {
            Text(controller.isRecording ? "正在录音" : "腕记")
                .font(.headline)
            Text(controller.elapsedText)
                .font(.system(.title2, design: .monospaced))
            Text(controller.statusText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if controller.isRecording {
                Button("标记这一刻") {
                    controller.addMark()
                }
                Button("按住结束") {}
                    .simultaneousGesture(
                        LongPressGesture(minimumDuration: 1).onEnded { _ in
                            controller.stop()
                        }
                    )
            } else {
                Button("开始全天录音") {
                    Task { await controller.start() }
                }
                .tint(.red)
            }
        }
        .padding(.horizontal, 6)
    }
}
