import Foundation

public struct HTMLGalleryExportResult: Sendable {
    public let indexURL: URL
    public let thumbsDirectoryURL: URL
    public let exportedCount: Int

    public init(indexURL: URL, thumbsDirectoryURL: URL, exportedCount: Int) {
        self.indexURL = indexURL
        self.thumbsDirectoryURL = thumbsDirectoryURL
        self.exportedCount = exportedCount
    }
}

public enum HTMLGalleryExporter {
    public static func export(
        items: [MediaLibraryItem],
        to outputDirectory: URL,
        title: String = "Optimize Gallery",
        thumbnailCache: ThumbnailCache? = nil
    ) async throws -> HTMLGalleryExportResult {
        let fm = FileManager.default
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let thumbsDir = outputDirectory.appendingPathComponent("thumbs", isDirectory: true)
        try fm.createDirectory(at: thumbsDir, withIntermediateDirectories: true)

        let cache = thumbnailCache ?? ThumbnailCache()
        var cardsHTML: [String] = []
        cardsHTML.reserveCapacity(items.count)

        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .medium
        dateFormatter.timeStyle = .short

        let byteFormatter = ByteCountFormatter()
        byteFormatter.allowedUnits = [.useKB, .useMB, .useGB]
        byteFormatter.countStyle = .file

        var exportedCount = 0

        for (idx, item) in items.enumerated() {
            try Task.checkCancellation()

            let thumbFileName = "\(idx)_\(item.id.prefix(12)).jpg"
            let destThumbURL = thumbsDir.appendingPathComponent(thumbFileName)

            if let cachedThumb = await cache.thumbnail(for: item),
               fm.fileExists(atPath: cachedThumb.path) {
                if fm.fileExists(atPath: destThumbURL.path) {
                    try fm.removeItem(at: destThumbURL)
                }
                try fm.copyItem(at: cachedThumb, to: destThumbURL)
            }

            let escapedName = escapeHTML(item.url.lastPathComponent)
            let escapedDate = escapeHTML(dateFormatter.string(from: item.captureDate))
            let escapedSize = escapeHTML(byteFormatter.string(fromByteCount: item.fileSize))
            let resolutionText = item.pixelSize.map { "\($0.width)×\($0.height)" } ?? "—"
            let kindLabel = item.kind == .photo ? "Фото" : "Видео"
            let hasThumb = fm.fileExists(atPath: destThumbURL.path)
            let thumbSrc = hasThumb ? "thumbs/\(escapeHTML(thumbFileName))" : ""

            let mediaTag: String
            if hasThumb {
                mediaTag = "<img loading=\"lazy\" src=\"\(thumbSrc)\" alt=\"\(escapedName)\">"
            } else {
                mediaTag = "<div class=\"placeholder\">\(kindLabel)</div>"
            }

            let card = """
            <article class="card" data-name="\(escapedName)">
              <div class="thumb">\(mediaTag)</div>
              <div class="meta">
                <div class="name" title="\(escapedName)">\(escapedName)</div>
                <div class="sub">\(escapedDate) • \(resolutionText) • \(escapedSize)</div>
              </div>
            </article>
            """
            cardsHTML.append(card)
            exportedCount += 1
        }

        let html = buildHTMLDocument(
            title: escapeHTML(title),
            count: exportedCount,
            cardsBody: cardsHTML.joined(separator: "\n")
        )

        let indexURL = outputDirectory.appendingPathComponent("index.html")
        try html.write(to: indexURL, atomically: true, encoding: .utf8)

        return HTMLGalleryExportResult(
            indexURL: indexURL,
            thumbsDirectoryURL: thumbsDir,
            exportedCount: exportedCount
        )
    }

    public static func escapeHTML(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static func buildHTMLDocument(title: String, count: Int, cardsBody: String) -> String {
        """
        <!doctype html>
        <html lang="ru">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>\(title)</title>
        <style>
          :root { color-scheme: light dark; --bg: #f5f5f7; --card: #ffffff; --text: #1d1d1f; --muted: #6e6e73; --border: rgba(0,0,0,0.08); }
          @media (prefers-color-scheme: dark) {
            :root { --bg: #1c1c1e; --card: #2c2c2e; --text: #f5f5f7; --muted: #aeaeb2; --border: rgba(255,255,255,0.12); }
          }
          * { box-sizing: border-box; }
          body { margin: 0; font-family: -apple-system, BlinkMacSystemFont, sans-serif; background: var(--bg); color: var(--text); }
          header { padding: 20px 24px; border-bottom: 1px solid var(--border); display: flex; justify-content: space-between; align-items: baseline; }
          h1 { margin: 0; font-size: 20px; }
          .count { color: var(--muted); font-size: 13px; }
          .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(200px, 1fr)); gap: 14px; padding: 20px 24px; }
          .card { background: var(--card); border: 1px solid var(--border); border-radius: 10px; overflow: hidden; }
          .thumb { aspect-ratio: 4 / 3; background: rgba(128,128,128,0.12); display: flex; align-items: center; justify-content: center; }
          .thumb img { width: 100%; height: 100%; object-fit: cover; display: block; }
          .placeholder { color: var(--muted); font-size: 13px; }
          .meta { padding: 10px 12px; }
          .name { font-size: 13px; font-weight: 600; white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
          .sub { font-size: 11px; color: var(--muted); margin-top: 4px; }
        </style>
        </head>
        <body>
        <header>
          <h1>\(title)</h1>
          <span class="count">Файлов: \(count)</span>
        </header>
        <main class="grid">
        \(cardsBody)
        </main>
        </body>
        </html>
        """
    }
}
