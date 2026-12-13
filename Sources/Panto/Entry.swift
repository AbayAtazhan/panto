import Darwin
import Foundation

@main
enum Entry {
    static func main() {
        setvbuf(stdout, nil, _IONBF, 0)
        let args = CommandLine.arguments

        if args.contains("--stress-test") {
            runBlocking { try await SelfTest.stress() }
            exit(0)
        }

        if args.contains("--window-selftest") {
            runBlocking { try await SelfTest.windowCapture() }
            exit(0)
        }

        if args.contains("--selftest") {
            runBlocking {
                try await SelfTest.run()
            }
            exit(0)
        }

        if let i = args.firstIndex(of: "--gif"), args.count > i + 2 {
            let input = URL(fileURLWithPath: args[i + 1])
            let output = URL(fileURLWithPath: args[i + 2])
            let start = args.count > i + 3 ? (Double(args[i + 3]) ?? 0) : 0
            let duration = args.count > i + 4 ? (Double(args[i + 4]) ?? 6) : 6
            runBlocking {
                try await GIFMaker.make(input: input, output: output, start: start, duration: duration)
            }
            exit(0)
        }

        if let i = args.firstIndex(of: "--screenshot"), args.count > i + 1 {
            let path = args[i + 1]
            let icon = args.count > i + 2 ? args[i + 2] : nil
            runBlocking {
                await MainActor.run {
                    Screenshot.capture(
                        to: URL(fileURLWithPath: path),
                        icon: icon.map { URL(fileURLWithPath: $0) }
                    )
                }
            }
            exit(0)
        }

        if let i = args.firstIndex(of: "--icon"), args.count > i + 1 {
            IconGen.write(to: URL(fileURLWithPath: args[i + 1]))
            exit(0)
        }

        PantoApp.main()
    }
}

private final class TaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var result: Result<Void, Error>?

    func complete(_ value: Result<Void, Error>) { lock.withLock { result = value } }
    var outcome: Result<Void, Error>? { lock.withLock { result } }
}

/// Runs async command-line work while keeping the main run loop alive, so AppKit
/// and AVFoundation main-thread work can still be serviced.
private func runBlocking(_ body: @escaping () async throws -> Void) {
    let box = TaskBox()
    Task.detached {
        do {
            try await body()
            box.complete(.success(()))
        } catch {
            box.complete(.failure(error))
        }
    }

    while box.outcome == nil {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
    }

    if case .failure(let error) = box.outcome {
        FileHandle.standardError.write(Data("error: \(error)\n".utf8))
        exit(1)
    }
}
