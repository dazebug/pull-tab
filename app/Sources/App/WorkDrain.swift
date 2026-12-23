import Core
import Foundation

/// Tracks accepted work and socket replies through their last side effect. SIGTERM closes
/// admission and requests exit when the ledger empties. A language restart can close admission
/// only while idle and can reopen it if the restart fails.
final class WorkDrain {
    static let app = WorkDrain()

    private enum State {
        case open, restarting, draining(() -> Void), exiting
    }

    private let lock = NSLock()
    private var state = State.open
    private var count = 0

    func begin() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard case .open = state else { return false }
        count += 1
        return true
    }

    // Even a rejected frame owns its reply until the write completes.
    func beginFrame() -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        if case .exiting = state { return nil }
        count += 1
        if case .open = state { return true }
        return false
    }

    // Called before the accepted parent releases its own slot.
    func beginChild() {
        lock.lock()
        defer { lock.unlock() }
        precondition(count > 0)
        count += 1
    }

    func end() {
        lock.lock()
        precondition(count > 0)
        count -= 1
        let ready = exitCandidate
        lock.unlock()
        ready?()
    }

    private var exitCandidate: (() -> Void)? {
        guard count == 0, case .draining(let ready) = state else { return nil }
        return ready
    }

    /// A new rejection reply can make the ledger busy again before the caller reaches the main
    /// queue. The callback may run repeatedly. Only one call to claimExit can commit the exit.
    func close(ready: @escaping () -> Void) {
        lock.lock()
        switch state {
        case .open, .restarting: state = .draining(ready)
        case .draining, .exiting:
            lock.unlock()
            return
        }
        let candidate = exitCandidate
        lock.unlock()
        candidate?()
    }

    // A new rejection reply may have started while the exit callback waited on the main queue.
    func claimExit() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard exitCandidate != nil else { return false }
        state = .exiting
        return true
    }

    func admitRestart() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard count == 0, case .open = state else { return false }
        state = .restarting
        return true
    }

    func withdrawRestart() {
        lock.lock()
        defer { lock.unlock() }
        if case .restarting = state { state = .open }
    }
}

func installTerminationSignal(drain: WorkDrain, cleanup: @escaping () -> Void) -> DispatchSourceSignal {
    // A caught signal resets to its default across exec. An ignored signal stays ignored.
    signal(SIGTERM) { _ in }
    let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: DispatchQueue(label: "pull-tab.termination-signal"))
    source.setEventHandler {
        drain.close {
            DispatchQueue.main.async {
                guard drain.claimExit() else { return }
                cleanup()
                UserDefaults.standard.synchronize()
                exit(0)
            }
        }
    }
    source.resume()
    return source
}

func cleanUpBeforeExit(server: HostServer?) {
    let departure = ClaudeDelivery.depart()
    ClaudeDelivery.endEveryHelper(departure)
    server?.stop()
}
