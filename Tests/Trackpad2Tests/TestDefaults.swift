import Foundation
import XCTest

extension XCTestCase {
    /// A defaults domain for tests, emptied before use and after the test. Tests reuse a few
    /// fixed names rather than a new one each time: macOS's preferences daemon writes a domain's
    /// file a moment after it changes, so per-test domains would leave a file behind every run.
    func scratchDomain(_ name: String = "trackpad2.tests") -> String {
        UserDefaults.standard.removePersistentDomain(forName: name)
        addTeardownBlock { UserDefaults.standard.removePersistentDomain(forName: name) }
        return name
    }

    func scratchDefaults() -> UserDefaults { UserDefaults(suiteName: scratchDomain())! }
}
