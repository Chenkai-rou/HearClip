import Foundation
import HearClipCore

@MainActor struct TranscriptBufferTests {
    func testRecognitionLanguagesExposeStableLocales() {
        expectEqual(RecognitionLanguage.chineseMandarin.localeIdentifier, "zh-CN")
        expectEqual(RecognitionLanguage.englishUS.localeIdentifier, "en-US")
        expectEqual(RecognitionLanguage(rawValue: "unknown") ?? .chineseMandarin, .chineseMandarin)
    }
    func testPartialCorrectionsReplaceRatherThanRepeat() {
        var buffer = TranscriptBuffer()
        buffer.update(start: 0, end: 2, text: "向心")
        buffer.update(start: 0, end: 4, text: "向心力的公式是什么？")
        expectEqual(buffer.snapshot(at: 4), "向心力的公式是什么？")
    }
    func testSeparateUtterancesStayInOrder() {
        var buffer = TranscriptBuffer()
        buffer.update(start: 4, end: 6, text: "方向是什么？")
        buffer.update(start: 0, end: 3, text: "什么是向心力？")
        expectEqual(buffer.snapshot(at: 6), "什么是向心力？\n方向是什么？")
    }
    func testMergedCorrectionReplacesOverlappingFragments() {
        var buffer = TranscriptBuffer()
        buffer.update(start: 0, end: 2, text: "向心力")
        buffer.update(start: 2, end: 4, text: "的方向？")
        buffer.update(start: 0, end: 4, text: "向心力的方向是什么？")
        expectEqual(buffer.snapshot(at: 4), "向心力的方向是什么？")
    }
    func testOnlyRecentMinuteIsCopied() {
        var buffer = TranscriptBuffer(maxAge: 60)
        buffer.update(start: 0, end: 2, text: "旧问题")
        buffer.update(start: 65, end: 68, text: "新问题")
        expectEqual(buffer.snapshot(at: 68), "新问题")
    }
    func testClearingDoesNotRestoreLateOldResults() {
        var buffer = TranscriptBuffer()
        buffer.update(start: 0, end: 2, text: "旧问题")
        buffer.clear(through: 3)
        buffer.update(start: 0, end: 3, text: "旧问题修订")
        buffer.update(start: 4, end: 6, text: "新问题")
        expectEqual(buffer.snapshot(at: 6), "新问题")
    }
    func testBlankAndInvalidResultsLeaveTextIntact() {
        var buffer = TranscriptBuffer()
        buffer.update(start: 0, end: 2, text: "有效文字")
        buffer.update(start: 3, end: 2, text: "无效")
        buffer.update(start: .nan, end: 4, text: "无效")
        buffer.update(start: 0, end: 2, text: " \n ")
        expectEqual(buffer.snapshot(at: 4), "有效文字")
    }
    func testLongTranscriptIsBounded() {
        var buffer = TranscriptBuffer()
        buffer.update(start: 0, end: 2, text: String(repeating: "字", count: 5000))
        expectEqual(buffer.snapshot(at: 2).count, 3000)
    }
}

var failures = 0
@MainActor func expectEqual<T: Equatable>(_ actual: T, _ expected: T, file: StaticString = #filePath, line: UInt = #line) {
    if actual != expected { failures += 1; print("FAIL at \(file):\(line)") }
}
let tests = TranscriptBufferTests()
tests.testRecognitionLanguagesExposeStableLocales()
tests.testPartialCorrectionsReplaceRatherThanRepeat()
tests.testSeparateUtterancesStayInOrder()
tests.testMergedCorrectionReplacesOverlappingFragments()
tests.testOnlyRecentMinuteIsCopied()
tests.testClearingDoesNotRestoreLateOldResults()
tests.testBlankAndInvalidResultsLeaveTextIntact()
tests.testLongTranscriptIsBounded()
print(failures == 0 ? "PASS: 8 core checks" : "FAILED: \(failures) checks")
exit(failures == 0 ? 0 : 1)
