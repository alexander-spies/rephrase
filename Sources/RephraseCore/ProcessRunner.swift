import Foundation
import Synchronization

public enum ProcessOutcome: Equatable, Sendable {
    case launchFailed(String)
    case timedOut
    case cancelled
    case finished(status: Int32, stdout: String, stderr: String)
}

/// Runs a configured `Process`, feeds stdin, reads stdout and stderr concurrently and
/// races completion against a timeout and against cancellation of the calling task.
/// On timeout or cancellation it returns at once without waiting for the pipes to
/// reach EOF (orphaned children may keep them open).
enum ProcessRunner {
    /// Runs its action at most once.
    private final class Once: Sendable {
        private let fired = Mutex(false)
        private let action: @Sendable () -> Void
        init(_ action: @escaping @Sendable () -> Void) { self.action = action }
        func run() {
            if fired.withLock({ let was = $0; $0 = true; return !was }) { action() }
        }
    }

    private final class Buffer: Sendable {
        private let data = Mutex(Data())
        func append(_ chunk: Data) { data.withLock { $0.append(chunk) } }
        var text: String { data.withLock { String(decoding: $0, as: UTF8.self) } }
    }

    static func run(_ process: Process, stdin input: Data, timeout: Duration) async -> ProcessOutcome {
        // Don't start what nobody waits for any more.
        if Task.isCancelled { return .cancelled }

        let stdinPipe = Pipe(), stdoutPipe = Pipe(), stderrPipe = Pipe()
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutBuffer = Buffer(), stderrBuffer = Buffer()
        let done = DispatchGroup()  // enters: exit, stdout EOF, stderr EOF
        for _ in 0..<3 { done.enter() }
        let stdoutLeave = Once { done.leave() }, stderrLeave = Once { done.leave() }

        func drain(_ pipe: Pipe, into buffer: Buffer, leave: Once) {
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let chunk = handle.availableData
                if chunk.isEmpty {
                    handle.readabilityHandler = nil
                    leave.run()
                } else {
                    buffer.append(chunk)
                }
            }
        }
        drain(stdoutPipe, into: stdoutBuffer, leave: stdoutLeave)
        drain(stderrPipe, into: stderrBuffer, leave: stderrLeave)
        process.terminationHandler = { _ in done.leave() }

        // Abandon a reader: stop the handler, close the fd and balance the group so
        // that the pending notify block (and everything it retains) is released.
        @Sendable func abandon(_ pipe: Pipe, _ leave: Once) {
            pipe.fileHandleForReading.readabilityHandler = nil
            try? pipe.fileHandleForReading.close()
            leave.run()
        }

        let box = Mutex(process)
        let gate = Mutex<CheckedContinuation<ProcessOutcome, Never>?>(nil)
        @Sendable func resume(_ outcome: ProcessOutcome) -> Bool {
            guard let c = gate.withLock({ state in defer { state = nil }; return state }) else { return false }
            c.resume(returning: outcome)
            return true
        }

        // Gives up on the process, for a timeout and for a cancelled caller alike: stop
        // reading (abandoned readers must not outlive the call), ask it to terminate and
        // kill it if it ignores that.
        @Sendable func stop(_ outcome: ProcessOutcome) {
            guard resume(outcome) else { return }
            abandon(stdoutPipe, stdoutLeave)
            abandon(stderrPipe, stderrLeave)
            let pid = box.withLock { p -> Int32? in
                guard p.isRunning else { return nil }
                p.terminate()
                return p.processIdentifier
            }
            guard let pid else { return }
            Task.detached {
                try? await Task.sleep(for: .seconds(2))
                if box.withLock({ $0.isRunning }) { kill(pid, SIGKILL) }
            }
        }

        do {
            try box.withLock { try $0.run() }
        } catch {
            abandon(stdoutPipe, stdoutLeave)
            abandon(stderrPipe, stderrLeave)
            return .launchFailed(error.localizedDescription)
        }

        var timer: Task<Void, Never>?
        defer { timer?.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<ProcessOutcome, Never>) in
                gate.withLock { $0 = continuation }

                timer = Task.detached {
                    try? await Task.sleep(for: timeout)
                    stop(.timedOut)
                }

                done.notify(queue: .global()) {
                    let status = box.withLock { $0.terminationStatus }
                    _ = resume(.finished(status: status, stdout: stdoutBuffer.text, stderr: stderrBuffer.text))
                }

                // Writing may block on a full pipe, so keep it off this thread. Without
                // F_SETNOSIGPIPE a child that exits early would kill us with SIGPIPE.
                let writer = stdinPipe.fileHandleForWriting
                _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
                DispatchQueue.global().async {
                    try? writer.write(contentsOf: input)
                    try? writer.close()
                }

                // Cancelled before the gate was set: the handler found nothing to stop.
                if Task.isCancelled { stop(.cancelled) }
            }
        } onCancel: {
            stop(.cancelled)
        }
    }
}
