import AppKit
import WebKit

struct TestFailure: Error, CustomStringConvertible { let description: String }

@MainActor
final class Integration {
    let reader: ReaderWindow
    let pasteboard: NSPasteboard
    let project: URL
    let app: ReaderApp
    init(bundle: URL, project: URL) {
        self.project = project
        let root = bundle.appendingPathComponent("Contents/Resources")
        app = ReaderApp(root: root)
        pasteboard = NSPasteboard.withUniqueName()
        reader = ReaderWindow(app: app, root: root, clipboard: pasteboard)
        app.windows.append(reader)
        reader.window.orderFront(nil)
    }
    func js(_ expression: String) async throws -> Any? {
        try await reader.web.evaluateJavaScript(expression, in: nil, contentWorld: .page)
    }
    func wait(_ name: String, _ expression: String) async throws {
        for _ in 0..<150 {
            if (try? await js(expression)) as? Bool == true { print("PASS " + name); return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        let body = try? await js("document.body?.innerText.slice(0,650)")
        throw TestFailure(description: name + " — " + String(describing: body))
    }
    func run() async throws {
        let fm = FileManager.default
        let a = project.appendingPathComponent("甲 文件夹"), b = project.appendingPathComponent("乙 文件夹")
        for (folder, width) in [(a, 37), (b, 61)] {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            let svg = "<svg xmlns='http://www.w3.org/2000/svg' width='\(width)' height='20'><rect width='100%' height='100%' fill='green'/></svg>"
            try svg.write(to: folder.appendingPathComponent("配 图.svg"), atomically: true, encoding: .utf8)
        }
        let name = "同名 笔记.md", first = a.appendingPathComponent(name), second = b.appendingPathComponent(name)
        let code = "const value = '<中文>';\n"
        let tick = String(repeating: "`", count: 3)
        let markdown = """
        # 项目手记

        [下一篇](<../乙 文件夹/同名 笔记.md#目标>)

        ![配图](<配 图.svg>)

        查**找词**，另一个查找词。

        - [x] 已完成

        \(tick)js
        \(code)\(tick)

        | 列 | 数字 |
        |---|---|
        | \(String(repeating: "宽", count: 140)) | 42 |

        \(tick)
        \(String(repeating: "long ", count: 180))
        \(tick)

        ## 重复标题

        \(String(repeating: "段落示例。\n\n", count: 80))

        ## 重复标题

        ![缺失图](lost.png)
        """
        try markdown.write(to: first, atomically: true, encoding: .utf8)
        let next = "# 第二篇\n\n![图](<配 图.svg>)\n\n## 目标\n\n" + String(repeating: "第二篇正文。\n\n", count: 50)
        try next.write(to: second, atomically: true, encoding: .utf8)
        let before = try [first, second].map { try Data(contentsOf: $0) }
        let drag = NSPasteboard.withUniqueName()
        defer { drag.releaseGlobally() }
        drag.writeObjects([project as NSURL])
        guard reader.web.openDroppedFiles(from: drag) else { throw TestFailure(description: "拖放未接受文件夹 URL") }
        try await wait("打开文件夹并显示两个子目录", "document.querySelectorAll('#tree .row').length === 2")
        _ = try await js("Array.from(document.querySelectorAll('#tree .row')).find(b=>b.title.endsWith('甲 文件夹')).click()")
        try await wait("按需展开子目录", "!!document.querySelector('#tree [data-path]')")
        _ = try await js("document.querySelector('#tree [data-path]').click()")
        try await wait("从文件树打开非默认路径的笔记和相对图片", "document.querySelector('article img')?.naturalWidth === 37")
        try await wait("任务列表、代码高亮、缺图降级", "document.querySelector('.task input')?.disabled && !!document.querySelector('.hljs-keyword') && document.querySelector('.missing')?.textContent.includes('缺失图')")
        try await wait("代码和宽表格独立滚动", "['.tablebox','pre:nth-of-type(1)'].every(s=>Array.from(document.querySelectorAll(s)).some(e=>e.scrollWidth>e.clientWidth)) && viewport.scrollWidth === viewport.clientWidth")
        _ = try await js("outlineTab.click(); headings.lastElementChild.click()")
        try await wait("重复标题的大纲定位", "!!document.getElementById('重复标题-1') && viewport.scrollTop>1000 && !outline.hidden")
        _ = try await js("search.click(); query.value='查找词';query.dispatchEvent(new Event('input'))")
        try await wait("跨行内强调的中文查找", "count.value==='1 / 2' && document.querySelectorAll('mark.active').length===2")
        _ = try await js("document.getElementById('next').click()")
        try await wait("下一个匹配", "count.value==='2 / 2'")
        _ = try await js("document.getElementById('prev').click()")
        try await wait("上一个匹配", "count.value==='1 / 2'")
        _ = try await js("closeFind.click(); document.querySelector('.codebar button').click()")
        try await wait("复制反馈", "document.querySelector('.codebar button').textContent==='已复制'")
        guard pasteboard.string(forType: .string) == code else { throw TestFailure(description: "代码剪贴板内容不一致") }
        _ = try await js("viewport.scrollTop=477;document.querySelector('article a').click()")
        try await wait("跨目录链接选择另一篇同名文件和图片", "document.querySelector('article img')?.naturalWidth === 61 && document.querySelector('article h1')?.textContent==='第二篇' && viewport.scrollTop>0")
        _ = try await js("back.click()")
        try await wait("返回恢复原文位置", "document.querySelector('article img')?.naturalWidth===37 && Math.abs(viewport.scrollTop-477)<2")
        for (appearance, expected) in [(NSAppearance.Name.darkAqua, "dark"), (.aqua, "light")] {
            reader.window.appearance = NSAppearance(named: appearance)
            try await wait("系统外观 " + expected, "matchMedia('(prefers-color-scheme: \(expected))').matches")
        }
        guard try [first, second].map({ try Data(contentsOf: $0) }) == before else { throw TestFailure(description: "输入文件已改变") }
        print("PASS 两份原文件逐字节保持一致")
        reader.open(project.appendingPathComponent("已经移动.md"))
        try await wait("缺失文件提示路径并提供重新选择", "!failure.hidden && failedPath.textContent.endsWith('已经移动.md') && !!retry")
        reader.open(first)
        try await wait("打开可读文件后恢复", "failure.hidden && !article.hidden && document.querySelector('article img')?.naturalWidth===37")
        pasteboard.releaseGlobally()
        reader.window.close()
    }
}

@main
struct Run {
    @MainActor static func main() {
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let project = FileManager.default.temporaryDirectory.appendingPathComponent("AnotherT-" + UUID().uuidString)
        Task { @MainActor in
            do {
                let url = URL(fileURLWithPath: CommandLine.arguments[1])
                guard let bundle = Bundle(url: url),
                      bundle.bundleIdentifier == "local.anothertypora.reader",
                      bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String == "AnotherT",
                      let executable = bundle.executableURL, executable.lastPathComponent == "AnotherT",
                      FileManager.default.isExecutableFile(atPath: executable.path)
                else { throw TestFailure(description: "安装包的应用身份、显示名或可执行文件不正确") }
                print("PASS 安装包保留应用身份并使用新名称")
                let suite = Integration(bundle: url, project: project)
                try await suite.run()
                try FileManager.default.removeItem(at: project)
                exit(0)
            } catch {
                fputs("FAIL \(error)\n", stderr)
                try? FileManager.default.removeItem(at: project)
                exit(1)
            }
        }
        application.run()
    }
}
