// Adapted from Pointsman (MIT, see THIRD_PARTY_NOTICES.md).
import CoreServices
import Foundation

/// Watches folders, not files: atomic saves replace a file, so a watch on the file itself would go quiet.
@MainActor final class FileWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: ([String]) -> Void

    init(_ folders: [URL], latency: TimeInterval = 0.3, onChange: @escaping ([String]) -> Void) {
        self.onChange = onChange
        let callback: FSEventStreamCallback = { _, info, _, paths, _, _ in
            let changed = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            let me = Unmanaged<FileWatcher>.fromOpaque(info!).takeUnretainedValue()
            MainActor.assumeIsolated { me.onChange(changed) }
        }
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(), retain: nil, release: nil, copyDescription: nil)
        let paths = folders.map { $0.resolvingSymlinksInPath().path } as CFArray
        stream = FSEventStreamCreate(nil, callback, &context, paths, FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency,
                                     FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents))
        guard let stream else { NSLog("Foxkeeper: can't watch \(folders)"); return }
        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    func stop() {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }
}
