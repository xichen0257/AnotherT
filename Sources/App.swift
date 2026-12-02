import AppKit
import UniformTypeIdentifiers

final class ReaderApp: NSObject, NSApplicationDelegate {
    var windows: [ReaderWindow] = []
    let resourceRoot: URL
    init(root: URL) { resourceRoot = root }

    var current: ReaderWindow? { windows.first { $0.window.isKeyWindow } ?? windows.last }

    func applicationWillFinishLaunching(_ notification: Notification) { installMenus() }
    func applicationDidFinishLaunching(_ notification: Notification) {
        if windows.isEmpty { _ = createWindow() }
        NSApp.activate(ignoringOtherApps: true)
    }
    func application(_ application: NSApplication, open urls: [URL]) { open(urls) }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { _ = createWindow() }
        return true
    }
    func createWindow() -> ReaderWindow {
        let reader = ReaderWindow(app: self, root: resourceRoot)
        if let last = current?.window { reader.window.cascadeTopLeft(from: NSPoint(x: last.frame.minX, y: last.frame.maxY)) }
        windows.append(reader)
        reader.window.makeKeyAndOrderFront(nil)
        return reader
    }
    func open(_ urls: [URL], preferred: ReaderWindow? = nil) {
        for (index, url) in urls.enumerated() {
            let reuse = index == 0 ? preferred ?? current : nil
            let reader = reuse?.isEmpty == true ? reuse! : createWindow()
            reader.open(url)
            reader.window.makeKeyAndOrderFront(nil)
        }
    }
    func closed(_ reader: ReaderWindow) { windows.removeAll { $0 === reader } }
    func pick(folder: Bool, owner: ReaderWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = !folder
        panel.canChooseDirectories = folder
        panel.allowsMultipleSelection = !folder
        panel.prompt = folder ? "打开文件夹" : "打开"
        if !folder { panel.allowedContentTypes = Documents.extensions.compactMap { UTType(filenameExtension: $0) } }
        if let owner {
            panel.beginSheetModal(for: owner.window) { result in
                if result == .OK { self.open(panel.urls, preferred: owner) }
            }
        } else if panel.runModal() == .OK { open(panel.urls) }
    }
    @objc func pickFile() { pick(folder: false, owner: current) }
    @objc func pickFolder() { pick(folder: true, owner: current) }
    @objc func performCommand(_ sender: NSMenuItem) { if let command = sender.representedObject as? String { current?.command(command) } }

    private func installMenus() {
        let bar = NSMenu()
        func menu(_ title: String) -> NSMenu {
            let item = NSMenuItem()
            bar.addItem(item)
            item.submenu = NSMenu(title: title)
            return item.submenu!
        }
        func item(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String,
                  _ target: AnyObject? = nil, _ flags: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            entry.target = target
            entry.keyEquivalentModifierMask = flags
            return entry
        }
        let appMenu = menu("AnotherTypora")
        _ = item(appMenu, "关于 AnotherTypora", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "")
        appMenu.addItem(.separator())
        _ = item(appMenu, "隐藏 AnotherTypora", #selector(NSApplication.hide(_:)), "h")
        _ = item(appMenu, "退出 AnotherTypora", #selector(NSApplication.terminate(_:)), "q")
        let fileMenu = menu("文件")
        _ = item(fileMenu, "打开文档…", #selector(pickFile), "o", self)
        _ = item(fileMenu, "打开文件夹…", #selector(pickFolder), "o", self, [.command, .shift])
        _ = item(fileMenu, "关闭窗口", #selector(NSWindow.performClose(_:)), "w")
        let edit = menu("编辑")
        for (label, selector, key) in [("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"), ("全选", "selectAll:", "a")] {
            _ = item(edit, label, Selector(selector), key)
        }
        let view = menu("阅读")
        for (label, key, name, flags) in [
            ("查找…", "f", "find", NSEvent.ModifierFlags.command), ("下一个匹配", "g", "next", .command),
            ("上一个匹配", "g", "previous", [.command, .shift]), ("返回上一篇", "[", "back", .command),
            ("重新读取", "r", "reload", .command), ("显示或隐藏侧栏", "s", "sidebar", [.command, .option])
        ] { item(view, label, #selector(performCommand(_:)), key, self, flags).representedObject = name }
        let windowMenu = menu("窗口")
        _ = item(windowMenu, "最小化", #selector(NSWindow.performMiniaturize(_:)), "m")
        _ = item(windowMenu, "缩放", #selector(NSWindow.performZoom(_:)), "")
        NSApp.windowsMenu = windowMenu
        NSApp.mainMenu = bar
    }
}
