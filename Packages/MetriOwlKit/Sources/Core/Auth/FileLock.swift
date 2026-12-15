import Darwin
import Foundation

/// A lock shared by the app, the widgets and the notification extension: `flock` on a file in the app group
/// container. Only one process at a time refreshes the session (design.md, decision 6).
public struct FileLock: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// Runs `body` while holding the lock. Waiting happens off the caller's thread.
    public func withLock<T: Sendable>(_ body: @Sendable () async throws -> T) async throws -> T {
        let descriptor = try await Task.detached(priority: .userInitiated) { [url] in
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw POSIXError(.EIO) }
            while flock(fd, LOCK_EX) != 0 {
                if errno != EINTR {
                    close(fd)
                    throw POSIXError(.EIO)
                }
            }
            return fd
        }.value
        defer {
            flock(descriptor, LOCK_UN)
            close(descriptor)
        }
        return try await body()
    }
}
