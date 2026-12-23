import Foundation
import Testing
@testable import FoxkeeperCore

@Test func pathsFollowTheGivenHome() {
    let p = Paths(home: URL(filePath: "/tmp/h"))
    #expect(p.master.path == "/tmp/h/.config/foxkeeper/master.js")
    #expect(p.firefox.path == "/tmp/h/Library/Application Support/Firefox")
}
