import Foundation

public enum CancellableSubprocess {
    private final class Registry: @unchecked Sendable {
        private let lock = NSLock()
        private var activeProcess: Process?

        func setActive(_ process: Process?) {
            lock.withLock { activeProcess = process }
        }

        func terminateActive() {
            lock.withLock {
                guard let process = activeProcess else { return }
                CancellableSubprocess.forceTerminate(process)
                activeProcess = nil
            }
        }

        func clearIfMatching(_ process: Process) {
            lock.withLock {
                if activeProcess === process {
                    activeProcess = nil
                }
            }
        }
    }

    private static let registry = Registry()

    public static func terminateActive() {
        registry.terminateActive()
    }

    public static func run(
        executableURL: URL,
        arguments: [String],
        isCancelled: @escaping @Sendable () -> Bool
    ) throws -> (stdout: Data, stderr: Data, exitCode: Int32) {
        terminateActive()

        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments

        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        let stdoutHandle = outputPipe.fileHandleForReading
        let stderrHandle = errorPipe.fileHandleForReading

        registry.setActive(process)
        defer { registry.clearIfMatching(process) }

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            semaphore.signal()
        }

        var wasCancelled = false

        do {
            try process.run()
        } catch {
            throw BenchmarkError.computationFailed(error.localizedDescription)
        }

        var finished = false
        while !finished {
            switch semaphore.wait(timeout: .now() + 0.05) {
            case .success:
                finished = true
            case .timedOut:
                if isCancelled(), process.isRunning {
                    wasCancelled = true
                    forceTerminate(process)
                }
                if !process.isRunning {
                    finished = true
                }
            }
        }

        let stdout = stdoutHandle.readDataToEndOfFile()
        let stderr = stderrHandle.readDataToEndOfFile()
        let exitCode = process.terminationStatus

        if wasCancelled || isCancelled() {
            throw BenchmarkError.cancelled
        }

        return (stdout, stderr, exitCode)
    }

    private static func forceTerminate(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()

        let deadline = ContinuousClock.now + .milliseconds(500)
        while process.isRunning && ContinuousClock.now < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }

        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
    }
}