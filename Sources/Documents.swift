import Foundation

enum Documents {
    static let extensions = ["md", "markdown", "mdown", "mkd"]
    static let images = [
        "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif",
        "webp": "image/webp", "svg": "image/svg+xml", "avif": "image/avif",
        "bmp": "image/bmp", "ico": "image/x-icon", "tiff": "image/tiff"
    ]

    static func isMarkdown(_ url: URL) -> Bool {
        extensions.contains(url.pathExtension.lowercased())
    }

    static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    }

    static func entries(_ folder: URL) throws -> [[String: Any]] {
        let urls = try FileManager.default.contentsOfDirectory(at: folder,
            includingPropertiesForKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles])
        return urls.compactMap { url -> (URL, Bool)? in
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
            let directory = values?.isDirectory == true
            if directory {
                guard values?.isPackage != true, values?.isSymbolicLink != true else { return nil }
            } else if !isMarkdown(url) { return nil }
            return (url, directory)
        }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 }
            return lhs.0.lastPathComponent.localizedStandardCompare(rhs.0.lastPathComponent) == .orderedAscending
        }.map { ["name": $0.0.lastPathComponent, "path": $0.0.path, "folder": $0.1] }
    }

    // Decode the URL path after splitting off its fragment, so %23 can be part of a filename.
    static func reference(_ raw: String, from file: URL) -> (URL, String?)? {
        guard let parts = URLComponents(string: raw), parts.scheme == nil, parts.host == nil else { return nil }
        let path = parts.path
        let target: URL
        if path.isEmpty { target = file }
        else if path.hasPrefix("/") { target = URL(fileURLWithPath: path) }
        else { target = file.deletingLastPathComponent().appendingPathComponent(path) }
        return (target.standardizedFileURL, parts.fragment)
    }
}
