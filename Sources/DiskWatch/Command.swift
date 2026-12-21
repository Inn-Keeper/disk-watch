import Foundation

/// The child processes running now, so quitting the app can stop them.
final class RunningCommands: @unchecked Sendable {
    static let shared = RunningCommands()
    private let lock = NSLock()
    private var commands: [ObjectIdentifier: Command] = [:]
    private var isStopped = false

    /// False once everything was stopped: nothing new may start while the app quits.
    fileprivate func add(_ command: Command) -> Bool {
        lock.withLock {
            if !isStopped { commands[ObjectIdentifier(command)] = command }
            return !isStopped
        }
    }

    fileprivate func remove(_ command: Command) {
        lock.withLock { commands[ObjectIdentifier(command)] = nil }
    }

    func stopAll() {
        let all = lock.withLock {
            isStopped = true
            return Array(commands.values)
        }
        all.forEach { $0.stop() }
    }
}

/// Runs one child process, once. Cancelling the calling task ends it.
final class Command: @unchecked Sendable {
    typealias Result = (output: String, status: Int32)

    private let process = Process()
    private let output = Pipe()
    private let running: RunningCommands
    private let exited = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Result, Never>?

    init(_ executable: String, _ arguments: [String], in running: RunningCommands = .shared) {
        self.running = running
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Not `waitUntilExit`: off the main thread it can miss the exit and wait forever.
        process.terminationHandler = { [exited] _ in exited.signal() }
    }

    /// The status is -1 when the command couldn't start or ran past its limit.
    func run(timeLimit: TimeInterval) async -> Result {
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let started = lock.withLock {
                    self.continuation = continuation
                    guard !Task.isCancelled, running.add(self) else { return false }
                    return (try? process.run()) != nil
                }
                guard started else { return finish(("", -1)) }

                // Read while it runs: a full pipe would otherwise stop the command forever.
                DispatchQueue.global(qos: .utility).async { [self] in
                    let data = (try? output.fileHandleForReading.readToEnd()) ?? Data()
                    exited.wait()
                    finish((String(decoding: data, as: UTF8.self), process.terminationStatus))
                }
                // Answers even if the process ignores being stopped, so the app never waits on it.
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeLimit) { [weak self] in
                    self?.stop()
                    self?.finish(("", -1))
                }
            }
        } onCancel: {
            stop()
        }
    }

    fileprivate func stop() {
        lock.withLock { if process.isRunning { process.terminate() } }
    }

    /// Only the first result counts.
    private func finish(_ result: Result) {
        running.remove(self)
        let waiting = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        waiting?.resume(returning: result)
    }
}
