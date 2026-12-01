//
//  popup.swift
//  Kit
//
//  Created by Serhiy Mytrovtsiy on 11/04/2020.
//  Using Swift 5.0.
//  Running on macOS 10.15.
//
//  Copyright © 2020 Serhiy Mytrovtsiy. All rights reserved.
//

import Cocoa

public final class PopupCache<T> {
    public var value: T?
    public var initialized: Bool = false
    
    public init() {}
    
    public func apply(_ value: T, visible: Bool, render: (T) -> Void) {
        self.value = value
        if visible || !self.initialized {
            render(value)
            self.initialized = true
        }
    }
    
    public func replay(render: (T) -> Void) {
        if let v = self.value { render(v) }
    }
}

public protocol Popup_p: NSView {
    var keyboardShortcut: [UInt16] { get }
    var showsStandardHeader: Bool { get }
    var sizeCallback: ((NSSize) -> Void)? { get set }
    
    func settings() -> NSView?
    
    func appear()
    func disappear()
    func setKeyboardShortcut(_ binding: [UInt16])
}

public extension Popup_p {
    var showsStandardHeader: Bool { true }
}

open class PopupWrapper: NSStackView, Popup_p {
    public var title: String
    public var contentLoaded: Bool = false
    open var showsStandardHeader: Bool { true }
    public var keyboardShortcut: [UInt16] = []
    open var sizeCallback: ((NSSize) -> Void)? = nil
    
    public init(_ typ: ModuleType, frame: NSRect) {
        self.title = typ.stringValue
        self.keyboardShortcut = Store.shared.array(key: "\(typ.stringValue)_popup_keyboardShortcut", defaultValue: []) as? [UInt16] ?? []
        
        super.init(frame: frame)
    }
    
    required public init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // build popup content before measuring the window
    public final func prepareForDisplay() {
        guard !self.contentLoaded else { return }
        self.contentLoaded = true
        self.loadContent()
        self.layoutSubtreeIfNeeded()
        self.appear()
        self.sizeCallback?(self.frame.size)
    }
    
    // release popup controls while keeping cached readings
    public final func releaseContent() {
        guard self.contentLoaded else { return }
        self.contentLoaded = false
        self.arrangedSubviews.forEach { self.removeArrangedSubview($0) }
        self.subviews.forEach { $0.removeFromSuperview() }
        self.unloadContent()
    }
    
    public final func reloadContent() {
        guard self.contentLoaded else { return }
        let height = self.frame.height
        self.arrangedSubviews.forEach { self.removeArrangedSubview($0) }
        self.subviews.forEach { $0.removeFromSuperview() }
        self.unloadContent()
        self.loadContent()
        self.layoutSubtreeIfNeeded()
        self.appear()
        self.resizeToFitContent()
        if self.frame.height == height {
            self.needsLayout = true
            self.needsDisplay = true
        }
    }

    open func loadContent() {}
    open func unloadContent() {}
    
    open func settings() -> NSView? { return nil }
    open func appear() {}
    open func disappear() {}
    
    open func setKeyboardShortcut(_ binding: [UInt16]) {
        self.keyboardShortcut = binding
        Store.shared.set(key: "\(self.title)_popup_keyboardShortcut", value: binding)
    }
    
    public func resizeToFitContent() {
        let translatesAutoresizingMask = self.translatesAutoresizingMaskIntoConstraints
        self.translatesAutoresizingMaskIntoConstraints = false
        let h = self.fittingSize.height
        let resized = self.frame.size.height != h
        if resized {
            self.setFrameSize(NSSize(width: self.frame.width, height: h))
        }
        self.translatesAutoresizingMaskIntoConstraints = translatesAutoresizingMask
        if resized {
            self.sizeCallback?(self.frame.size)
        }
    }
    
    public func addSection(_ view: NSView, at index: Int? = nil) {
        self.insertArrangedSubview(view, at: index ?? self.arrangedSubviews.count)
        view.widthAnchor.constraint(equalTo: self.widthAnchor).isActive = true
    }
    
    public func apply<T>(
        _ value: T, to cache: PopupCache<T>, accepting: @escaping () -> Bool = { true }, render: @escaping (T) -> Void
    ) {
        DispatchQueue.main.async {
            guard accepting() else { return }
            if !self.contentLoaded {
                cache.value = value
                return
            }
            cache.apply(value, visible: self.window?.isVisible ?? false, render: render)
        }
    }
    
    public func replay<T>(_ cache: PopupCache<T>, render: (T) -> Void) {
        cache.replay(render: render)
    }
}

public class PopupWindow: NSPanel, NSWindowDelegate {
    private let viewController: PopupViewController
    internal var locked: Bool = false {
        didSet {
            self.viewController.setCloseButton(self.locked)
        }
    }
    internal var openedBy: widget_t? = nil
    
    public init(title: String, module: ModuleType, view: Popup_p?, visibilityCallback: @escaping (_ state: Bool) -> Void) {
        self.viewController = PopupViewController(module: module)
        self.viewController.setup(title: title, view: view)
        
        super.init(
            contentRect: NSRect(
                x: 0,
                y: 0,
                width: self.viewController.view.frame.width,
                height: self.viewController.view.frame.height
            ),
            styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        
        self.viewController.visibilityCallback = { [weak self] state in
            if !state {
                self?.locked = false
            }
            visibilityCallback(state)
        }
        
        self.title = title
        self.titleVisibility = .hidden
        self.contentViewController = self.viewController
        self.titlebarAppearsTransparent = true
        self.animationBehavior = .none
        self.hidesOnDeactivate = false
        self.collectionBehavior = .moveToActiveSpace
        self.backgroundColor = .clear
        self.hasShadow = true
        self.setIsVisible(false)
        self.delegate = self
        self.isMovableByWindowBackground = view?.showsStandardHeader == false
    }
    
    public func show(at origin: NSPoint) {
        self.setFrameOrigin(origin)
        self.locked = false
        self.orderFrontRegardless()
        self.makeKey()
        self.makeFirstResponder(nil)
    }
    
    public func windowWillMove(_ notification: Notification) {
        self.locked = true
    }
    
    public func windowDidResignKey(_ notification: Notification) {
        self.dismissIfUnlocked()
    }
    
    public func dismissIfUnlocked() {
        guard !self.locked else { return }
        
        self.setIsVisible(false)
    }
}

internal class PopupViewController: NSViewController {
    fileprivate var visibilityCallback: (_ state: Bool) -> Void = {_ in }
    private var popup: PopupView
    
    public init(module: ModuleType) {
        self.popup = PopupView(frame: NSRect(
            x: 0,
            y: 0,
            width: Constants.Popup.width + (Constants.Popup.margins * 2),
            height: Constants.Popup.height+Constants.Popup.headerHeight
        ), module: module)
        super.init(nibName: nil, bundle: nil)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func loadView() {
        self.view = self.popup
    }
    
    override func viewWillAppear() {
        super.viewWillAppear()
        
        self.popup.appear()
        self.visibilityCallback(true)
        NotificationCenter.default.post(name: .popupVisibilityChanged, object: nil, userInfo: ["state": true])
    }
    
    override func viewWillDisappear() {
        super.viewWillDisappear()
        
        self.popup.disappear()
        self.visibilityCallback(false)
        NotificationCenter.default.post(name: .popupVisibilityChanged, object: nil, userInfo: ["state": false])
    }
    
    fileprivate func setup(title: String, view: Popup_p?) {
        self.title = title
        self.popup.setTitle(title)
        self.popup.setView(view)
    }
    
    fileprivate func setCloseButton(_ state: Bool) {
        self.popup.setCloseButton(state)
    }
}

internal class PopupView: NSView {
    private var view: Popup_p? = nil
    
    private var foreground: NSVisualEffectView
    private var background: NSView
    
    private let header: HeaderView
    private let body: NSScrollView
    private let closeButton = PopupButton(toolTip: localizedString("Close"), icon: "xmark.circle.fill")
    private var showsStandardHeader: Bool { self.view?.showsStandardHeader ?? true }
    private var headerHeight: CGFloat { self.showsStandardHeader ? Constants.Popup.headerHeight : 0 }
    
    override var intrinsicContentSize: CGSize {
        return CGSize(width: self.frame.width, height: self.frame.height)
    }
    private var windowHeight: CGFloat?
    private var containerHeight: CGFloat?
    
    init(frame: NSRect, module: ModuleType) {
        self.header = HeaderView(frame: NSRect(
            x: 0,
            y: frame.height - Constants.Popup.headerHeight,
            width: frame.width,
            height: Constants.Popup.headerHeight
        ), module: module)
        self.body = NSScrollView(frame: NSRect(
            x: Constants.Popup.margins,
            y: Constants.Popup.margins,
            width: frame.width - Constants.Popup.margins*2,
            height: frame.height - self.header.frame.height - Constants.Popup.margins*2
        ))
        self.windowHeight = NSScreen.main?.visibleFrame.height
        self.containerHeight = self.body.documentView?.frame.height
        
        self.foreground = NSVisualEffectView(frame: frame)
        self.foreground.material = .titlebar
        self.foreground.blendingMode = .behindWindow
        self.foreground.state = .active
        self.foreground.wantsLayer = true
        self.foreground.layer?.backgroundColor = NSColor.red.cgColor
        self.foreground.layer?.cornerRadius = 6
        
        self.background = NSView(frame: frame)
        self.background.wantsLayer = true
        self.foreground.addSubview(self.background)
        
        super.init(frame: frame)
        
        self.body.drawsBackground = false
        self.body.translatesAutoresizingMaskIntoConstraints = true
        self.body.borderType = .noBorder
        self.body.hasVerticalScroller = true
        self.body.hasHorizontalScroller = false
        self.body.autohidesScrollers = true
        self.body.horizontalScrollElasticity = .none
        
        self.addSubview(self.foreground, positioned: .below, relativeTo: .none)
        self.addSubview(self.header)
        self.addSubview(self.body)
        self.addSubview(self.closeButton)
        self.closeButton.isHidden = true
        self.closeButton.target = self
        self.closeButton.action = #selector(self.closePopup)
        NSLayoutConstraint.activate([
            self.closeButton.centerXAnchor.constraint(equalTo: self.centerXAnchor),
            self.closeButton.topAnchor.constraint(equalTo: self.topAnchor, constant: 10)
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override func updateLayer() {
        self.effectiveAppearance.performAsCurrentDrawingAppearance {
            self.background.layer?.backgroundColor = self.showsStandardHeader
                ? (self.isDarkMode ? .clear : NSColor.white.cgColor)
                : NSColor.windowBackgroundColor.withAlphaComponent(0.92).cgColor
        }
    }
    
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }

    fileprivate func setView(_ view: Popup_p?) {
        self.view = view
        self.header.isHidden = !self.showsStandardHeader
        self.body.automaticallyAdjustsContentInsets = self.showsStandardHeader
        if !self.showsStandardHeader {
            self.body.contentInsets = NSEdgeInsetsZero
            self.body.scrollerStyle = .overlay
        }
        self.foreground.layer?.cornerRadius = self.showsStandardHeader ? 6 : 12
        self.foreground.layer?.masksToBounds = !self.showsStandardHeader
        self.needsDisplay = true
        
        var isScrollVisible: Bool = false
        var size: NSSize = NSSize(
            width: (view?.frame.width ?? Constants.Popup.width) + (Constants.Popup.margins*2),
            height: (view?.frame.height ?? 0) + self.headerHeight + (Constants.Popup.margins*2)
        )
        
        self.windowHeight = NSScreen.main?.visibleFrame.height // for height recalculate when appear/disappear
        self.containerHeight = self.body.documentView?.frame.height // for scroll diff calculation
        if let screenHeight = NSScreen.main?.visibleFrame.height, size.height > screenHeight {
            size.height = screenHeight - Constants.Widget.height
            isScrollVisible = true
        }
        if let screenWidth = NSScreen.main?.visibleFrame.width, size.width > screenWidth {
            size.width = screenWidth
        }
        
        self.setFrameSize(size)
        self.foreground.setFrameSize(size)
        self.background.setFrameSize(size)
        self.resizeBody(size, scrollVisible: isScrollVisible)
        self.header.setFrameOrigin(NSPoint(x: 0, y: size.height - Constants.Popup.headerHeight))
        
        if let view = view {
            self.body.documentView = view
            view.sizeCallback = { [weak self] size in
                self?.recalculateHeight(size)
            }
        }
    }
    
    fileprivate func setTitle(_ newTitle: String) {
        self.header.setTitle(newTitle)
    }
    
    fileprivate func setCloseButton(_ state: Bool) {
        self.header.setCloseButton(state)
        self.closeButton.isHidden = self.showsStandardHeader || !state
    }

    @objc private func closePopup() {
        self.window?.setIsVisible(false)
    }
    
    internal func appear() {
        self.view?.appear()
        
        self.display()
        self.body.subviews.first?.display()
        
        if let screenHeight = NSScreen.main?.visibleFrame.height, let size = self.body.documentView?.frame.size {
            if screenHeight != self.windowHeight {
                self.recalculateHeight(size)
            }
        }
        
        if let documentView = self.body.documentView {
            documentView.scroll(NSPoint(x: 0, y: documentView.bounds.size.height))
        }
    }
    internal func disappear() {
        self.view?.disappear()
        (self.view as? PopupWrapper)?.releaseContent()
    }
    
    private func recalculateHeight(_ size: NSSize) {
        var isScrollVisible: Bool = false
        var windowSize: NSSize = NSSize(
            width: size.width + (Constants.Popup.margins*2),
            height: size.height + self.headerHeight + (Constants.Popup.margins*2)
        )
        let h0 = self.containerHeight ?? 0
        
        self.windowHeight = NSScreen.main?.visibleFrame.height // for height recalculate when appear/disappear
        self.containerHeight = self.body.documentView?.frame.height // for scroll diff calculation
        if let screenHeight = NSScreen.main?.visibleFrame.height, windowSize.height > screenHeight {
            windowSize.height = screenHeight - Constants.Widget.height
            isScrollVisible = true
        }
        if let screenWidth = NSScreen.main?.visibleFrame.width, windowSize.width > screenWidth {
            windowSize.width = screenWidth
        }
        
        self.window?.setContentSize(windowSize)
        self.foreground.setFrameSize(windowSize)
        self.background.setFrameSize(windowSize)
        self.resizeBody(windowSize, scrollVisible: isScrollVisible)
        self.header.setFrameOrigin(NSPoint(
            x: self.header.frame.origin.x,
            y: self.body.frame.height + (Constants.Popup.margins*2)
        ))
        
        if let documentView = self.body.documentView {
            let diff = h0 - (self.body.documentView?.frame.height ?? 0)
            documentView.scroll(NSPoint(
                x: 0,
                y: self.body.documentVisibleRect.origin.y - (diff < 0 ? diff : 0)
            ))
        }
    }
    
    private func resizeBody(_ windowSize: NSSize, scrollVisible: Bool) {
        self.body.hasVerticalScroller = self.showsStandardHeader || scrollVisible
        let offset: CGFloat = scrollVisible && self.showsStandardHeader ? 20 : 0
        let isRTL = self.body.userInterfaceLayoutDirection == .rightToLeft
        self.body.frame = NSRect(
            x: Constants.Popup.margins - (isRTL ? offset : 0),
            y: Constants.Popup.margins,
            width: windowSize.width - (Constants.Popup.margins*2) + offset,
            height: windowSize.height - self.headerHeight - (Constants.Popup.margins*2)
        )
    }
}

internal class HeaderView: NSStackView {
    private var titleView: NSTextField? = nil
    private var activityButton: NSButton?
    private var dragStart: NSEvent?
    
    private var title: String = ""
    private var isCloseAction: Bool = false
    private let activityMonitor: URL?
    private let calendar: URL?
    private var module: ModuleType
    
    init(frame: NSRect, module: ModuleType) {
        self.module = module
        self.activityMonitor = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor")
        self.calendar = URL(fileURLWithPath: "/System/Applications/Calendar.app")
        
        super.init(frame: CGRect(x: frame.origin.x, y: frame.origin.y, width: frame.width, height: frame.height))
        
        self.orientation = .horizontal
        self.distribution = .gravityAreas
        self.spacing = 0
        
        let activity = NSButtonWithPadding()
        activity.frame = CGRect(x: 0, y: 0, width: 24, height: self.frame.height)
        activity.horizontalPadding = activity.frame.height - 24
        activity.bezelStyle = .regularSquare
        activity.translatesAutoresizingMaskIntoConstraints = false
        activity.imageScaling = .scaleNone
        activity.contentTintColor = .lightGray
        activity.isBordered = false
        activity.target = self
        activity.focusRingType = .none
        self.activityButton = activity
        self.setupActionButton()
        
        let title = NSTextField(frame: NSRect(x: 0, y: 0, width: frame.width/2, height: 18))
        title.isEditable = false
        title.isSelectable = false
        title.isBezeled = false
        title.wantsLayer = true
        title.textColor = .textColor
        title.backgroundColor = .clear
        title.canDrawSubviewsIntoLayer = true
        title.alignment = .center
        title.font = NSFont.systemFont(ofSize: 16, weight: .regular)
        title.stringValue = ""
        self.titleView = title
        
        let settings = NSButtonWithPadding()
        settings.frame = CGRect(x: 0, y: 0, width: 24, height: self.frame.height)
        settings.horizontalPadding = activity.frame.height - 24
        settings.bezelStyle = .regularSquare
        settings.translatesAutoresizingMaskIntoConstraints = false
        settings.imageScaling = .scaleNone
        settings.image = iconFromSymbol(name: "command", scale: .large)
        settings.contentTintColor = .lightGray
        settings.isBordered = false
        settings.action = #selector(self.openSettings)
        settings.target = self
        settings.toolTip = localizedString("Open module")
        settings.focusRingType = .none
        
        self.addArrangedSubview(activity)
        self.addArrangedSubview(title)
        self.addArrangedSubview(settings)
        
        NSLayoutConstraint.activate([
            title.widthAnchor.constraint(
                equalToConstant: self.frame.width - activity.intrinsicContentSize.width - settings.intrinsicContentSize.width
            )
        ])
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    override var mouseDownCanMoveWindow: Bool { false }
    
    override func hitTest(_ point: NSPoint) -> NSView? {
        let view = super.hitTest(point)
        if let title = self.titleView, view === title {
            return self
        }
        return view
    }
    
    override func mouseDown(with event: NSEvent) {
        self.dragStart = event
    }
    
    override func mouseDragged(with event: NSEvent) {
        guard let start = self.dragStart, let popup = self.window as? PopupWindow else { return }
        self.dragStart = nil
        popup.locked = true
        popup.performDrag(with: start)
    }
    
    override func mouseUp(with event: NSEvent) {
        self.dragStart = nil
    }
    
    fileprivate func setTitle(_ newTitle: String) {
        self.title = newTitle
        self.titleView?.stringValue = localizedString(newTitle)
    }
    
    private func setupActionButton() {
        guard let button = self.activityButton else { return }
        
        if self.isCloseAction {
            button.action = #selector(self.closePopup)
            button.image = iconFromSymbol(name: "xmark.circle.fill", scale: .xlarge)
            button.toolTip = localizedString("Close")
            return
        }
        
        if self.module == .clock {
            button.action = #selector(self.openCalendar)
            button.image = iconFromSymbol(name: "calendar", scale: .large)
            button.toolTip = localizedString("Open Calendar")
            return
        } else if self.module == .remote {
            button.action = #selector(self.openSystemStats)
            button.image = iconFromSymbol(name: "globe", scale: .large)
            button.toolTip = localizedString("Open System Stats")
            return
        }
        
        button.action = #selector(self.openActivityMonitor)
        button.image = iconFromSymbol(name: "chart.bar.fill", scale: .medium)
        button.toolTip = localizedString("Open Activity Monitor")
    }
    
    @objc func openActivityMonitor() {
        guard let app = self.activityMonitor else { return }
        if let tab = self.module.activityMonitorTab {
            UserDefaults(suiteName: "com.apple.ActivityMonitor")?.set(tab, forKey: "SelectedTab")
        }
        (self.window as? PopupWindow)?.dismissIfUnlocked()
        NSWorkspace.shared.open([], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
    
    @objc func openCalendar() {
        guard let app = self.calendar else { return }
        (self.window as? PopupWindow)?.dismissIfUnlocked()
        NSWorkspace.shared.open([], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }
    
    @objc func openSystemStats() {
        guard let url = URL(string: "https://app.system-stats.com") else { return }
        (self.window as? PopupWindow)?.dismissIfUnlocked()
        NSWorkspace.shared.open(url)
    }
    
    @objc func openSettings() {
        (self.window as? PopupWindow)?.dismissIfUnlocked()
        NotificationCenter.default.post(name: .toggleSettings, object: nil, userInfo: ["module": self.title])
    }
    
    @objc private func closePopup() {
        self.window?.setIsVisible(false)
    }
    
    fileprivate func setCloseButton(_ state: Bool) {
        guard state != self.isCloseAction else { return }
        self.isCloseAction = state
        self.setupActionButton()
    }
}

public struct PopupSectionItem: Codable, Equatable {
    public let key: String
    public var enabled: Bool

    public init(key: String, enabled: Bool) {
        self.key = key
        self.enabled = enabled
    }
}

public struct PopupSectionDescriptor {
    public let key: String
    public let title: String
    public let defaultEnabled: Bool
    public let previewBuilder: () -> NSView

    public init(key: String, title: String, defaultEnabled: Bool = true, previewBuilder: @escaping () -> NSView) {
        self.key = key
        self.title = title
        self.defaultEnabled = defaultEnabled
        self.previewBuilder = previewBuilder
    }

    fileprivate var defaultItem: PopupSectionItem {
        PopupSectionItem(key: self.key, enabled: self.defaultEnabled)
    }
}

public enum PopupSectionLayout {
    public static func normalize(
        saved: [PopupSectionItem]?,
        defaults: [PopupSectionItem],
        legacyOverrides: [String: Bool] = [:]
    ) -> [PopupSectionItem] {
        let keys = Set(defaults.map(\.key))
        let initial = saved ?? defaults.map {
            PopupSectionItem(key: $0.key, enabled: legacyOverrides[$0.key] ?? $0.enabled)
        }
        var seen = Set<String>()
        var items = initial.filter { keys.contains($0.key) && seen.insert($0.key).inserted }
        let additions = defaults.filter { seen.insert($0.key).inserted }
        let insertionIndex = items.last?.key.hasSuffix("-launcher") == true ? items.count - 1 : items.count
        items.insert(contentsOf: additions, at: insertionIndex)

        if !items.contains(where: \.enabled) {
            let key = defaults.first(where: \.enabled)?.key
            if let index = items.firstIndex(where: { $0.key == key }) ?? items.indices.first {
                items[index].enabled = true
            }
        }
        return items
    }

    public static func encode(_ items: [PopupSectionItem]) -> [[String: Any]] {
        items.map { ["key": $0.key, "enabled": $0.enabled] }
    }

    public static func decode(_ values: [Any]) -> [PopupSectionItem] {
        values.compactMap {
            guard let entry = $0 as? [String: Any],
                  let key = entry["key"] as? String,
                  let enabled = entry["enabled"] as? Bool else { return nil }
            return PopupSectionItem(key: key, enabled: enabled)
        }
    }

    public static func toggling(_ items: [PopupSectionItem], key: String, enabled: Bool) -> [PopupSectionItem] {
        guard let index = items.firstIndex(where: { $0.key == key }),
              enabled || items.indices.contains(where: { $0 != index && items[$0].enabled }) else { return items }
        var result = items
        result[index].enabled = enabled
        return result
    }

    public static func moving(_ items: [PopupSectionItem], from: Int, to: Int) -> [PopupSectionItem] {
        guard items.indices.contains(from), items.indices.contains(to), from != to else { return items }
        var result = items
        let item = result.remove(at: from)
        result.insert(item, at: to)
        return result
    }

    public static func load(moduleKey: String, defaults: [PopupSectionDescriptor], store: Store = .shared) -> [PopupSectionItem] {
        let key = "\(moduleKey)_popup_sections"
        let saved = store.exist(key: key) ? self.decode(store.array(key: key, defaultValue: [])) : nil
        let overrides = saved == nil && moduleKey == ModuleType.CPU.stringValue ? [
            "cpu-load": store.bool(key: "CPU_popup_load", defaultValue: false),
            "cpu-uptime": store.bool(key: "CPU_popup_uptime", defaultValue: false)
        ] : [:]
        return self.normalize(saved: saved, defaults: defaults.map(\.defaultItem), legacyOverrides: overrides)
    }

    public static func save(_ items: [PopupSectionItem], moduleKey: String, store: Store = .shared) {
        store.set(key: "\(moduleKey)_popup_sections", value: self.encode(items))
    }

    @discardableResult
    public static func reset(moduleKey: String, defaults: [PopupSectionDescriptor], store: Store = .shared) -> [PopupSectionItem] {
        let items = self.normalize(saved: nil, defaults: defaults.map(\.defaultItem))
        self.save(items, moduleKey: moduleKey, store: store)
        return items
    }
}

public final class PopupSectionEditorView: NSStackView {
    private let moduleKey: String
    private let descriptors: [PopupSectionDescriptor]
    private let onChange: ([PopupSectionItem]) -> Void
    private let tray = PopupSectionEditorTray()
    private let canvas = NSStackView()
    private var items: [PopupSectionItem]
    private var cards: [PopupSectionEditorCard] = []
    private var cardWidths: [String: NSLayoutConstraint] = [:]

    public init(
        moduleKey: String, descriptors: [PopupSectionDescriptor], items: [PopupSectionItem],
        onChange: @escaping ([PopupSectionItem]) -> Void
    ) {
        self.moduleKey = moduleKey
        self.descriptors = descriptors
        self.items = items
        self.onChange = onChange
        super.init(frame: .zero)

        self.orientation = .vertical
        self.alignment = .centerX
        self.spacing = 9

        let heading = NSTextField(labelWithString: localizedString("Popup sections"))
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        let hint = NSTextField(labelWithString: localizedString("Toggle visibility or drag to reorder"))
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        let labels = NSStackView(views: [heading, hint])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 2
        let reset = NSButton(title: localizedString("Reset layout"), target: self, action: #selector(self.resetLayout))
        reset.controlSize = .small
        let header = NSStackView(views: [labels, NSView(), reset])
        header.alignment = .centerY
        self.addArrangedSubview(header)

        self.tray.addSubview(self.canvas)
        self.canvas.translatesAutoresizingMaskIntoConstraints = false
        self.canvas.orientation = .vertical
        self.canvas.alignment = .centerX
        self.canvas.spacing = 6
        self.canvas.wantsLayer = true
        self.addArrangedSubview(self.tray)
        NSLayoutConstraint.activate([
            header.widthAnchor.constraint(equalTo: self.widthAnchor),
            self.tray.widthAnchor.constraint(equalTo: self.widthAnchor),
            self.canvas.widthAnchor.constraint(equalToConstant: 316),
            self.canvas.centerXAnchor.constraint(equalTo: self.tray.centerXAnchor),
            self.canvas.topAnchor.constraint(equalTo: self.tray.topAnchor, constant: 9),
            self.canvas.bottomAnchor.constraint(equalTo: self.tray.bottomAnchor, constant: -9)
        ])

        for item in items {
            guard let descriptor = descriptors.first(where: { $0.key == item.key }) else { continue }
            let card = PopupSectionEditorCard(
                descriptor: descriptor,
                toggle: { [weak self] enabled in self?.toggle(item.key, enabled: enabled) },
                move: { [weak self] direction in self?.move(item.key, offset: direction) },
                drag: { [weak self] card, event in self?.drag(card, event: event) }
            )
            self.cards.append(card)
            self.insert(card, at: self.cards.count - 1)
        }
        self.refreshControls()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func insert(_ card: PopupSectionEditorCard, at index: Int) {
        self.canvas.insertArrangedSubview(card, at: index)
        let width = card.widthAnchor.constraint(equalTo: self.canvas.widthAnchor)
        width.isActive = true
        self.cardWidths[card.key] = width
    }

    private func reposition(_ card: PopupSectionEditorCard, from: Int, to: Int) {
        guard from != to else { return }
        self.cards.remove(at: from)
        self.cards.insert(card, at: to)
        self.cardWidths[card.key]?.isActive = false
        self.canvas.removeArrangedSubview(card)
        card.removeFromSuperview()
        self.insert(card, at: to)
        self.canvas.layoutSubtreeIfNeeded()
    }

    private func refreshControls() {
        let enabledCount = self.items.filter(\.enabled).count
        for (index, card) in self.cards.enumerated() {
            let enabled = self.items[index].enabled
            card.update(enabled: enabled, required: enabled && enabledCount == 1,
                        canMoveUp: index > 0, canMoveDown: index + 1 < self.cards.count)
        }
    }

    private func toggle(_ key: String, enabled: Bool) {
        let updated = PopupSectionLayout.toggling(self.items, key: key, enabled: enabled)
        if updated != self.items {
            self.items = updated
            self.persist()
        }
        self.refreshControls()
    }

    private func move(_ key: String, offset: Int) {
        guard let index = self.cards.firstIndex(where: { $0.key == key }) else { return }
        let next = index + offset
        let updated = PopupSectionLayout.moving(self.items, from: index, to: next)
        guard updated != self.items else { return }
        self.items = updated
        self.reposition(self.cards[index], from: index, to: next)
        self.refreshControls()
        self.persist()
    }

    @objc private func resetLayout() {
        self.items = PopupSectionLayout.reset(moduleKey: self.moduleKey, defaults: self.descriptors)
        for (index, item) in self.items.enumerated() {
            guard let previous = self.cards.firstIndex(where: { $0.key == item.key }) else { continue }
            self.reposition(self.cards[previous], from: previous, to: index)
        }
        self.refreshControls()
        self.notifyChange()
    }

    private func persist() {
        PopupSectionLayout.save(self.items, moduleKey: self.moduleKey)
        self.notifyChange()
    }

    private func notifyChange() {
        self.onChange(self.items)
        NotificationCenter.default.post(name: .popupSectionsChanged, object: self, userInfo: ["module": self.moduleKey])
    }

    private func drag(_ card: PopupSectionEditorCard, event: NSEvent) {
        guard let window = self.window, let layer = self.canvas.layer else { return }
        let start = self.canvas.convert(event.locationInWindow, from: nil).y
        let center = card.frame.midY
        let original = self.items
        var copy: ViewCopy?
        NSCursor.closedHand.push()
        defer { NSCursor.pop() }

        window.trackEvents(matching: [.leftMouseDragged, .leftMouseUp], timeout: 1e6, mode: .eventTracking) { event, stop in
            guard let event, event.type == .leftMouseDragged else {
                stop.pointee = true
                return
            }

            let displacement = self.canvas.convert(event.locationInWindow, from: nil).y - start
            if copy == nil {
                guard abs(displacement) > 3 else { return }
                let floating = ViewCopy(card)
                floating.zPosition = 10
                floating.transform = CATransform3DMakeScale(0.98, 0.98, 1)
                floating.cornerRadius = 9
                floating.shadowColor = NSColor.black.cgColor
                floating.shadowOpacity = 0.24
                floating.shadowOffset = CGSize(width: 0, height: -3)
                floating.shadowRadius = 7
                floating.shadowPath = CGPath(roundedRect: floating.bounds, cornerWidth: 9, cornerHeight: 9, transform: nil)
                layer.addSublayer(floating)
                card.alphaValue = 0.08
                copy = floating
            }

            _ = self.canvas.autoscroll(with: event)
            let y = center + self.canvas.convert(event.locationInWindow, from: nil).y - start
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            copy?.position.y = y
            CATransaction.commit()

            let ordered = self.cards.map { (card: $0, y: $0 === card ? y : $0.frame.midY) }
                .sorted { self.canvas.isFlipped ? $0.y < $1.y : $0.y > $1.y }
            guard let from = self.cards.firstIndex(of: card),
                  let to = ordered.firstIndex(where: { $0.card === card }), from != to else { return }
            self.items = PopupSectionLayout.moving(self.items, from: from, to: to)
            self.reposition(card, from: from, to: to)
        }

        copy?.removeFromSuperlayer()
        card.alphaValue = 1
        self.refreshControls()
        if self.items != original { self.persist() }
    }
}

private final class PopupSectionEditorTray: NSView {
    init() {
        super.init(frame: .zero)
        self.wantsLayer = true
        self.layer?.cornerRadius = 12
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var wantsUpdateLayer: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }

    override func updateLayer() {
        self.layer?.backgroundColor = self.isDarkMode
            ? NSColor.white.withAlphaComponent(0.045).cgColor
            : NSColor.black.withAlphaComponent(0.045).cgColor
    }
}

private final class PopupSectionDragHandle: NSImageView {
    override func resetCursorRects() {
        self.addCursorRect(self.bounds, cursor: .openHand)
    }
}

private final class PopupSectionEditorCard: NSStackView {
    let key: String
    private let titleField: NSTextField
    private let preview: NSView
    private let visibility = NSSwitch()
    private let up = NSButton()
    private let down = NSButton()
    private let toggle: (Bool) -> Void
    private let move: (Int) -> Void
    private let drag: (PopupSectionEditorCard, NSEvent) -> Void

    init(
        descriptor: PopupSectionDescriptor, toggle: @escaping (Bool) -> Void, move: @escaping (Int) -> Void,
        drag: @escaping (PopupSectionEditorCard, NSEvent) -> Void
    ) {
        self.key = descriptor.key
        self.titleField = NSTextField(labelWithString: descriptor.title)
        self.preview = descriptor.previewBuilder()
        self.toggle = toggle
        self.move = move
        self.drag = drag
        super.init(frame: .zero)

        self.orientation = .vertical
        self.alignment = .centerX
        self.spacing = 3
        self.edgeInsets = NSEdgeInsets(top: 4, left: 9, bottom: 5, right: 9)
        self.wantsLayer = true
        self.layer?.cornerRadius = 9
        self.layer?.borderWidth = 0.5

        self.visibility.controlSize = .mini
        self.visibility.target = self
        self.visibility.action = #selector(self.toggleVisibility)
        self.visibility.setAccessibilityLabel(descriptor.title)
        self.titleField.font = .systemFont(ofSize: 11, weight: .semibold)
        self.titleField.textColor = (SColor.summaryBlue.additional as? NSColor) ?? .systemBlue

        for (button, title, action) in [
            (self.up, "Move up", #selector(self.moveCardUp)),
            (self.down, "Move down", #selector(self.moveCardDown))
        ] {
            let label = localizedString(title)
            button.title = button === self.up ? "↑" : "↓"
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.bezelStyle = .recessed
            button.isBordered = false
            button.controlSize = .mini
            button.target = self
            button.action = action
            button.toolTip = label
            button.setAccessibilityLabel("\(label) · \(descriptor.title)")
            button.widthAnchor.constraint(equalToConstant: 23).isActive = true
        }

        let handle = PopupSectionDragHandle()
        handle.image = iconFromSymbol(name: "line.3.horizontal", scale: .small)
        handle.imageScaling = .scaleNone
        handle.contentTintColor = .secondaryLabelColor
        handle.wantsLayer = true
        handle.layer?.cornerRadius = 7
        handle.layer?.backgroundColor = NSColor.secondaryLabelColor.withAlphaComponent(0.1).cgColor
        handle.toolTip = localizedString("Drag to reorder")
        handle.setAccessibilityLabel("\(localizedString("Drag to reorder")) · \(descriptor.title)")
        handle.widthAnchor.constraint(equalToConstant: 24).isActive = true
        handle.heightAnchor.constraint(equalToConstant: 16).isActive = true

        let controls = NSStackView(views: [self.visibility, self.titleField, NSView(), self.up, self.down, handle])
        controls.alignment = .centerY
        controls.spacing = 4
        self.addArrangedSubview(controls)
        self.preview.setAccessibilityHidden(true)
        self.addArrangedSubview(self.preview)
        NSLayoutConstraint.activate([
            controls.widthAnchor.constraint(equalTo: self.widthAnchor, constant: -18),
            self.preview.widthAnchor.constraint(equalTo: controls.widthAnchor)
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(enabled: Bool, required: Bool, canMoveUp: Bool, canMoveDown: Bool) {
        self.visibility.state = enabled ? .on : .off
        self.visibility.isEnabled = !required
        let hint = required ? localizedString("At least one section must remain enabled") : nil
        self.visibility.toolTip = hint
        self.visibility.setAccessibilityHelp(hint)
        self.titleField.alphaValue = enabled ? 1 : 0.42
        self.preview.alphaValue = enabled ? 1 : 0.42
        self.up.isEnabled = canMoveUp
        self.down.isEnabled = canMoveDown
        self.needsDisplay = true
    }

    override var wantsUpdateLayer: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        self.needsDisplay = true
    }

    override func updateLayer() {
        self.effectiveAppearance.performAsCurrentDrawingAppearance {
            let enabled = self.visibility.state == .on
            let stroke: NSColor = self.isDarkMode ? .white : .black
            self.layer?.backgroundColor = (self.isDarkMode ? NSColor.white.withAlphaComponent(0.055) : .white).cgColor
            self.layer?.borderColor = stroke.withAlphaComponent(enabled ? 0.16 : 0.075).cgColor
        }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        var target: NSView? = hit
        while let view = target, view !== self {
            if view is NSSwitch || view is NSButton { return hit }
            target = view.superview
        }
        return self
    }

    override func mouseDown(with event: NSEvent) { self.drag(self, event) }
    @objc private func toggleVisibility() { self.toggle(self.visibility.state == .on) }
    @objc private func moveCardUp() { self.move(-1) }
    @objc private func moveCardDown() { self.move(1) }
}

public enum PopupSectionPreview {
    public static func value(_ text: String) -> NSView {
        let field = Self.label(text)
        field.alignment = .right
        return field
    }

    public static func progressBar(value: Double, text: String, color: NSColor) -> NSView {
        let field = Self.label(text)
        field.alignment = .right
        let bar = PopupProgressBarView(progress: value, color: color, height: 5)
        let stack = NSStackView(views: [field, bar])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 4
        field.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        bar.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        return stack
    }

    public static func legend(_ entries: [(String, NSColor)]) -> NSView {
        let row = NSStackView(views: entries.map { title, color in
            let item = NSStackView(views: [ColorBlock(color: color, circular: true), Self.label(title)])
            item.alignment = .centerY
            item.spacing = 3
            return item
        })
        row.alignment = .centerY
        row.distribution = .equalSpacing
        return row
    }

    public static func chart(color: NSColor, stackedWith upper: NSColor? = nil, legend: NSView? = nil) -> NSView {
        let samples: [Double] = [0.24, 0.31, 0.28, 0.43, 0.62, 0.40, 0.46, 0.35, 0.56, 0.67, 0.51, 0.59, 0.33, 0.46, 0.52, 0.36]
        let history = LineChartData(capacity: samples.count)
        for (index, sample) in samples.enumerated() {
            history.append(DoubleValue(sample, at: Date(timeIntervalSince1970: Double(index)),
                                       lowerValue: upper != nil ? sample * 0.72 : nil))
        }
        let chart = LineChartView(color: color, animation: false, history: history,
                                  stackedColors: upper.map { (lower: color, upper: $0) }, drawStackedOutline: false)
        chart.heightAnchor.constraint(equalToConstant: 23).isActive = true
        let row = NSStackView(views: [chart] + (legend.map { [$0] } ?? []))
        row.orientation = .vertical
        row.alignment = .centerX
        row.spacing = 3
        row.arrangedSubviews.forEach { $0.widthAnchor.constraint(equalTo: row.widthAnchor).isActive = true }
        return row
    }

    public static func rings(_ entries: [(Double, NSColor, String)], size: CGFloat = 24) -> NSView {
        let gauges: [NSView] = entries.map { value, color, caption in
            let ring = PieChartView(animation: false, lineCap: .butt, lineWidth: 2.5, trackColor: .separatorColor)
            ring.setSegments([ColorValue(value, color: color)])
            guard !caption.isEmpty else {
                ring.widthAnchor.constraint(equalToConstant: size).isActive = true
                ring.heightAnchor.constraint(equalTo: ring.widthAnchor).isActive = true
                return ring
            }

            let gauge = NSView()
            let label = Self.label(caption)
            label.font = .monospacedDigitSystemFont(ofSize: 9, weight: .medium)
            label.textColor = .labelColor
            ring.translatesAutoresizingMaskIntoConstraints = false
            label.translatesAutoresizingMaskIntoConstraints = false
            gauge.addSubview(ring)
            gauge.addSubview(label)
            NSLayoutConstraint.activate([
                gauge.widthAnchor.constraint(equalToConstant: size),
                gauge.heightAnchor.constraint(equalTo: gauge.widthAnchor),
                ring.widthAnchor.constraint(equalTo: gauge.widthAnchor),
                ring.heightAnchor.constraint(equalTo: gauge.heightAnchor),
                ring.centerXAnchor.constraint(equalTo: gauge.centerXAnchor),
                ring.centerYAnchor.constraint(equalTo: gauge.centerYAnchor),
                label.centerXAnchor.constraint(equalTo: gauge.centerXAnchor),
                label.centerYAnchor.constraint(equalTo: gauge.centerYAnchor)
            ])
            return gauge
        }
        let row = NSStackView(views: gauges)
        row.alignment = .centerY
        row.distribution = .equalCentering
        return row
    }

    public static func processes(_ values: [String]) -> NSView {
        let names = ["Finder", "Activity Monitor"]
        let rows = zip(names, values).map { name, value in
            let url = name == "Finder" ? "/System/Library/CoreServices/Finder.app" : "/System/Applications/Utilities/Activity Monitor.app"
            let icon = Self.icon(NSWorkspace.shared.icon(forFile: url), size: 11)
            let row = NSStackView(views: [icon, Self.label(localizedString(name)), NSView(), Self.label(value)])
            row.spacing = 4
            row.alignment = .centerY
            return row
        }
        let stack = NSStackView(views: rows)
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 1
        rows.forEach { $0.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
        return stack
    }

    public static func launcher() -> NSView {
        let images = PopupLauncherBar.applicationPaths.map { NSWorkspace.shared.icon(forFile: $0.path) } + [PopupLauncherBar.settingsIcon]
        let row = NSStackView(views: images.map { Self.icon($0, size: 17) })
        row.distribution = .equalCentering
        return row
    }

    private static func label(_ text: String) -> NSTextField {
        let label = NSTextField(labelWithString: text)
        label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .medium)
        label.textColor = .secondaryLabelColor
        return label
    }

    private static func icon(_ image: NSImage, size: CGFloat) -> NSImageView {
        let view = NSImageView(image: image)
        view.imageScaling = .scaleProportionallyDown
        view.widthAnchor.constraint(equalToConstant: size).isActive = true
        view.heightAnchor.constraint(equalTo: view.widthAnchor).isActive = true
        return view
    }
}
