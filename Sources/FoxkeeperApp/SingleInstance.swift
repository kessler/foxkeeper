import AppKit
import FoxkeeperCore

/// Only one Foxkeeper may run: two would write the same files. macOS usually sees to that, but not when the app
/// is started from a second copy, from a terminal or with `open -n`.
enum SingleInstance {
    private static let show = Notification.Name("dev.kessler.foxkeeper.show")

    /// Takes a lock for as long as the app runs. macOS releases it when the app ends, even after a crash.
    /// Returns false if another Foxkeeper has it.
    static func acquire(_ paths: Paths) -> Bool {
        do { try FileManager.default.createDirectory(at: paths.support, withIntermediateDirectories: true) } catch {
            NSLog("Foxkeeper: can't create \(paths.support.path): \(error)")
            return true
        }
        let fd = open(paths.support.appending(path: ".lock").path, O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else {
            NSLog("Foxkeeper: can't open the lock file: \(String(cString: strerror(errno)))")
            return true
        }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return true }  // Stays open on purpose.
        close(fd)
        return false
    }

    static func askOtherToShowItsWindow(_ paths: Paths) {
        DistributedNotificationCenter.default().postNotificationName(show, object: paths.support.path, userInfo: nil, deliverImmediately: true)
    }

    @MainActor static func whenAsked(_ paths: Paths, _ action: @escaping @MainActor () -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: show, object: paths.support.path, queue: .main) { _ in
            MainActor.assumeIsolated { action() }
        }
    }
}
