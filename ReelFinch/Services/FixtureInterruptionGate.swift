#if DEBUG
import Darwin
import Synchronization

/// The app-host crash check can only be armed for its newly generated synthetic fixture grant.
final class FixtureInterruptionGate: Sendable {
    private let armed = Mutex(false)
    func arm(forSyntheticFixture: Bool) { armed.withLock { $0 = forSyntheticFixture } }
    func handle(_ event: String) {
        guard event == "afterRename" else { return }
        let shouldExit = armed.withLock { value in
            let result = value
            value = false
            return result
        }
        if shouldExit { _exit(87) }
    }
}
#endif
