import SwiftUI
import AppKit

final class Delegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = Model()
    var window: NSWindow!
    var item: NSStatusItem!
    let toggle = NSMenuItem(title: "暂停应用混音", action: #selector(switchMix), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        let main = NSMenu()
        let appMenu = NSMenu()
        main.addItem(withTitle: "DuoMix", action: nil, keyEquivalent: "").submenu = appMenu
        appMenu.addItem(withTitle: "显示调音台", action: #selector(show), keyEquivalent: "1").target = self
        appMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 DuoMix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        NSApp.mainMenu = main

        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "打开调音台", action: #selector(show), keyEquivalent: "").target = self
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 DuoMix", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "slider.vertical.3", accessibilityDescription: "调音台")
        item.menu = menu

        window = NSWindow(contentViewController: NSHostingController(rootView: Panel(model: model)))
        window.styleMask = [.closable, .titled, .resizable, .miniaturizable]
        window.title = "DuoMix"
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 492, height: 710))
        window.center()
        show()
        model.start()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        toggle.title = model.enabled ? "暂停应用混音" : "继续应用混音"
    }
    @objc func switchMix() { model.toggle() }
    @objc func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        show()
        return true
    }
    func applicationWillTerminate(_ notification: Notification) { model.stop() }
}
let app = NSApplication.shared
let delegate = Delegate()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
