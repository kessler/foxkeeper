import Foundation
import Synchronization

/// Firefox holds an fcntl lock on `.parentlock` while a profile is open. The file itself always stays behind,
/// so only the lock says whether the profile is running.
public enum ProfileLock {
    /// Closing any descriptor of a file drops all of this process's fcntl locks on it, so checks and holds
    /// must never overlap.
    private static let gate = Mutex(())

    public struct Busy: Error, CustomStringConvertible {
        public var pid: pid_t?
        public var description: String { "the profile is open in Firefox" }
    }

    /// The Firefox process that has this profile open, however it was started.
    public static func owner(of profile: FirefoxProfile) throws -> pid_t? {
        try gate.withLock { _ in
            let fd = open(profile.lockFile.path, O_RDONLY)
            if fd < 0 {
                if errno == ENOENT { return nil }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            defer { close(fd) }
            var l = whole(F_WRLCK)
            guard fcntl(fd, F_GETLK, &l) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            return l.l_type == Int16(F_UNLCK) ? nil : l.l_pid
        }
    }

    /// Runs `body` while Firefox can't open the profile. Throws `Busy` if it already has.
    public static func hold<T: Sendable>(_ profile: FirefoxProfile, _ body: () throws -> T) throws -> T {
        try gate.withLock { _ in
            let path = profile.lockFile.path
            let isNew = !FileManager.default.fileExists(atPath: path)
            let fd = open(path, O_WRONLY | O_CREAT, 0o666)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { close(fd) }
            // A lock file we created must not look like Firefox just started.
            if isNew { var old = [timeval(), timeval()]; futimes(fd, &old) }
            var l = whole(F_WRLCK)
            guard fcntl(fd, F_SETLK, &l) == 0 else {
                if errno == EACCES || errno == EAGAIN { throw Busy() }
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return try body()
        }
    }

    /// Firefox truncates the lock file when it opens the profile, so its date is the last start.
    public static func lastStart(of profile: FirefoxProfile) -> Date? {
        modificationDate(profile.lockFile).flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }
    }

    private static func whole(_ type: Int32) -> flock {
        flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(type), l_whence: Int16(SEEK_SET))
    }
}

func modificationDate(_ url: URL) -> Date? {
    (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
}
