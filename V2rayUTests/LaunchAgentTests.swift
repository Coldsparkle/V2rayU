import Foundation
import Testing
@testable import V2rayU

/// LaunchAgent 的 plist 内容没变时不重写: 每次启动核心都重写, macOS 会把它当成新添加的后台项目, 反复弹"后台项目已添加"
struct LaunchAgentTests {
    private let agent: NSDictionary = [
        "Label": "yanue.v2rayu.sing-box",
        "ProgramArguments": ["/usr/local/v2rayu/bin/sing-box/sing-box-arm64", "run", "-c", "config.json"],
        "RunAtLoad": false,
        "KeepAlive": false,
        "EnvironmentVariables": ["XRAY_LOCATION_ASSET": "/Users/a/.V2rayU"],
    ]
    private let path = NSTemporaryDirectory() + "v2rayu-launchagent-\(UUID().uuidString).plist"

    private var url: URL { URL(fileURLWithPath: path) }

    /// 原子写入会换成新的 inode, 用它判断文件有没有被重写
    private func inode() throws -> Int {
        try FileManager.default.attributesOfItem(atPath: path)[.systemFileNumber] as? Int ?? -1
    }

    @Test("Writes the plist when the file does not exist yet")
    func writesMissing() throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(LaunchAgent.writePlist(agent, toPath: path))
        #expect(NSDictionary(contentsOf: url) == agent)
    }

    @Test("Leaves the file alone when the content is unchanged")
    func skipsUnchanged() throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(LaunchAgent.writePlist(agent, toPath: path))
        let before = try inode()
        #expect(!LaunchAgent.writePlist(agent, toPath: path))
        #expect(try inode() == before)
    }

    @Test("Writes again when the content changes")
    func rewritesChanged() throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        #expect(LaunchAgent.writePlist(agent, toPath: path))
        let changed = NSMutableDictionary(dictionary: agent)
        changed["KeepAlive"] = true
        #expect(LaunchAgent.writePlist(changed, toPath: path))
        #expect(NSDictionary(contentsOf: url) == changed)
    }

    @Test("Writes again when the file cannot be read as a plist")
    func rewritesUnreadable() throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        try "not a plist".write(toFile: path, atomically: true, encoding: .utf8)
        #expect(LaunchAgent.writePlist(agent, toPath: path))
        #expect(NSDictionary(contentsOf: url) == agent)
    }

    @Test("Compares the content, not the order of the keys")
    func ignoresKeyOrder() throws {
        defer { try? FileManager.default.removeItem(atPath: path) }
        try """
        <?xml version="1.0" encoding="UTF-8"?>
        <plist version="1.0"><dict>
        <key>Label</key><string>yanue.v2rayu.sing-box</string>
        <key>RunAtLoad</key><false/>
        <key>KeepAlive</key><false/>
        <key>ProgramArguments</key><array>
        <string>/usr/local/v2rayu/bin/sing-box/sing-box-arm64</string><string>run</string><string>-c</string><string>config.json</string>
        </array>
        <key>EnvironmentVariables</key><dict><key>XRAY_LOCATION_ASSET</key><string>/Users/a/.V2rayU</string></dict>
        </dict></plist>
        """.write(toFile: path, atomically: true, encoding: .utf8)
        let before = try inode()
        #expect(!LaunchAgent.writePlist(agent, toPath: path))
        #expect(try inode() == before)
    }
}
