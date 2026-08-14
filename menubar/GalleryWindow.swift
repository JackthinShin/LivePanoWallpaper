import AppKit
import ImageIO

/// 「选择壁纸」图库窗口：网格卡片（圆角缩略图 + 居中文件名），hover 高亮，点击即选。
/// 用 NSStackView 精确控制间距（四边等距、卡片间距一致），替代 NSGridView 的自动排布。
final class GalleryWindowController: NSWindowController {

    private let galleryDir: URL
    private let onSelect: (URL) -> Void
    private var galleryImages: [URL] = []

    // 布局常量
    private let thumbW: CGFloat = 200      // 缩略图宽（2:1 全景）
    private let thumbH: CGFloat = 100
    private let cardW: CGFloat = 224       // 卡片 = 缩略图 + 四周 padding
    private let cardH: CGFloat = 154
    private let spacing: CGFloat = 14      // 卡片间距（行/列一致）
    private let edge: CGFloat = 20         // 窗口边缘 padding（四周一致）
    private let maxCols = 3

    init(galleryDir: URL, onSelect: @escaping (URL) -> Void) {
        self.galleryDir = galleryDir
        self.onSelect = onSelect
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 380),
                            styleMask: [.titled, .closable],
                            backing: .buffered, defer: false)
        panel.title = "选择壁纸"
        panel.isFloatingPanel = false
        super.init(window: panel)
        buildContent()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func buildContent() {
        guard let window = window else { return }
        let images = scanGallery()
        galleryImages = images

        if images.isEmpty {
            let label = NSTextField(wrappingLabelWithString: "图库为空。\n把 2:1 等距柱状全景图（jpg）放进：\n\(galleryDir.path)")
            label.font = .systemFont(ofSize: 13)
            label.alignment = .center
            label.textColor = .secondaryLabelColor
            window.contentView = label
            return
        }

        let cols = min(maxCols, images.count)
        // 每行一个 horizontal stack，多行塞进 vertical stack
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.spacing = spacing
        outer.edgeInsets = NSEdgeInsets(top: edge, left: edge, bottom: edge, right: edge)

        for start in stride(from: 0, to: images.count, by: cols) {
            let rowStack = NSStackView()
            rowStack.orientation = .horizontal
            rowStack.spacing = spacing
            for i in start..<min(start + cols, images.count) {
                rowStack.addArrangedSubview(card(for: images[i], index: i))
            }
            outer.addArrangedSubview(rowStack)
        }

        let rows = Int(ceil(Double(images.count) / Double(cols)))
        let contentW = CGFloat(cols) * cardW + CGFloat(cols - 1) * spacing + 2 * edge
        let contentH = CGFloat(rows) * cardH + CGFloat(rows - 1) * spacing + 2 * edge
        window.setContentSize(NSSize(width: contentW, height: min(contentH, 540)))

        // 直接让 stack 作为窗口内容视图：填满内容区，edgeInsets 保证四周等距对称
        outer.alignment = .centerX
        outer.translatesAutoresizingMaskIntoConstraints = false
        window.contentView = outer
    }

    private func card(for url: URL, index: Int) -> NSView {
        // 缩略图（圆角）
        let thumb = NSImageView()
        thumb.image = thumbnail(for: url)
        thumb.imageScaling = .scaleProportionallyUpOrDown
        thumb.wantsLayer = true
        thumb.layer?.cornerRadius = 6
        thumb.layer?.masksToBounds = true

        // 文件名（居中、次要色、截断）
        let name = NSTextField(labelWithString: url.deletingPathExtension().lastPathComponent)
        name.font = .systemFont(ofSize: 11)
        name.textColor = .secondaryLabelColor
        name.alignment = .center
        name.lineBreakMode = .byTruncatingTail

        let inner = NSStackView(views: [thumb, name])
        inner.orientation = .vertical
        inner.spacing = 7
        inner.alignment = .centerX

        // 卡片容器：圆角 + 边框 + hover 高亮
        let card = CardView()
        card.wantsLayer = true
        card.layer?.cornerRadius = 8
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor.separatorColor.cgColor
        card.toolTip = url.lastPathComponent
        card.identifier = NSUserInterfaceItemIdentifier("card_\(index)")

        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            card.widthAnchor.constraint(equalToConstant: cardW),
            card.heightAnchor.constraint(equalToConstant: cardH),
            inner.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            inner.centerYAnchor.constraint(equalTo: card.centerYAnchor),
        ])

        let click = NSClickGestureRecognizer(target: self, action: #selector(cardClicked(_:)))
        card.addGestureRecognizer(click)
        return card
    }

    private func scanGallery() -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: galleryDir, includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]) else { return [] }
        return items
            .filter { ["jpg", "jpeg"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    /// 用 ImageIO 降采样生成缩略图（避免加载 8K 原图），按 2:1 显示尺寸。
    private func thumbnail(for url: URL) -> NSImage {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                  kCGImageSourceThumbnailMaxPixelSize: NSNumber(value: 500),
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceShouldCacheImmediately: true,
              ] as CFDictionary) else {
            return NSImage(systemSymbolName: "photo", accessibilityDescription: nil) ?? NSImage()
        }
        return NSImage(cgImage: cg, size: NSSize(width: thumbW, height: thumbH))
    }

    @objc private func cardClicked(_ g: NSClickGestureRecognizer) {
        guard let raw = g.view?.identifier?.rawValue, raw.hasPrefix("card_"),
              let idx = Int(raw.dropFirst(5)), idx >= 0, idx < galleryImages.count else { return }
        onSelect(galleryImages[idx])
        window?.close()
    }
}

/// 带 hover 高亮的卡片视图。
private final class CardView: NSView {
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.activeInKeyWindow, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) {
        layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.12).cgColor
    }
    override func mouseExited(with event: NSEvent) {
        layer?.backgroundColor = NSColor.clear.cgColor
    }
}
