import AppKit
import WebKit

// Only the bundled UI, and image references belonging to the visible document, have a route.
final class ReaderResources: NSObject, WKURLSchemeHandler {
    let root: URL
    var document: URL?
    var generation = UUID().uuidString
    init(root: URL) { self.root = root }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        do {
            guard let url = task.request.url else { throw URLError(.badURL) }
            let file: URL
            let type: String
            if url.host == "app" {
                let types = ["html": "text/html", "js": "text/javascript", "css": "text/css"]
                guard let mime = types[url.pathExtension],
                      ["index.html", "reader.js", "reader.css", "vendor/markdown-it.min.js",
                       "vendor/highlight.min.js", "vendor/github.min.css", "vendor/github-dark.min.css"].contains(String(url.path.dropFirst()))
                else { throw URLError(.fileDoesNotExist) }
                file = root.appendingPathComponent(String(url.path.dropFirst()))
                type = mime
            } else {
                guard url.host == "image", url.path == "/" + generation, let document,
                      let raw = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "src" })?.value,
                      let (image, _) = Documents.reference(raw, from: document),
                      let mime = Documents.images[image.pathExtension.lowercased()] else { throw URLError(.badURL) }
                file = image
                type = mime
            }
            let data = try Data(contentsOf: file, options: [.mappedIfSafe])
            task.didReceive(URLResponse(url: url, mimeType: type, expectedContentLength: data.count, textEncodingName: nil))
            task.didReceive(data)
            task.didFinish()
        } catch { task.didFailWithError(error) }
    }
    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
