import AppKit
import Foundation
import Darwin

typealias Dict = [String:Any]
let fm = FileManager.default
let home = fm.homeDirectoryForCurrentUser
let appData = home.appendingPathComponent("Library/Application Support/GoldenGateAerials")
let agent = appData.appendingPathComponent("GoldenGateAerials")
let original = appData.appendingPathComponent("Original.plist")
let history = appData.appendingPathComponent("Switch.log")
let label = "local.GoldenGateAerials"
let launchFile = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
let domain = "gui/\(getuid())"
let wp = home.appendingPathComponent("Library/Application Support/com.apple.wallpaper")
let indexURL = wp.appendingPathComponent("Store/Index.plist")
let catalog = URL(fileURLWithPath:"/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/Resources/entries.json")
let provider = "com.apple.wallpaper.choice.aerials"
let roots = ["AllSpacesAndDisplays","SystemDefault"]

enum Scene: String, CaseIterable {
    case sunset = "4207734D-74FE-4F92-B5E1-6EC8DEE24A15"
    case night = "86E89C23-C39B-44C8-A985-E56EEA6456FE"
    var title: String { self == .night ? "金门海峡夜晚" : "金门海峡日落" }
    var shot: String { self == .night ? "GG_A_NIGHT" : "GG_A_SUNSET" }
    var available: Bool {
        let local = wp.appendingPathComponent("aerials/videos/\(rawValue).mov")
        let builtIn = URL(fileURLWithPath:"/System/Library/Wallpapers/.default/Golden Gate.mov")
        return (self == .sunset ? [builtIn,local] : [local]).contains {
            fm.isReadableFile(atPath:$0.path) && ((try? $0.resourceValues(forKeys:[.fileSizeKey]).fileSize) ?? 0) > 1000000
        }
    }
    static var preferred: Scene {
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        let style = CFPreferencesCopyValue("AppleInterfaceStyle" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? String
        return style == "Dark" ? .night : .sunset
    }
}

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

func require(_ ok: Bool, _ message: String) throws {
    if !ok { throw Problem(message) }
}
func report(_ text: String) {
    let now = ISO8601DateFormatter().string(from: Date())
    var lines = ((try? String(contentsOf:history, encoding:.utf8)) ?? "").split(separator:"\n").suffix(39).map(String.init)
    lines.append("\(now)  \(text)")
    try? (lines.joined(separator:"\n") + "\n").write(to:history, atomically:true, encoding:.utf8)
}
func plist(_ d: Data) throws -> Dict {
    guard let obj = try PropertyListSerialization.propertyList(from:d, options:[], format:nil) as? Dict else {
        throw Problem("无法读取当前墙纸设置。")
    }
    return obj
}
func packed(_ value: Dict) throws -> Data {
    try PropertyListSerialization.data(fromPropertyList:value, format:.binary, options:0)
}
func validateCatalog(_ scenes:[Scene]) throws {
    try require(ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 27,"系统版本已变更，已暂停自动切换。")
    let json = try JSONSerialization.jsonObject(with:Data(contentsOf:catalog)) as? Dict
    let assets = json?["assets"] as? [Dict] ?? []
    for s in scenes {
        try require(assets.contains { ($0["id"] as? String) == s.rawValue && ($0["shotID"] as? String) == s.shot },
                    "系统航拍目录已更改，未找到「\(s.title)」。")
        try require(s.available, "请在“系统设置 → 墙纸”中下载「\(s.title)」。")
    }
}

struct Entry {
    var root, linked, content, choice: Dict
    init(_ item: Any?) throws {
        guard let root = item as? Dict, root["Type"] as? String == "linked",
              let linked = root["Linked"] as? Dict, let content = linked["Content"] as? Dict,
              let choices = content["Choices"] as? [Dict], choices.count == 1,
              let choice = choices.first else { throw Problem("已保留你单独设置的桌面或屏保。要恢复联动，请让所有空间和屏保使用同一段金门海峡航拍。") }
        self.root = root
        self.linked = linked
        self.content = content
        self.choice = choice
    }
    var name: String { choice["Provider"] as? String ?? "" }
    var scene: Scene? {
        guard name == provider, let data = choice["Configuration"] as? Data,
              let id = (try? plist(data))?["assetID"] as? String else { return nil }
        return Scene(rawValue:id)
    }
    var managed: Bool { name == "default" || scene != nil }
    mutating func select(_ scene: Scene, at date: Date) throws -> Dict {
        choice["Provider"] = provider
        choice["Configuration"] = try packed(["assetID":scene.rawValue])
        choice["Files"] = [String]()
        content["Choices"] = [choice]
        linked["Content"] = content
        linked["LastSet"] = date
        linked["LastUse"] = date
        root["Linked"] = linked
        return root
    }
}
func validateLayout(_ index: Dict) throws {
    for key in ["Spaces","Displays"] {
        try require((index[key] as? Dict)?.isEmpty == true,"保留各桌面或显示器的独立设置。请先在墙纸中打开“在所有空间中显示”。")
    }
    for key in roots {
        let e = try Entry(index[key])
        try require(e.managed, "已保留你新选的墙纸。请在“系统设置 → 墙纸”中选回「金门海峡日落」或「金门海峡夜晚」再同步。")
    }
}

@discardableResult
func runTool(_ path:String, _ args:[String]) throws -> Int32 {
    let p = Process()
    p.executableURL = URL(fileURLWithPath:path)
    p.arguments = args
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try p.run()
    p.waitUntilExit()
    return p.terminationStatus
}
func reloadWallpaper() throws {
    // This is the current user's Apple wallpaper service only. launchd relaunches it.
    let result = try runTool("/usr/bin/killall",["-u",NSUserName(),"-TERM","WallpaperAgent"])
    if result != 0 {
        let started = try runTool("/bin/launchctl",["kickstart",domain + "/com.apple.wallpaper.agent"])
        try require(started == 0, "系统未能重新载入航拍墙纸。")
    }
}
func commit(_ newData: Data, replacing oldData: Data) throws {
    _ = try plist(newData)
    let current = try Data(contentsOf:indexURL)
    try require(oldData == current,"墙纸正在更改，请稍后再同步。")
    if oldData == newData { return }
    try newData.write(to:indexURL, options:.atomic)
    do { try reloadWallpaper() }
    catch {
        if (try? Data(contentsOf:indexURL)) == newData { try oldData.write(to:indexURL, options:.atomic) }
        throw error
    }
}

@discardableResult
func apply(_ scene: Scene, reason:String) throws -> Bool {
    let fd = open(original.path, O_RDONLY | O_NOFOLLOW)
    guard fd >= 0 else { throw Problem("找不到原始备份，暂不更改墙纸。") }
    defer { close(fd) }
    try require(flock(fd, LOCK_EX | LOCK_NB) == 0,"正在同步，请稍后再试。")
    _ = try plist(Data(contentsOf:original))
    let raw = try Data(contentsOf:indexURL)
    var index = try plist(raw)
    try validateLayout(index)
    let fields = try roots.map { try Entry(index[$0]) }
    if fields.allSatisfy({ $0.scene == scene }) { return false }
    try validateCatalog([scene])
    let date = Date()
    for (key, entry) in zip(roots,fields) {
        var modified = entry
        index[key] = try modified.select(scene,at:date)
    }
    try commit(packed(index), replacing:raw)
    report("\(reason) → \(scene.title)")
    return true
}
