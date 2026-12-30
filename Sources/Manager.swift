import AppKit

func loaded() -> Bool {
    (try? runTool("/bin/launchctl",["print",domain+"/"+label])) == 0
}
func exists(_ path: URL) -> Bool { fm.fileExists(atPath:path.path) }
func install() throws {
    try validateCatalog(Scene.allCases)
    let data = try Data(contentsOf:indexURL)
    try validateLayout(plist(data))
    try require(!loaded(), "金门海峡墙纸已在运行。")
    let bundled = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/GoldenGateAerials")
    try require(fm.isExecutableFile(atPath:bundled.path),"找不到内置的切换工具，请使用完整的应用。")
    try fm.createDirectory(at:appData, withIntermediateDirectories:true, attributes:[.posixPermissions:0o700])
    try fm.createDirectory(at:launchFile.deletingLastPathComponent(),withIntermediateDirectories:true)
    if !exists(original) { try data.write(to:original,options:.withoutOverwriting) }
    _ = try plist(Data(contentsOf:original))
    try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:original.path)
    let agentData = try Data(contentsOf:bundled)
    if (try? Data(contentsOf:agent)) != agentData {
        try agentData.write(to:agent,options:.atomic)
    }
    try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:agent.path)
    let opts:Dict = ["Label":label,"ProgramArguments":[agent.path],
         "RunAtLoad":true,"KeepAlive":["SuccessfulExit":false],
         "ThrottleInterval":15,"ProcessType":"Background","LimitLoadToSessionType":"Aqua"]
    let launch = try PropertyListSerialization.data(fromPropertyList:opts,format:.xml,options:0)
    try launch.write(to:launchFile,options:.atomic)
    try fm.setAttributes([.posixPermissions:0o600],ofItemAtPath:launchFile.path)
    let ret = try runTool("/bin/launchctl",["bootstrap",domain,launchFile.path])
    try require(ret == 0 && loaded(),"登录项未能启动。请检查“系统设置 → 通用 → 登录项与扩展”是否允许 GoldenGateAerials 在后台运行。")
}
func removeAgent(restore:Bool) throws {
    let saved = restore ? try Data(contentsOf:original) : nil
    if let saved {
        _ = try plist(saved)
        try require(ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27,"系统已升级，请选择保留当前墙纸后卸载。")
    }
    if loaded() {
        let ret = try runTool("/bin/launchctl",["bootout",domain+"/"+label])
        try require(ret == 0,"无法停止登录项，已保留备份。")
        for _ in 0..<20 {
            if !loaded() { break }
            Thread.sleep(forTimeInterval:0.1)
        }
        try require(!loaded(),"登录项仍在退出中，请稍后重试。")
    }
    if exists(launchFile) { try fm.removeItem(at:launchFile) }
    if let saved {
        let current = try Data(contentsOf:indexURL)
        try commit(saved,replacing:current)
        try require(tryData(indexURL) == saved,"保存原设置失败，已保留备份。")
    }
    for file in [agent,history,original] where exists(file) { try fm.removeItem(at:file) }
    if exists(appData), try fm.contentsOfDirectory(atPath:appData.path).isEmpty { try fm.removeItem(at:appData) }
}
func tryData(_ url:URL) -> Data? { try? Data(contentsOf:url) }
func current() -> String {
    guard let raw = tryData(indexURL), let idx = try? plist(raw),
          let e = try? Entry(idx["AllSpacesAndDisplays"]) else { return "自定义墙纸" }
    return e.scene?.title ?? (e.name == "default" ? "系统默认墙纸" : "其他墙纸")
}
func state() -> String {
    let mode = Scene.preferred == .night ? "深色" : "浅色"
    return "当前为\(mode)外观，使用\(current())。"
}
@discardableResult
func prompt(_ title:String,_ info:String,_ buttons:[String] = ["好"], caution:Bool = false) -> Int {
    let alert = NSAlert()
    alert.alertStyle = caution ? .warning : .informational
    if !caution, let icon = NSImage(systemSymbolName:"sun.horizon.fill",accessibilityDescription:"金门海峡") {
        alert.icon = icon.withSymbolConfiguration(.init(paletteColors:[.systemOrange,.systemBlue]))
    }
    alert.messageText = title
    alert.informativeText = info
    for title in buttons { alert.addButton(withTitle:title) }
    if let cancel = alert.buttons.first(where: { $0.title == "取消" || $0.title == "关闭" }) {
        cancel.keyEquivalent = "\u{1b}"
    }
    return alert.runModal().rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
}

@main
struct Manager {
    static func main() {
        let args = CommandLine.arguments
        if let action = args.dropFirst().first, ["--install","--restore","--status","--sync"].contains(action) {
            do {
                switch action {
                case "--install": try install()
                case "--restore": try removeAgent(restore:true)
                case "--sync": try apply(.preferred,reason:"手动同步")
                default: break
                }
                print("运行中 = \(loaded())。\(state())")
            } catch {
                print(error.localizedDescription)
                exit(1)
            }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = WindowDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
    static func present() {
        let running = loaded()
        let installed = exists(original) || exists(launchFile) || running
        let detail = "浅色外观使用「金门海峡日落」，深色外观使用「金门海峡夜晚」。桌面和屏保共用系统航拍，保留锁屏与解锁动画。"
        do {
            if !installed {
                let choice = prompt("启用金门海峡墙纸？",detail + "\n\n启用后会备份当前墙纸并添加本地登录项。切换时桌面可能短暂刷新。",["启用","取消"])
                if choice == 0 { try install(); prompt("已启用","系统会在几秒内同步墙纸。再次打开此应用可以卸载并恢复原设置。") }
                return
            }
            let layout = try? plist(Data(contentsOf:indexURL))
            let paused = (try? validateLayout(layout ?? [:])) == nil
            let heading = !running ? "自动切换未运行" : paused ? "自动切换已暂停" : "正在跟随系统外观"
            var text = state() + "\n\n" + detail
            if paused { text += "\n\n检测到其他墙纸或独立屏保设置，已暂停切换。选回同一段金门海峡航拍后可立即同步。" }
            let choice = prompt(heading,text,["关闭",running ? "立即同步" : "重新启用","卸载…"])
            if choice == 1 {
                if running {
                    let changed = try apply(.preferred,reason:"手动同步")
                    prompt(changed ? "已同步" : "已与系统外观同步",state())
                } else {
                    try install()
                    prompt("已重新启用","系统会在几秒内同步墙纸。")
                }
            } else if choice == 2 {
                let action = prompt("卸载金门海峡墙纸联动？","这会移除登录项和本地切换工具。恢复原设置会用安装前的备份替换当前桌面与屏保配置。两段原版航拍视频都会保留。",["取消","卸载并恢复原设置","卸载并保留当前墙纸"],caution:true)
                if action == 1 || action == 2 {
                    try removeAgent(restore:action == 1)
                    prompt("已卸载",action == 1 ? "已恢复安装前的桌面和屏保设置。" : "已保留当前墙纸。")
                }
            }
        } catch { prompt("未能完成操作",error.localizedDescription,caution:true) }
    }
}

final class WindowDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.activate()
        perform(#selector(show), with:nil, afterDelay:0.08)
    }
    @objc func show() {
        Manager.present()
        NSApp.terminate(nil)
    }
}
