import Foundation

/// Where Foxkeeper and Firefox keep their files. Injected everywhere so tests use a temporary home.
public struct Paths: Sendable {
    public var home: URL
    public init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    public var config: URL { home.appending(path: ".config/foxkeeper") }
    public var master: URL { config.appending(path: "master.js") }
    public var masterShortcuts: URL { config.appending(path: "customKeys.json") }
    public var sharedStyling: URL { config.appending(path: "chrome") }
    public var overrides: URL { config.appending(path: "profiles") }

    public var support: URL { home.appending(path: "Library/Application Support/Foxkeeper") }
    public var state: URL { support.appending(path: "state.json") }
    public var backups: URL { support.appending(path: "Backups") }

    public var firefox: URL { home.appending(path: "Library/Application Support/Firefox") }
}
