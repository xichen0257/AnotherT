import AppKit
import WebKit

final class DocumentWebView: WKWebView {
    var openFiles: (([URL]) -> Void)?

    private func hasFiles(_ sender: NSDraggingInfo) -> Bool {
        sender.draggingPasteboard.availableType(from: [.fileURL]) != nil
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasFiles(sender) ? .copy : super.draggingEntered(sender)
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        hasFiles(sender) ? .copy : super.draggingUpdated(sender)
    }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hasFiles(sender) || super.prepareForDragOperation(sender)
    }
    func openDroppedFiles(from board: NSPasteboard) -> Bool {
        guard let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              !urls.isEmpty, let openFiles else { return false }
        openFiles(urls)
        return true
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        hasFiles(sender) ? openDroppedFiles(from: sender.draggingPasteboard) : super.performDragOperation(sender)
    }
}

final class ReaderWindow: NSObject, WKScriptMessageHandler, WKNavigationDelegate, NSWindowDelegate {
    let window: NSWindow
    let web: DocumentWebView
    let resources: ReaderResources
    weak var app: ReaderApp?
    private var ready = false
    private var pending: URL?
    private var folder: URL?
    private(set) var file: URL?
    private var history: [(URL, Double)] = []
    private let clipboard: NSPasteboard
    var isEmpty: Bool { file == nil && folder == nil && pending == nil }

    init(app: ReaderApp, root: URL, clipboard: NSPasteboard = .general) {
        self.clipboard = clipboard
        self.app = app
        resources = ReaderResources(root: root)
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.setURLSchemeHandler(resources, forURLScheme: "reader")
        web = DocumentWebView(frame: .zero, configuration: config)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1030, height: 730),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        window.title = "AnotherTypora"
        window.minSize = NSSize(width: 610, height: 400)
        window.isReleasedWhenClosed = false
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("ReaderWindow")
        window.delegate = self
        web.navigationDelegate = self
        web.registerForDraggedTypes([.fileURL])
        web.openFiles = { [weak self] urls in
            guard let self else { return }
            self.app?.open(urls, preferred: self)
        }
        config.userContentController.add(self, name: "reader")
        web.load(URLRequest(url: URL(string: "reader://app/index.html")!))
    }

    func open(_ url: URL) {
        guard ready else { pending = url; return }
        if Documents.isDirectory(url) { openFolder(url.standardizedFileURL) }
        else { show(url.standardizedFileURL) }
    }

    func command(_ name: String) {
        send("command", ["name": name])
    }

    private func send(_ event: String, _ payload: [String: Any] = [:]) {
        web.callAsyncJavaScript("window.reader.receive(event, payload)", arguments: ["event": event, "payload": payload],
                                in: nil, in: .page) { result in
            if case .failure(let error) = result { NSLog("Reader UI: %@", error.localizedDescription) }
        }
    }

    private func openFolder(_ url: URL) {
        folder = url
        history.removeAll()
        file = nil
        resources.document = nil
        resources.generation = UUID().uuidString
        window.title = url.lastPathComponent
        window.representedURL = url
        do {
            let entries = try Documents.entries(url)
            send("folder", ["name": url.lastPathComponent, "path": url.path, "entries": entries, "id": resources.generation])
            let documents = entries.filter { $0["folder"] as? Bool == false }
            let first = documents.first { row in
                ((row["name"] as? String ?? "") as NSString).deletingPathExtension.lowercased() == "readme"
            } ?? documents.first
            if let path = first?["path"] as? String { show(URL(fileURLWithPath: path)) }
        } catch {
            send("folder", ["name": url.lastPathComponent, "path": url.path, "entries": [], "id": resources.generation])
            send("error", ["id": resources.generation, "path": url.path, "message": error.localizedDescription, "back": false])
        }
    }

    private func show(_ url: URL, scroll: Double = 0, anchor: String? = nil) {
        file = url
        resources.document = url
        resources.generation = UUID().uuidString
        window.title = url.lastPathComponent
        window.representedURL = url
        var data: [String: Any] = ["id": resources.generation, "name": url.lastPathComponent, "path": url.path,
                                  "scroll": scroll, "anchor": anchor ?? "", "back": !history.isEmpty]
        do {
            guard Documents.isMarkdown(url) else { throw NSError(domain: "Reader", code: 1,
                userInfo: [NSLocalizedDescriptionKey: "请选择 Markdown 文件（.md 或 .markdown）。"]) }
            var encoding = String.Encoding.utf8
            data["source"] = try String(contentsOf: url, usedEncoding: &encoding)
            send("document", data)
        } catch {
            data["message"] = error.localizedDescription
            send("error", data)
        }
    }

    private func navigate(_ target: URL, scroll: Double, anchor: String? = nil) {
        if let file { history.append((file, scroll)) }
        show(target, anchor: anchor)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.host == "app",
              let data = message.body as? [String: Any], let action = data["action"] as? String else { return }
        if action == "ready" {
            ready = true
            if let pending { self.pending = nil; open(pending) }
            if let restore = recovery { recovery = nil; show(restore) }
            return
        }
        switch action {
        case "pickFile", "pickFolder": app?.pick(folder: action == "pickFolder", owner: self)
        case "entries", "select":
            guard let folder, data["root"] as? String == folder.path, let path = data["path"] as? String else { return }
            let target = URL(fileURLWithPath: path).standardizedFileURL
            guard target.path.hasPrefix(folder.path == "/" ? "/" : folder.path + "/") else { return }
            if action == "entries" {
                do { send("entries", ["root": folder.path, "path": path, "entries": try Documents.entries(target)]) }
                catch { send("entries", ["root": folder.path, "path": path, "error": error.localizedDescription]) }
            } else if Documents.isMarkdown(target), target != file, data["id"] as? String == resources.generation {
                navigate(target, scroll: data["scroll"] as? Double ?? 0)
            }
        default:
            guard let file, data["id"] as? String == resources.generation else { return }
            let scroll = data["scroll"] as? Double ?? 0
            switch action {
            case "back":
                if let (url, y) = history.popLast() { show(url, scroll: y) }
            case "reload": show(file, scroll: scroll)
            case "link":
                guard let raw = data["href"] as? String else { return }
                if let (target, anchor) = Documents.reference(raw, from: file), Documents.isMarkdown(target) {
                    navigate(target, scroll: scroll, anchor: anchor)
                } else if let url = URL(string: raw), ["https", "http", "mailto"].contains(url.scheme?.lowercased() ?? "") {
                    NSWorkspace.shared.open(url)
                }
            case "copy":
                guard let text = data["text"] as? String else { return }
                clipboard.clearContents()
                if clipboard.setString(text, forType: .string) { send("copied", ["id": resources.generation, "index": data["index"] ?? -1]) }
            default: break
            }
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let localShell = action.request.url?.absoluteString == "reader://app/index.html"
        decisionHandler(localShell && action.targetFrame?.isMainFrame == true ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        ready = false
        recovery = folder == nil ? nil : file
        pending = folder ?? file
        webView.reload()
    }
    private var recovery: URL?

    func windowWillClose(_ notification: Notification) {
        web.configuration.userContentController.removeScriptMessageHandler(forName: "reader")
        app?.closed(self)
    }
}
