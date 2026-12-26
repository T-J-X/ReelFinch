import XCTest

extension XCTestCase {
    @MainActor
    func rejectUnexpectedUIInterruptions() {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Stop on unexpected dialogs") { _ in
            XCTFail("An unexpected dialog interrupted the UI test. It was left untouched.")
            return false
        }
    }
}
