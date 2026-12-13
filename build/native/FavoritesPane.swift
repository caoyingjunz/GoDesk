import AppKit

// 收藏设备：本地保存常用设备 ID，点击卡片即可打开主控台并连接。
final class FavoritesPane: NSViewController {
    let state: AppState
    private var listStack: NSStackView!
    private var emptyView: FavoriteEmptyView!
    private var popover: NSPopover?
    private var gestureIndex: [ObjectIdentifier: Int] = [:]

    private var favorites: [String] {
        UserDefaults.standard.stringArray(forKey: "favorites") ?? []
    }

    private func saveFavorites(_ ids: [String]) {
        UserDefaults.standard.set(ids, forKey: "favorites")
        reload()
    }

    init(state: AppState) {
        self.state = state
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        view = NSView()
        view.wantsLayer = true
        view.layer?.backgroundColor = Theme.bg.cgColor
        build()
    }

    private func build() {
        let addButton = NSButton(title: "添加收藏设备", target: self, action: #selector(showAddPopover(_:)))
        addButton.bezelStyle = .rounded
        addButton.attributedTitle = NSAttributedString(string: "添加收藏设备", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: Theme.text,
        ])
        addButton.wantsLayer = true
        addButton.layer?.backgroundColor = NSColor.white.cgColor
        addButton.layer?.borderColor = Theme.border.cgColor
        addButton.layer?.borderWidth = 1
        addButton.layer?.cornerRadius = 6
        addButton.widthAnchor.constraint(equalToConstant: 110).isActive = true
        addButton.heightAnchor.constraint(equalToConstant: 30).isActive = true

        let headerRow = hstack([spacer(), addButton])
        view.addSubview(headerRow)

        let content = NSView()
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)

        emptyView = FavoriteEmptyView()
        emptyView.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(emptyView)
        let emptyText = Theme.label("暂无收藏", size: 13, color: Theme.subtext)
        emptyText.alignment = .center
        emptyView.addSubview(emptyText)

        listStack = NSStackView()
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 12
        listStack.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(listStack)

        NSLayoutConstraint.activate([
            headerRow.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            headerRow.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            headerRow.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            content.topAnchor.constraint(equalTo: headerRow.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            emptyView.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            emptyView.centerYAnchor.constraint(equalTo: content.centerYAnchor, constant: -10),
            emptyView.widthAnchor.constraint(equalToConstant: 200),
            emptyView.heightAnchor.constraint(equalToConstant: 170),
            emptyText.centerXAnchor.constraint(equalTo: emptyView.centerXAnchor),
            emptyText.topAnchor.constraint(equalTo: emptyView.topAnchor, constant: 136),
            listStack.topAnchor.constraint(equalTo: content.topAnchor, constant: 20),
            listStack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 40),
            listStack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -40),
        ])

        reload()
    }

    private func reload() {
        let ids = favorites
        emptyView.isHidden = !ids.isEmpty
        listStack.isHidden = ids.isEmpty

        listStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, id) in ids.enumerated() {
            let card = favoriteCard(id: id, index: index)
            listStack.addArrangedSubview(card)
            NSLayoutConstraint.activate([
                card.leadingAnchor.constraint(equalTo: listStack.leadingAnchor),
                card.trailingAnchor.constraint(equalTo: listStack.trailingAnchor),
            ])
        }
    }

    private func favoriteCard(id: String, index: Int) -> NSView {
        let card = Theme.surfaceCard()
        let click = NSClickGestureRecognizer(target: self, action: #selector(connectCard(_:)))
        gestureIndex[ObjectIdentifier(click)] = index
        card.addGestureRecognizer(click)

        let icon = NSImageView(image: tintedBookmark())
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 22),
            icon.heightAnchor.constraint(equalToConstant: 22),
        ])

        let caption = Theme.label("设备 ID", size: 11, color: Theme.subtext)
        let value = Theme.label(id, size: 18, bold: true, mono: true)
        let info = vstack([caption, value], spacing: 4)
        info.alignment = .leading

        let connectButton = NSButton(title: "连接", target: self, action: #selector(connectFavorite(_:)))
        connectButton.bezelStyle = .rounded
        connectButton.attributedTitle = NSAttributedString(string: "连接", attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium),
            .foregroundColor: NSColor.white,
        ])
        connectButton.bezelColor = Theme.accent
        connectButton.tag = index
        connectButton.widthAnchor.constraint(equalToConstant: 68).isActive = true

        let removeButton = NSButton(title: "移除", target: self, action: #selector(removeFavorite(_:)))
        removeButton.bezelStyle = .rounded
        removeButton.isBordered = false
        removeButton.font = NSFont.systemFont(ofSize: 12)
        removeButton.contentTintColor = Theme.subtext
        removeButton.tag = index

        let row = hstack([icon, info, spacer(), connectButton, removeButton], spacing: 12)
        row.alignment = .centerY
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 14),
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -16),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -14),
        ])
        return card
    }

    private func tintedBookmark() -> NSImage {
        let image = NSImage(systemSymbolName: "bookmark.fill", accessibilityDescription: nil) ?? NSImage()
        let tinted = image.copy() as! NSImage
        tinted.isTemplate = false
        tinted.lockFocus()
        Theme.accent.set()
        NSRect(origin: .zero, size: image.size).fill(using: .sourceIn)
        tinted.unlockFocus()
        return tinted
    }

    // MARK: - 交互

    @objc private func showAddPopover(_ sender: NSButton) {
        let addVC = AddFavoriteViewController()
        let pop = NSPopover()
        pop.contentViewController = addVC
        pop.behavior = .transient
        addVC.onAdd = { [weak self] id in
            self?.addFavorite(id)
            pop.performClose(nil)
        }
        addVC.onCancel = {
            pop.performClose(nil)
        }
        pop.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        self.popover = pop
    }

    private func addFavorite(_ rawID: String) {
        let id = rawID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        var ids = favorites
        if !ids.contains(id) {
            ids.append(id)
            saveFavorites(ids)
        }
    }

    @objc private func connectFavorite(_ sender: NSButton) {
        let ids = favorites
        guard sender.tag < ids.count else { return }
        connect(to: ids[sender.tag])
    }

    @objc private func connectCard(_ gesture: NSClickGestureRecognizer) {
        guard let index = gestureIndex[ObjectIdentifier(gesture)], index < favorites.count else { return }
        connect(to: favorites[index])
    }

    private func connect(to id: String) {
        NotificationCenter.default.post(name: .godeskConnectTarget, object: id)
    }

    @objc private func removeFavorite(_ sender: NSButton) {
        var ids = favorites
        guard sender.tag < ids.count else { return }
        ids.remove(at: sender.tag)
        saveFavorites(ids)
    }
}

// 空状态插画：蓝色开封邮件盒 + 白色纸飞机。
final class FavoriteEmptyView: NSView {
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let scale = min(bounds.width / 180, bounds.height / 160)
        ctx.saveGState()
        ctx.translateBy(x: (bounds.width - 180 * scale) / 2, y: (bounds.height - 160 * scale) / 2)
        ctx.scaleBy(x: scale, y: scale)

        let lightBlue = NSColor(red: 0.55, green: 0.78, blue: 0.98, alpha: 1)
        let blue = NSColor(red: 0.30, green: 0.64, blue: 0.96, alpha: 1)
        let deepBlue = NSColor(red: 0.16, green: 0.48, blue: 0.86, alpha: 1)

        // 后盖与左右翻盖
        func polygon(_ points: [NSPoint], _ color: NSColor) {
            let path = NSBezierPath()
            path.move(to: points[0])
            for p in points.dropFirst() { path.line(to: p) }
            path.close()
            color.setFill()
            path.fill()
        }
        polygon([NSPoint(x: 36, y: 96), NSPoint(x: 84, y: 128), NSPoint(x: 90, y: 96), NSPoint(x: 44, y: 66)], lightBlue)
        polygon([NSPoint(x: 90, y: 128), NSPoint(x: 148, y: 92), NSPoint(x: 132, y: 64), NSPoint(x: 90, y: 96)], lightBlue.withAlphaComponent(0.85))

        // 盒身
        let bodyRect = NSRect(x: 38, y: 32, width: 108, height: 68)
        let body = NSBezierPath(roundedRect: bodyRect, xRadius: 8, yRadius: 8)
        NSGraphicsContext.saveGraphicsState()
        body.setClip()
        NSGradient(colors: [blue, deepBlue])?.draw(in: bodyRect, angle: 70)
        NSGraphicsContext.restoreGraphicsState()
        blue.setStroke()
        body.lineWidth = 1
        body.stroke()

        // 白色纸飞机
        let plane = NSBezierPath()
        plane.move(to: NSPoint(x: 58, y: 68))
        plane.line(to: NSPoint(x: 126, y: 84))
        plane.line(to: NSPoint(x: 98, y: 66))
        plane.line(to: NSPoint(x: 112, y: 42))
        plane.line(to: NSPoint(x: 86, y: 62))
        plane.close()
        NSColor.white.setFill()
        plane.fill()

        // 飞机折线
        let fold = NSBezierPath()
        fold.move(to: NSPoint(x: 86, y: 62))
        fold.line(to: NSPoint(x: 126, y: 84))
        fold.line(to: NSPoint(x: 98, y: 66))
        NSColor(red: 0.78, green: 0.89, blue: 0.98, alpha: 1).setStroke()
        fold.lineWidth = 1.2
        fold.stroke()

        ctx.restoreGState()
    }
}

// 添加收藏设备弹窗内容。
final class AddFavoriteViewController: NSViewController {
    var onAdd: ((String) -> Void)?
    var onCancel: (() -> Void)?
    private var field: NSTextField!

    override func loadView() {
        view = NSView()
        view.frame = NSRect(x: 0, y: 0, width: 300, height: 150)
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.white.cgColor
        build()
    }

    private func build() {
        let title = Theme.label("添加收藏设备", size: 14, bold: true)
        let hint = Theme.label("输入常用设备的 ID，便于快速连接。", size: 11, color: Theme.subtext)

        field = NSTextField(string: "")
        field.placeholderString = "请输入设备 ID"
        field.font = NSFont.systemFont(ofSize: 13)
        field.bezelStyle = .roundedBezel
        field.widthAnchor.constraint(equalToConstant: 260).isActive = true
        field.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let cancelButton = NSButton(title: "取消", target: self, action: #selector(cancelAdd))
        cancelButton.bezelStyle = .rounded
        cancelButton.font = NSFont.systemFont(ofSize: 12)

        let addButton = NSButton(title: "添加", target: self, action: #selector(confirmAdd))
        addButton.bezelStyle = .rounded
        addButton.bezelColor = Theme.accent
        addButton.contentTintColor = .white
        addButton.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        addButton.keyEquivalent = "\r"

        let buttons = hstack([spacer(), cancelButton, addButton], spacing: 8)
        let stack = vstack([title, hint, field, buttons], spacing: 10)
        stack.alignment = .leading
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            buttons.trailingAnchor.constraint(equalTo: stack.trailingAnchor),
        ])
    }

    @objc private func confirmAdd() {
        let id = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        onAdd?(id)
    }

    @objc private func cancelAdd() {
        onCancel?()
    }
}
