//
//  LaunchAgent.swift
//  V2rayU
//
//  Created by yanue on 2018/10/17.
//  Copyright © 2018 yanue. All rights reserved.
//

import Cocoa

actor LaunchAgent: NSObject {
    static let shared = LaunchAgent()

    let singBoxAgentName = "yanue.v2rayu.sing-box"
    let xrayCoreAgentName = "yanue.v2rayu.xray-core"

    let launchAgentDirPath = NSHomeDirectory() + "/Library/LaunchAgents/" 
    var lastCoreFile = getCoreFile()

    override init() {
        super.init()
    }

    private func getAgentPlistPath(_ name: String) -> String {
        return NSHomeDirectory() + "/Library/LaunchAgents/" + name + ".plist"
    }

    // 生成 LaunchAgent plist, 返回是否有写入
    func generateLaunchAgentPlist(coreType: CoreType) -> Bool {
        let agentName = coreType == .SingBox ? singBoxAgentName : xrayCoreAgentName
        let plistPath = getAgentPlistPath(agentName)

        let fileMgr = FileManager.default
        if !fileMgr.fileExists(atPath: launchAgentDirPath) {
            do {
                try fileMgr.createDirectory(atPath: launchAgentDirPath, withIntermediateDirectories: true, attributes: nil)
            } catch {
                logger.error("Failed to create LaunchAgents directory: \(error)")
                return false
            }
        }

        let agentArguments = [lastCoreFile, "run", "-c", "config.json"]

        let dictAgent: NSMutableDictionary = [
            "Label": agentName,
            "WorkingDirectory": AppHomePath,
            "StandardOutPath": coreLogFilePath,
            "StandardErrorPath": coreLogFilePath,
            "ProgramArguments": agentArguments,
            "RunAtLoad": false,
            "KeepAlive": false,
        ]

        if #available(macOS 11.0, *) {
            dictAgent["AbandonProcessGroup"] = true
        }
        dictAgent["ProcessType"] = "Standard"
        // 用户目录里有更新过的 geoip/geosite 时让 xray 用那份, 否则用安装目录(二进制同目录)的
        if coreType == .XrayCore, let assetDir = RuleSetLocator.xrayAssetDirectory() {
            dictAgent["EnvironmentVariables"] = ["XRAY_LOCATION_ASSET": assetDir]
        }

        let rewritten = Self.writePlist(dictAgent, toPath: plistPath)
        logger.info("generateLaunchAgentPlist: \(rewritten ? "wrote" : "unchanged") \(plistPath) with args: \(agentArguments)")
        return rewritten
    }

    /// 内容与文件里的一致时不重写, 返回是否有写入。
    /// 每次启动核心都重写这个文件, macOS 会把它当成新添加的后台项目, 反复提示"后台项目已添加"
    static func writePlist(_ plist: NSDictionary, toPath path: String) -> Bool {
        if let data = FileManager.default.contents(atPath: path),
           let existing = try? PropertyListSerialization.propertyList(from: data, format: nil) as? NSDictionary,
           existing.isEqual(plist) {
            return false
        }
        plist.write(toFile: path, atomically: true)
        return true
    }

    // 加载 LaunchAgent
    func loadAgent(agentName: String) {
        let plistPath = getAgentPlistPath(agentName)
        do {
            let output = try runCommand(at: "/bin/launchctl", with: ["load", "-wF", plistPath])
            logger.info("launchctl load \(plistPath) succeeded. \(output)")
        } catch let error {
            noticeTip(title: "launchctl load failed", informativeText: "plistPath: \(plistPath), error:\(error)")
            logger.info("launchctl load \(plistPath) failed. \(error)")
        }
    }

    // 卸载 LaunchAgent
    func unloadAgent(agentName: String) {
        let plistPath = getAgentPlistPath(agentName)
        do {
            let output = try runCommand(at: "/bin/launchctl", with: ["unload", "-F", plistPath])
            logger.info("launchctl unload \(plistPath) succeeded. \(output)")
        } catch let error {
            logger.info("launchctl unload \(plistPath) failed. \(error)")
        }
    }

    // 启动任务
    func startAgent(coreType: CoreType) -> Bool {
        let agentName = coreType == .SingBox ? singBoxAgentName : xrayCoreAgentName

        // 更新 core file 路径
        lastCoreFile = getCoreFile(mode: coreType)

        // plist 内容有变化才重写; launchd 只在 load 时读 plist, 内容变了要先卸载再加载
        if generateLaunchAgentPlist(coreType: coreType) {
            unloadAgent(agentName: agentName)
        }
        // 调用前 stopAgent 已卸载。旧进程可能还在退出, 这时直接 start 不会启动新实例, 所以照旧 load 后再 start
        loadAgent(agentName: agentName)

        do {
            let output = try runCommand(at: "/bin/launchctl", with: ["start", agentName])
            logger.info("startAgent: \(agentName) ok \(output)")
            return true
        } catch let error {
            alertDialog(title: "startAgent failed.", message: error.localizedDescription, blocking: true)
            return false
        }
    }

    // 检查agent是否存在
    private func agentExists(_ agentName: String) -> Bool {
        let plistPath = getAgentPlistPath(agentName)
        return FileManager.default.fileExists(atPath: plistPath)
    }

    // 停止任务
    func stopAgent() {
        for agentName in [singBoxAgentName, xrayCoreAgentName] {
            guard agentExists(agentName) else { continue }
            do {
                let output = try runCommand(at: "/bin/launchctl", with: ["stop", agentName])
                unloadAgent(agentName: agentName)
                logger.info("stopAgent-ok \(agentName) \(output)")
            } catch let error {
                logger.info("stopAgent-failed: \(agentName) \(error)")
            }
        }
    }

}
