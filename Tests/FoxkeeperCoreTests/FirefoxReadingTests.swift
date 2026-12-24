import Foundation
import SQLite3
import Testing
@testable import FoxkeeperCore

/// A temporary home folder with fake Firefox files, removed afterwards.
final class TempHome {
    let paths: Paths
    init() throws {
        let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: "foxkeeper-\(UUID().uuidString)")
        paths = Paths(home: url)
        try FileManager.default.createDirectory(at: paths.firefox, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: paths.home) }

    func write(_ text: String, _ url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
    func read(_ url: URL) throws -> String { try String(contentsOf: url, encoding: .utf8) }

    func makeProfile(_ name: String, prefs: String = "") throws -> FirefoxProfile {
        let id = "Profiles/\(name)"
        let p = FirefoxProfile(id: id, name: name, directory: paths.firefox.appending(path: id))
        try write(prefs, p.prefsJS)
        return p
    }

    func makeStore(_ id: String, _ sql: String) throws {
        let url = paths.firefox.appending(path: "Profile Groups/\(id).sqlite")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        #expect(sqlite3_open(url.path, &db) == SQLITE_OK)
        #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
    }
}

@Suite struct FirefoxReadingTests {
    static let schema = """
    PRAGMA journal_mode=WAL;
    CREATE TABLE Profiles(id INTEGER PRIMARY KEY, path TEXT, name TEXT, avatar TEXT, themeId TEXT, themeFg TEXT, themeBg TEXT);
    CREATE TABLE SharedPrefs(id INTEGER PRIMARY KEY, name TEXT, value BLOB, isBoolean INTEGER);
    INSERT INTO Profiles(path,name,avatar,themeBg) VALUES('Profiles/a.one','Personal','star','#fff'),('Profiles/b.two','Work','briefcase','rgb(1,2,3)');
    INSERT INTO SharedPrefs(name,value,isBoolean) VALUES('datareporting.usage.uploadEnabled',1,1),('datareporting.policy.currentPolicyVersion',2,0),('x.gone',NULL,0);
    """

    @Test func findsGroupAndOldStyleProfilesButNotStaleStores() throws {
        let h = try TempHome()
        try h.makeStore("live", Self.schema)
        try h.makeStore("stale", Self.schema.replacingOccurrences(of: "Personal", with: "Ghost").replacingOccurrences(of: "a.one", with: "z.ghost"))
        try h.write("[General]\nVersion=2\n\n[Profile0]\nName=x\nIsRelative=1\nPath=Profiles/b.two\nStoreID=live\n\n[Profile1]\nName=old\nIsRelative=0\nPath=/tmp/old\n",
                    h.paths.firefox.appending(path: "profiles.ini"))
        let f = try FirefoxInstallation.read(firefoxFolder: h.paths.firefox)
        #expect(f.profiles.map(\.name) == ["Personal", "Work", "old"])
        #expect(f.profiles.map(\.colorARGB) == [0xffffffff, 0xff010203, nil])
        #expect(f.profiles[0].directory.path == h.paths.firefox.path + "/Profiles/a.one")
        #expect(f.profiles[2].directory.path == "/tmp/old")
        #expect(f.shared["Profiles/a.one"] == ["datareporting.usage.uploadEnabled": .bool(true), "datareporting.policy.currentPolicyVersion": .int(2)])
        #expect(f.shared["/tmp/old"] == nil)
    }

    @Test func deniedAccessIsReportedAsDenied() throws {
        let h = try TempHome()
        let ini = h.paths.firefox.appending(path: "profiles.ini")
        try h.write("", ini)
        #expect(chmod(ini.path, 0) == 0)
        let e = #expect(throws: FirefoxInstallation.AccessError.self) { try FirefoxInstallation.read(firefoxFolder: h.paths.firefox) }
        #expect(e?.denied == true)
        try FileManager.default.removeItem(at: ini)
        #expect(throws: FirefoxInstallation.AccessError.self) { try FirefoxInstallation.read(firefoxFolder: h.paths.firefox) }
    }

    @Test func lockTellsWhoHasTheProfileOpen() throws {
        let h = try TempHome()
        let p = try h.makeProfile("a")
        #expect(try ProfileLock.owner(of: p) == nil)
        try ProfileLock.hold(p) {}
        #expect(ProfileLock.lastStart(of: p) == nil, "our own lock must not look like a Firefox start")

        // Another process holding the lock the way Firefox does.
        let holder = Process()
        holder.executableURL = URL(filePath: "/usr/bin/perl")
        holder.arguments = ["-e", "use Fcntl; open(F,'>',$ARGV[0]); my $l=pack('q q l s s',0,0,0,F_WRLCK,0); fcntl(F,F_SETLK,$l) or die; $|=1; print 'x'; <STDIN>;", p.lockFile.path]
        let out = Pipe(), hold = Pipe()
        holder.standardOutput = out
        holder.standardInput = hold
        try holder.run()
        #expect(try out.fileHandleForReading.read(upToCount: 1) == Data("x".utf8), "the helper took the lock")
        #expect(try ProfileLock.owner(of: p) == holder.processIdentifier)
        #expect(throws: ProfileLock.Busy.self) { try ProfileLock.hold(p) {} }
        #expect(ProfileLock.lastStart(of: p) != nil)
        try hold.fileHandleForWriting.close()
        holder.waitUntilExit()
        #expect(try ProfileLock.owner(of: p) == nil)
    }

    @Test(.enabled(if: FileManager.default.fileExists(atPath: "/Applications/Firefox.app"))) func readsTheInstalledFirefoxDefaults() throws {
        let d = try FirefoxDefaults.read(app: URL(filePath: "/Applications/Firefox.app"))
        #expect(d.values.count > 2000)
        #expect(d.values["browser.urlbar.trimURLs"] == .bool(true))
        #expect(d.sticky.contains("browser.uidensity"))
        #expect(d.values["privacy.query_stripping.enabled"] == .bool(false), "compiled in, known from the catalog")
        #expect(d.values["dom.webnotifications.enabled"] == nil, "compiled in and not in the catalog, so unknown")
    }

    @Test func importHidesLeftoversButNotRealSettings() {
        for n in ["browser.crashReports.cleanupCheck.lastDate", "browser.download.viewableInternally.typeWasRegistered.jxl", "browser.startup.lastColdStartupCheck",
                  "network.cookie.validation.lastEpoch", "browser.urlbar.lastUrlbarSearchSeconds", "devtools.toolbox.footer.height"] {
            #expect(KnownPrefs.looksLikeState(n), "\(n)")
        }
        for n in ["browser.contentblocking.category", "browser.startup.page", "browser.startup.homepage", "sidebar.verticalTabs", "network.trr.mode",
                  "signon.rememberSignons", "privacy.trackingprotection.enabled", "browser.toolbars.bookmarks.visibility"] {
            #expect(!KnownPrefs.looksLikeState(n), "\(n)")
        }
    }

    @Test func telemetryListIsNotTreatedAsInternal() {
        for name in KnownPrefs.telemetryOff.keys { #expect(!KnownPrefs.isInternal(name), "\(name)") }
        #expect(KnownPrefs.isInternal("toolkit.profiles.storeID"))
    }
}
