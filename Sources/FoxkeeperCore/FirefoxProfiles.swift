// The profiles.ini parser, store reader and colour parser are adapted from Pointsman
// (MIT, see THIRD_PARTY_NOTICES.md).
import Foundation
import SQLite3

public struct FirefoxProfile: Equatable, Hashable, Sendable, Identifiable {
    /// The folder as Firefox records it, e.g. "Profiles/abcd1234.work". Names can change, this doesn't.
    public var id: String
    public var name: String
    public var directory: URL
    public var avatar: String?
    /// Theme colour, opaque ARGB.
    public var colorARGB: UInt32?

    public init(id: String, name: String, directory: URL, avatar: String? = nil, colorARGB: UInt32? = nil) {
        self.id = id; self.name = name; self.directory = directory; self.avatar = avatar; self.colorARGB = colorARGB
    }

    public var prefsJS: URL { directory.appending(path: "prefs.js") }
    public var userJS: URL { directory.appending(path: "user.js") }
    public var customKeys: URL { directory.appending(path: "customKeys.json") }
    public var chrome: URL { directory.appending(path: "chrome") }
    public var lockFile: URL { directory.appending(path: ".parentlock") }
}

/// Everything read from Firefox's folder that isn't specific to one profile.
public struct FirefoxInstallation: Equatable, Sendable {
    public var profiles: [FirefoxProfile]
    /// Settings Firefox keeps in sync across a profile group itself, by profile id.
    public var shared: [String: [String: PrefValue]]

    public struct AccessError: Error, CustomStringConvertible {
        public var path: String
        public var underlying: String
        public var denied: Bool
        public var description: String { denied ? "macOS doesn't allow access to \(path)" : "can't read \(path): \(underlying)" }
    }

    public static func read(firefoxFolder: URL) throws -> FirefoxInstallation {
        let iniURL = firefoxFolder.appending(path: "profiles.ini")
        let ini: String
        do { ini = try String(contentsOf: iniURL, encoding: .utf8) } catch {
            throw AccessError(path: iniURL.path, underlying: error.localizedDescription, denied: error.isPermissionDenied)
        }
        func directory(_ path: String) -> URL {
            path.hasPrefix("/") ? URL(filePath: path) : firefoxFolder.appending(path: path)
        }
        var out = FirefoxInstallation(profiles: [], shared: [:])
        func add(_ p: FirefoxProfile) { if !out.profiles.contains(where: { $0.id == p.id }) { out.profiles.append(p) } }

        for entry in ProfilesIni.parse(ini) {
            // Pick stores by StoreID, never by listing the folder: stale stores from earlier groups stay behind.
            if let storeID = entry.storeID {
                let url = firefoxFolder.appending(path: "Profile Groups/\(storeID).sqlite")
                if FileManager.default.fileExists(atPath: url.path) {
                    let store = try ProfileGroupStore.read(url)
                    for r in store.profiles {
                        add(FirefoxProfile(id: r.path, name: r.name, directory: directory(r.path), avatar: r.avatar,
                                           colorARGB: r.themeBg.flatMap(cssColorARGB)))
                        out.shared[r.path] = store.sharedPrefs
                    }
                    if !store.profiles.isEmpty { continue }
                }
            }
            if let path = entry.path { add(FirefoxProfile(id: path, name: entry.name, directory: directory(path))) }
        }
        return out
    }
}

enum ProfilesIni {
    struct Entry: Equatable { var name: String; var path: String?; var storeID: String? }

    static func parse(_ text: String) -> [Entry] {
        var out: [Entry] = []
        var current: [String: String]?
        func flush() {
            if let c = current, let name = c["Name"] { out.append(Entry(name: name, path: c["Path"], storeID: c["StoreID"])) }
            current = nil
        }
        for line in text.split(whereSeparator: \.isNewline).map({ $0.trimmingCharacters(in: .whitespaces) }) {
            if line.hasPrefix("[") { flush(); if line.hasPrefix("[Profile") { current = [:] }; continue }
            guard current != nil, let eq = line.firstIndex(of: "=") else { continue }
            current?[String(line[..<eq])] = String(line[line.index(after: eq)...])
        }
        flush()
        return out
    }
}

/// `Profile Groups/<StoreID>.sqlite`, Firefox 138+. Never written to.
struct ProfileGroupStore {
    struct Row: Equatable { var name: String; var path: String; var avatar: String?; var themeBg: String? }
    var profiles: [Row]
    var sharedPrefs: [String: PrefValue]

    struct ReadError: Error, CustomStringConvertible { var code: Int32; var description: String }

    /// Firefox keeps the store open in WAL mode; a read-only connection still sees its uncheckpointed changes.
    /// SQLite can't open a WAL database read-only without its -wal and -shm files, so a store without a -wal
    /// file (nothing uncheckpointed) is read as immutable instead.
    static func read(_ url: URL) throws -> ProfileGroupStore {
        let uri = url.absoluteString
        do { return try read(uri: uri + "?mode=ro") } catch let e as ReadError
            where e.code == SQLITE_CANTOPEN && !FileManager.default.fileExists(atPath: url.path + "-wal") {
            return try read(uri: uri + "?immutable=1")
        }
    }

    private static func read(uri: String) throws -> ProfileGroupStore {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        func check(_ rc: Int32, _ expected: Int32) throws {
            guard rc == expected else {
                throw ReadError(code: rc & 0xff, description: "\(uri): \(db.map { String(cString: sqlite3_errmsg($0)) } ?? "error \(rc)")")
            }
        }
        try check(sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil), SQLITE_OK)
        sqlite3_busy_timeout(db, 500)

        func rows<T>(_ sql: String, _ map: (OpaquePointer?) -> T?) throws -> [T] {
            var stmt: OpaquePointer?
            defer { sqlite3_finalize(stmt) }
            try check(sqlite3_prepare_v2(db, sql, -1, &stmt, nil), SQLITE_OK)
            var out: [T] = []
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { return out }
                try check(rc, SQLITE_ROW)
                if let t = map(stmt) { out.append(t) }
            }
        }
        func text(_ s: OpaquePointer?, _ col: Int32) -> String? { sqlite3_column_text(s, col).map { String(cString: $0) } }

        let columns = Set(try rows("SELECT name FROM pragma_table_info('Profiles')") { text($0, 0) })
        func column(_ c: String) -> String { columns.contains(c) ? c : "NULL" }
        let profiles = try rows("SELECT name, path, \(column("avatar")), \(column("themeBg")) FROM Profiles ORDER BY id") { s -> Row? in
            guard let name = text(s, 0), let path = text(s, 1) else { return nil }
            return Row(name: name, path: path, avatar: text(s, 2), themeBg: text(s, 3))
        }
        let shared = try rows("SELECT name, value, isBoolean FROM SharedPrefs") { s -> (String, PrefValue)? in
            guard let name = text(s, 0) else { return nil }
            switch sqlite3_column_type(s, 1) {
            case SQLITE_NULL: return nil
            case SQLITE_INTEGER:
                let v = sqlite3_column_int64(s, 1)
                return (name, sqlite3_column_int(s, 2) != 0 ? .bool(v != 0) : .int(Int32(clamping: v)))
            default: return text(s, 1).map { (name, .string($0)) }
            }
        }
        return ProfileGroupStore(profiles: profiles, sharedPrefs: Dictionary(shared, uniquingKeysWith: { $1 }))
    }
}

/// `#rgb`, `#rrggbb`, `rgb(r,g,b)`, `rgba(r,g,b,a)` -> opaque ARGB.
func cssColorARGB(_ css: String) -> UInt32? {
    let s = css.trimmingCharacters(in: .whitespaces).lowercased()
    if s.hasPrefix("#") {
        var hex = String(s.dropFirst())
        if hex.count == 3 { hex = hex.map { "\($0)\($0)" }.joined() }
        guard hex.count == 6, let v = UInt32(hex, radix: 16) else { return nil }
        return 0xff00_0000 | v
    }
    guard s.hasPrefix("rgb"), let open = s.firstIndex(of: "("), let close = s.lastIndex(of: ")") else { return nil }
    let rgb = s[s.index(after: open)..<close].split(separator: ",").prefix(3)
        .compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }.map { UInt32(max(0, min(255, $0.rounded()))) }
    guard rgb.count == 3 else { return nil }
    return 0xff00_0000 | rgb[0] << 16 | rgb[1] << 8 | rgb[2]
}

extension Error {
    /// macOS privacy protection reports EPERM; file permissions report EACCES.
    public var isPermissionDenied: Bool {
        let e = self as NSError
        if e.domain == NSPOSIXErrorDomain { return e.code == Int(EPERM) || e.code == Int(EACCES) }
        if e.domain == NSCocoaErrorDomain, e.code == NSFileReadNoPermissionError || e.code == NSFileWriteNoPermissionError { return true }
        return (e.userInfo[NSUnderlyingErrorKey] as? Error)?.isPermissionDenied ?? false
    }
}
