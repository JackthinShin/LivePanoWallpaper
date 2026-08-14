import AppKit
import ImageIO

/// 「选择壁纸」图库窗口（标准对话框交互）：
/// 可滚动的网格卡片 → 点击选中高亮预览 → 底部「确认/取消」，确认才应用并关闭。
/// 每次打开都重新扫描图库目录，新增壁纸立即可见。
final class GalleryWindowController: NSWindowController {

    private let galleryDir: URL
    private let onPreview: (URL) -> Void
    private let onConfirm: (URL) -> Void
    private let onCancel: () -> Void
    private var galleryImages: [URL] = []
    private var cards: [CardView] = []
    private var selectedIndex: Int? {
        didSet { updateSelection() }
    }
    private var confirmButton: NSButton!

    // 布局常量
    private let cardW: CGFloat = 224
    private let cardH: CGFloat = 150
    private let spacing: CGFloat = 14
    private let edge: CGFloat = 18
    private let maxCols = 3
    private let maxGridH: CGFloat = 460     // 网格区最大高，超出滚动
    private let barH: CGFloat = 52          // 底部按钮条高

    init(galleryDir: URL,
         onPreview: @escaping (URL) -> Void,
         onConfirm: @escaping (URL) -> Void,
         onCancel: @escaping () -> Void) {
        self.galleryDir = galleryDir
        self.onPreview = onPreview
        self.onConfirm = onConfirm
        self.onCancel = onCancel
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 760, height: 400),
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

        // ---- 网格（多行，可滚动）----
        let cols = min(maxCols, images.count)
        let outer = NSStackView()
        outer.orientation = .vertical
        outer.spacing = spacing
        outer.alignment = .centerX                   // 每行居中（末行不满不拉伸）
        outer.edgeInsets = NSEdgeInsets(top: edge, left: edge, bottom: edge, right: edge)

        cards = []
        for start in stride(from: 0, to: images.count, by: cols) {
            let rowStack = NSStackView()
            rowStack.orientation = .horizontal
            rowStack.spacing = spacing
            rowStack.distribution = .gravityAreas    // 卡片保持固定尺寸，不被拉伸
            for i in start..<min(start + cols, images.count) {
                let card = makeCard(for: images[i], index: i)
                cards.append(card)
                rowStack.addArrangedSubview(card)
            }
            outer.addArrangedSubview(rowStack)
        }

        let scroll = NSScrollView()
        scroll.documentView = outer
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false
        outer.translatesAutoresizingMaskIntoConstraints = false

        // ---- 底部按钮条 ----
        let cancelBtn = NSButton(title: "取消", target: self, action: #selector(cancel(_:)))
        cancelBtn.bezelStyle = .rounded
        let confirmBtn = NSButton(title: "确认", target: self, action: #selector(confirm(_:)))
        confirmBtn.bezelStyle = .rounded
        confirmBtn.keyEquivalent = "\r"                   // 回车=确认
        confirmBtn.isEnabled = false
        self.confirmButton = confirmBtn
        let bar = NSStackView(views: [cancelBtn, confirmBtn])
        bar.orientation = .horizontal
        bar.spacing = 10
        bar.edgeInsets = NSEdgeInsets(top: 10, left: edge, bottom: 12, right: edge)

        // ---- 容器布局：上网格 + 下按钮条 ----
        let container = NSView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        bar.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(scroll)
        container.addSubview(bar)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: container.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bar.topAnchor.constraint(equalTo: scroll.bottomAnchor),
            bar.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            // 网格文档：宽度铺满滚动区、顶部对齐，高度随内容 → 垂直滚动
            outer.topAnchor.constraint(equalTo: scroll.contentView.topAnchor),
            outer.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor),
            outer.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor),
        ])

        window.contentView = container
        let rows = Int(ceil(Double(images.count) / Double(cols)))
        let gridH = CGFloat(rows) * cardH + CGFloat(rows - 1) * spacing + 2 * edge
        let winW = CGFloat(cols) * 240 + CGFloat(cols - 1) * spacing + 2 * edge
        let winH = min(gridH, maxGridH) + barH
        window.setContentSize(NSSize(width: max(winW, 560), height: winH))
    }

    private func makeCard(for url: URL, index: Int) -> CardView {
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

        let card = CardView(index: index)
        card.toolTip = url.lastPathComponent
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        NSLayoutConstraint.activate([
            card.heightAnchor.constraint(equalToConstant: cardH),
            card.widthAnchor.constraint(equalToConstant: cardW),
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
        return NSImage(cgImage: cg, size: NSSize(width: 210, height: 105))
    }

    // MARK: - 选中 & 确认/取消

    private func updateSelection() {
        for (i, card) in cards.enumerated() {
            card.isSelected = (i == selectedIndex)
        }
        confirmButton.isEnabled = selectedIndex != nil
    }

    @objc private func cardClicked(_ g: NSClickGestureRecognizer) {
        guard let card = g.view as? CardView, card.index < galleryImages.count else { return }
        selectedIndex = card.index
        onPreview(galleryImages[card.index])   // 点击即预览：桌面立即切换该壁纸
    }

    @objc private func confirm(_ sender: Any?) {
        guard let i = selectedIndex, i < galleryImages.count else { return }
        onConfirm(galleryImages[i])
        window?.close()
    }

    @objc private func cancel(_ sender: Any?) {
        onCancel()   // 取消：恢复预览前的壁纸
        window?.close()
    }
}

/// 带 hover 高亮 + 选中态的卡片视图。
private final class CardView: NSView {
    let index: Int
    var isSelected = false {
        didSet { refreshAppearance() }
    }
    private var isHovered = false

    init(index: Int) {
        self.index = index
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 8
        layer?.borderWidth = 1
        refreshAppearance()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func refreshAppearance() {
        guard let layer else { return }
        if isSelected {
            layer.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.15).cgColor
            layer.borderColor = NSColor.controlAccentColor.cgColor
            layer.borderWidth = 2
        } else {
            layer.backgroundColor = isHovered
                ? NSColor.controlAccentColor.withAlphaComponent(0.08).cgColor
                : NSColor.clear.cgColor
            layer.borderColor = NSColor.separatorColor.cgColor
            layer.borderWidth = 1
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds,
                                       options: [.activeInKeyWindow, .mouseEnteredAndExited],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { isHovered = true; refreshAppearance() }
    override func mouseExited(with event: NSEvent) { isHovered = false; refreshAppearance() }
}
