import AppKit

@main
final class Watcher: NSObject {
    static let instance = Watcher()
    var timer: Timer?
    var observation: NSKeyValueObservation?
    var asleep = false
    var locked = false
    var inactive = false
    var screensaver = false

    func schedule(_ reason:String, delay:TimeInterval = 0.8, retries:Int = 1) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval:delay,repeats:false) { [weak self] _ in
            guard let self, !self.locked, !self.asleep, !self.inactive, !self.screensaver else { return }
            let session = CGSessionCopyCurrentDictionary() as? Dict
            guard session?["CGSSessionScreenIsLocked"] as? Bool != true,
                  session?["kCGSSessionOnConsoleKey"] as? Bool != false else { return }
            do { try apply(.preferred, reason:reason) }
            catch {
                if retries > 0 { self.schedule(reason,delay:5,retries:0) }
                else { report(error.localizedDescription) }
            }
        }
    }

    @objc func changed(_ note: Notification) { schedule("外观变化") }
    @objc func unlock(_ note: Notification) { locked = false; schedule("解锁",delay:3) }
    @objc func lock(_ note: Notification) { locked = true }
    @objc func screenSaverStart(_ note: Notification) { screensaver = true }
    @objc func screenSaverEnd(_ note: Notification) { screensaver = false; schedule("屏保结束",delay:3) }
    @objc func awake(_ note: Notification) { asleep = false; schedule("唤醒",delay:3) }
    @objc func sleep(_ note: Notification) { asleep = true }
    @objc func active(_ note: Notification) { inactive = false; schedule("返回桌面",delay:3) }
    @objc func away(_ note: Notification) { inactive = true }

    func start() {
        let dc = DistributedNotificationCenter.default()
        let watchers:[(String,Selector)] = [
            ("AppleInterfaceThemeChangedNotification",#selector(changed(_:))),
            ("com.apple.screenIsLocked",#selector(lock(_:))),
            ("com.apple.screenIsUnlocked",#selector(unlock(_:))),
            ("com.apple.screensaver.didstart",#selector(screenSaverStart(_:))),
            ("com.apple.screensaver.didstop",#selector(screenSaverEnd(_:)))
        ]
        for (key,selector) in watchers {
            dc.addObserver(self,selector:selector,name:.init(key),object:nil,suspensionBehavior:.deliverImmediately)
        }
        let nc = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didWakeNotification,NSWorkspace.screensDidWakeNotification] {
            nc.addObserver(self,selector:#selector(awake(_:)),name:event,object:nil)
        }
        for event in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification] {
            nc.addObserver(self,selector:#selector(sleep(_:)),name:event,object:nil)
        }
        nc.addObserver(self,selector:#selector(active(_:)),name:NSWorkspace.sessionDidBecomeActiveNotification,object:nil)
        nc.addObserver(self,selector:#selector(away(_:)),name:NSWorkspace.sessionDidResignActiveNotification,object:nil)
        observation = NSApplication.shared.observe(\.effectiveAppearance, options:[.new]) { [weak self] _,_ in
            DispatchQueue.main.async { self?.schedule("外观变化") }
        }
        report("已开始跟随系统外观")
        schedule("启动",delay:1.5)
    }
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        instance.start()
        app.run()
    }
}
