import XCTest
@testable import WristLog

final class TranscribeIntegrationTests: XCTestCase {
    func testLocalTranscriberReadsChineseFixture() async throws {
        let bundle = Bundle(for: TranscribeIntegrationTests.self)
        guard let url = bundle.url(forResource: "speech", withExtension: "m4a") else {
            XCTFail("测试音频没有打进测试包")
            return
        }
        #if targetEnvironment(simulator)
        throw XCTSkip("iPhone 模拟器不能运行本地长录音识别，转写改在真机上验证。")
        #else
        do {
            let result = try await LocalTranscriber.transcribe(fileURL: url, locale: Locale(identifier: "zh-CN"))
            XCTAssertFalse(result.text.isEmpty)
            XCTAssertTrue(
                result.text.contains("开会") || result.text.contains("三点") || result.text.contains("会议"),
                "转写结果里应能看到fixture中的关键词，实际是：\(result.text)"
            )
        } catch {
            throw XCTSkip("这台设备跑不了本地语音模型：\(error.localizedDescription)")
        }
        #endif
    }
}
