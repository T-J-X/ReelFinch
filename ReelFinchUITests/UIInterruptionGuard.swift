import XCTest

extension XCTestCase {
    @MainActor
    func rejectUnexpectedUIInterruptions() {
        continueAfterFailure = false
        addUIInterruptionMonitor(withDescription: "Dismiss interfering dialogs safely") { alert in
            if alert.buttons["Don't Allow"].exists {
                alert.buttons["Don't Allow"].click()
                return true
            }
            if alert.buttons["Deny"].exists {
                alert.buttons["Deny"].click()
                return true
            }
            if alert.buttons["Not Now"].exists {
                alert.buttons["Not Now"].click()
                return true
            }
            if alert.buttons["Cancel"].exists {
                alert.buttons["Cancel"].click()
                return true
            }
            XCTFail("An unexpected dialog interrupted the UI test. It was left untouched; clear the desktop before rerunning.")
            return false
        }
    }
}
