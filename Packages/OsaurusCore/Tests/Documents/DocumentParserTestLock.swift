import Foundation

/// Serializes tests that mutate or depend on DocumentParser/DocumentFormatRegistry
/// process-wide state. Swift Testing's `.serialized` only applies within one
/// suite, so separate document suites can otherwise race on registry adapters
/// and adapter timeout overrides under the full parallel suite.
actor DocumentParserTestLock {
    static let shared = DocumentParserTestLock()

    private var isLocked = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func run<T>(_ body: () async throws -> T) async rethrows -> T {
        await acquire()
        defer { release() }
        return try await body()
    }

    private func acquire() async {
        if !isLocked {
            isLocked = true
            return
        }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }

    private nonisolated func release() {
        Task { await releaseOnActor() }
    }

    private func releaseOnActor() {
        if waiters.isEmpty {
            isLocked = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }
}
