import Cocoa
import Core

package struct Snapshot {
  package var names = [String](), front = 0
  package var regionTool = "", regionNote = ""
  package var nodes = [PaintDocument.Layer](), onMask = false, layerOnly = false
  package var brush = "Round", eraseWith = false
  package var title = "Untitled", dirty = false, width = 0, height = 0, status = "", angle = 0.0,
    fg = "#000000", paper = "#ffffff", paperVisible = true
  package var values = [String: Double](), layers = [(name: String, visible: Bool, opacity: Int)](),
    selected = 0
  package var bg = "#ffffff", locks = [(Bool, Bool)]()
  package var checked = Set<String>(), disabled = [String: String]()
  package init() {}
}
@MainActor package protocol Client: AnyObject {
  var canvas: NSView { get }
  func preview() -> NSImage
  func maskImage(_ index: Int) -> NSImage
  func thumbnail(_ index: Int) -> NSImage
  func snapshot() -> Snapshot
  func run(_ id: String)
  func setValue(_ path: String, _ value: String, _ phase: Phase)
  func held(_ id: String, _ down: Bool)
  func receive(_ url: URL, layer: Bool) -> Bool
  func confirmExit() -> Bool
  func surround(_ color: NSColor)
}
@MainActor package final class Shell: NSObject, NSWindowDelegate {
  let client: Client
  lazy var editingPanel = EditingPanel(self)
  lazy var inkPanel = InkPanel(self)
  lazy var pages = TabStrip(self)
  lazy var regions = SelectionPanel(self)
  lazy var colors = Colors(self)
  lazy var flyColors = Colors(self, flyout: true)
  let resetColors = Button("") {}
  let leftEdge = DockEdge(), rightEdge = DockEdge()
  var dockContent = minLeft
  var leftWidth = minLeft, rightWidth = minRight
  var preferredLeft = minLeft, preferredRight = minRight
  lazy var depthPanel = DepthPanel(self)
  lazy var editor = BrushEditor(self)
  var gallery: Gallery?
  package let window: NSWindow
  let root = DropRoot(), tabs = Box(), left = Box(), right = Box(), status = Box(), tab = label(),
    line = label(small: true), angle = Field(), notice = label()
  let scroll = NSScrollView(), list = NSScrollView(), rows = Box()
  var headers = [String: Button](), buttons = [String: Button](), settings = [Setting](),
    items = [String: NSMenuItem]()
  var panelsHidden = false
  let zoomMenu = NSPopUpButton(), backSwatch = Button("") {}
  var rowTools = [NSView]()
  var layers = [Button](), eyes = [Button]()
  let swatch = Button("") {}, hexField = Field(), paper = Button("") {},
    opacity = Setting("Opacity", "layer.opacity", 0, 100, "%")
  let picker = Box(), preview = Box(), pickerHex = Field(), pickerTitle = label()
  var shield: Any?, blocking = false
  var theme = "System", closed = Set<String>(), palette = [String: String](),
    icons = [String: NSImage]()
  var current = Snapshot(), hide: Timer?, monitor: Any?, colorTarget = "", testing: Bool
  var store: UserDefaults
  var pressed = [UInt16: String]()
  let sections = ["Tools", "Brush options", "Color", "Layers"]
  package init(_ app: Client, test: Bool) {
    client = app
    testing = test
    store = test ? UserDefaults(suiteName: "studio.selftest")! : .standard
    if test { store.removePersistentDomain(forName: "studio.selftest") }
    window = NSWindow(
      contentRect: NSRect(
        x: 0, y: 0, width: number("window.reference.width"),
        height: number("window.reference.height")),
      styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false
    )
    super.init()
    window.title = "Studio"
    if tabMode {
      root.registerForDraggedTypes([.fileURL])
      root.drop = { [weak self] url, p in
        guard let self else { return false }
        return self.client.receive(url, layer: !self.right.isHidden && self.right.frame.contains(p))
      }
    }
    window.isReleasedWhenClosed = false
    window.delegate = self
    window.contentView = root
    window.acceptsMouseMovedEvents = true
    window.contentMinSize = NSSize(
      width: number("window.minimum.width"), height: number("window.minimum.height"))
    if let t = store.string(forKey: "studio.theme"), ["System", "Dark", "Light"].contains(t) {
      theme = t
    }
    closed = Set(store.stringArray(forKey: "studio.fold") ?? []).intersection(sections)
    let screen =
      NSScreen.screens.first {
        $0.localizedName.lowercased().contains("wacom")
          || $0.localizedName.lowercased().contains("cintiq")
      } ?? NSScreen.main!
    let area = screen.visibleFrame
    window.setFrameOrigin(
      NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
    if !test {
      let origin = window.frame.origin
      window.setFrameAutosaveName("Studio.Window")
      if window.screen !== screen { window.setFrameOrigin(origin) }
    }
    for v in [tabs, scroll, client.canvas, right, status, notice] as [NSView] { root.addSubview(v) }
    for (sc, box) in [(scroll, left), (list, rows)] {
      sc.hasVerticalScroller = true
      sc.scrollerStyle = .overlay
      sc.autohidesScrollers = true
      sc.drawsBackground = false
      sc.documentView = box
    }
    right.addSubview(list)
    tabs.addSubview(tab)
    status.addSubview(line)
    notice.isHidden = true
    notice.alignment = .center
    notice.wantsLayer = true
    notice.layer?.cornerRadius = 6
    tab.alignment = .center
    tab.wantsLayer = true
    for title in sections {
      let b = Button(title.uppercased()) { [weak self] in self?.fold(title) }
      b.alignment = .left
      b.font = .systemFont(ofSize: number("text.sectionHeader.size"), weight: .semibold)
      b.imagePosition = .imageLeading
      headers[title] = b
      (title == "Layers" ? right : left).addSubview(b)
    }
    settings = [
      Setting("Size", "size", 1, 300, "px"), Setting("Opacity", "opacity", 0, 100, "%"),
      Setting("Bend", "bend", -100, 100, "%"),
      Setting("Position", "smoothing", choices: ["None", "Basic", "Pulled string"]),
      Setting("Amount", "amount"), Setting("Pressure", "pressureMode", choices: ["None", "Basic"]),
      Setting("Amount", "pressureAmount"), Setting("Taper", "taper", 0, 300, "px"),
      Setting("End taper", "endTaper"), Setting("Min width", "minimum", 0, 300, "px"),
    ]
    if painting {
      settings += [
        Setting("Edge", "antialias", choices: ["None", "Weak", "Medium", "Strong"]),
        Setting("Hardness", "hardness", 0, 100, "%"), Setting("Flow", "flow", 1, 100, "%"),
        Setting("Rate", "rate", 1, 120), Setting("Spray still", "spray"),
        Setting("Grain", "grain", 0, 100, "%"),
      ]
    }
    if brushes {
      settings.insert(
        contentsOf: [
          Setting(
            "Aspect", "output",
            choices: ["Size", "Opacity", "Flow", "Angle", "Scatter", "Strength"]),
          Setting(
            "Sensor", "source",
            choices: [
              "Dynamics off", "Pressure", "Tilt amount", "Tilt direction", "Twist", "Speed", "Random",
            ]),
        ], at: 2)
      settings += [
        Setting("Strength", "strength", 0, 100, "%"), Setting("Length", "carry", 0, 100, "%"),
        Setting("Add color", "pigment", 0, 100, "%"), Setting("All layers", "allLayers"),
        Setting("Tip", "shape", choices: ["Round", "Chisel", "Bristle", "Textured"]),
        Setting("Follow", "follow", choices: ["Fixed", "Stroke", "Tilt"]),
        Setting("Angle", "baseAngle", -180, 180, "°"),
        Setting("Spacing", "spacing", 1, 100, "%"), Setting("Scatter", "scatter", 0, 150, "px"),
        Setting("Texture", "texture", 0, 100, "%"), Setting("Scale", "textureScale", 1, 32, "px"),
        Setting("Stabilizer", "string", 0, 150, "px"), Setting("Catch up", "catchUp"),
        Setting(
          "Symmetry", "symmetry", choices: ["Off", "Left–right", "Top–bottom", "Both", "Radial"]),
        Setting("Copies", "spokes", 2, 12),
      ]
    }
    // The early Studio stage has no graph for adjusting the endpoints.
    if !painting {
      settings.insert(
        contentsOf: [
          Setting("Curve low", "low", 0, 99, "%"), Setting("Curve full", "high", 1, 100, "%"),
        ], at: 2)
    }
    settings.first { $0.path == "smoothing" }?.popup.toolTip = "Position smoothing"
    settings.first { $0.path == "pressureMode" }?.popup.toolTip = "Pressure smoothing"
    for s in settings + [opacity] {
      (s === opacity ? right : left).addSubview(s)
      let key = s.path
      s.send = { [weak self] n, phase in self?.set(key, String(n), phase) }
    }
    for id in [
      "tool.brush", "tool.eraser", "layer.new", "layer.delete", "view.fit", "view.actual",
      "view.zoomOut", "view.zoomIn", "view.rotateLeft", "view.rotateRight", "view.mirrorX",
      "view.mirrorY",
    ] + (painting ? ["layer.duplicate", "tool.eyedropper", "color.swap"] : [])
      + vectorButtons + regionTools + (depth ? ["layer.newGroup", "layer.addMask"] : [])
    {
      let c = command(id)
      let title = c["label"] as! String
      let b = Button(c["icon"] == nil ? title : "") { [weak self] in self?.run(id) }
      let key = (c["keys"] as! [String]).first
      let tip =
        title + (key.map { " (" + $0.replacingOccurrences(of: "Ctrl+", with: "⌘") + ")" } ?? "")
      b.toolTip = tip
      b.setAccessibilityLabel(tip)
      buttons[id] = b
      (id.hasPrefix("view") ? status : id.hasPrefix("tool") ? left : right).addSubview(b)
    }
    if painting {
      window.title =
        selections
        ? "Studio · Selections"
        : brushes ? "Studio · Brushes" : depth ? "Studio · Depth" : "Studio · Painting"
      left.addSubview(backSwatch)
      left.addSubview(resetColors)
      resetColors.toolTip = "Reset to black and white"
      resetColors.setAccessibilityLabel(resetColors.toolTip)
      resetColors.click = { [weak self] in
        self?.set("color.fg", "#000000", .end)
        self?.set("color.bg", "#FFFFFF", .end)
      }
      backSwatch.click = { [weak self] in self?.choose("color.bg") }
      backSwatch.toolTip = "Background color"
      zoomMenu.addItems(withTitles: zoomLevels.map { String(Int(($0 * 100).rounded())) + "%" })
      zoomMenu.controlSize = .small
      zoomMenu.target = self
      zoomMenu.action = #selector(chooseZoom)
    }
    left.addSubview(swatch)
    left.addSubview(hexField)
    status.addSubview(angle)
    swatch.click = { [weak self] in self?.choose("color.fg") }
    paper.setAccessibilityLabel("Paper color")
    swatch.setAccessibilityLabel("Foreground color")
    paper.click = { [weak self] in self?.choose("paper.color") }
    paper.double = paper.click
    swatch.toolTip = "Foreground color"
    paper.toolTip = "Change paper color"
    hexField.submit = { [weak self] s in self?.set("color.fg", s, .end) }
    angle.submit = { [weak self] s in self?.set("view.angle", s, .end) }
    angle.reset = { [weak self] in self?.run("view.resetRotation") }
    if painting {
      editor.install()
      _ = colors
    }
    preferredLeft = min(minLeft * 2, max(minLeft, store.double(forKey: "studio.leftWidth")))
    preferredRight = min(minRight * 2, max(minRight, store.double(forKey: "studio.rightWidth")))
    for edge in [leftEdge, rightEdge] {
      edge.shell = self
      edge.toolTip = "Drag to resize. Double-click to reset."
      root.addSubview(edge, positioned: .below, relativeTo: notice)
    }
    preparePicker()
    menus()
    if depth { depthPanel.install() }
    applyTheme()
    refresh()
    monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] e in
      self?.key(e) == true ? nil : e
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(systemChanged),
      name: NSApplication.didChangeScreenParametersNotification, object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(systemChanged),
      name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
  }
  package func show() {
    window.initialFirstResponder = client.canvas
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(client.canvas)
    NSApp.activate(ignoringOtherApps: true)
    layout()
  }
  package func windowDidResize(_ notification: Notification) { layout() }
  package func windowDidResignKey(_ notification: Notification) {
    for id in pressed.values { client.held(id, false) }
    pressed.removeAll()
  }
  package func windowShouldClose(_ sender: NSWindow) -> Bool { allowQuit() }
  package func windowWillClose(_ notification: Notification) {
    DispatchQueue.main.async { NSApp.terminate(nil) }
  }
  package func allowQuit() -> Bool {
    if tabMode && !testing { return client.confirmExit() }
    if !client.snapshot().dirty || testing { return true }
    let alert = NSAlert()
    alert.messageText = "Discard this painting?"
    alert.informativeText =
      "Closing Studio will discard your changes. This version can’t save paintings."
    alert.addButton(withTitle: "Keep painting")
    alert.addButton(withTitle: "Discard")
    return alert.runModal() == .alertSecondButtonReturn
  }
  func fold(_ title: String) {
    if !closed.insert(title).inserted { closed.remove(title) }
    store.set(Array(closed), forKey: "studio.fold")
    layout()
  }
  func layout() { arrangeDocks(retry: true) }
  private func arrangeDocks(retry: Bool) {
    guard headers.count == 4 else { return }
    let w = root.bounds.width
    let h = root.bounds.height
    let mid = h - strip - bar
    let border = number("spacing.border")
    let available = max(0, w - minLeft - minRight - 320 - 2 * border)
    let ratio = min(1, available / max(1, preferredLeft + preferredRight - minLeft - minRight))
    let oldRight = rightWidth
    leftWidth = minLeft + floor((preferredLeft - minLeft) * ratio)
    rightWidth = minRight + floor((preferredRight - minRight) * ratio)
    leftEdge.isHidden = panelsHidden
    rightEdge.isHidden = panelsHidden
    root.place(leftEdge, leftWidth - 6, strip, 7, mid)
    root.place(rightEdge, w - rightWidth - 1, strip, 7, mid)
    if oldRight != rightWidth { updateRows() }
    root.place(tabs, 0, 0, w, strip)
    tabs.place(tab, pad, 1, number("regions.tabStrip.tabMinWidth") + 24, strip - 1)
    root.place(scroll, 0, strip, leftWidth, mid)
    dockContent = scroll.contentSize.width
    root.place(right, w - rightWidth, strip, rightWidth, mid)
    for v in [tabs, scroll, right, status] as [NSView] { v.isHidden = panelsHidden }
    let frame =
      panelsHidden
      ? root.bounds
      : NSRect(
        x: leftWidth + border, y: strip, width: w - leftWidth - rightWidth - 2 * border, height: mid
      )
    if client.canvas.frame != frame { client.canvas.frame = frame }
    root.place(status, 0, h - bar, w, bar)
    var y: CGFloat = 0
    let layerGap: CGFloat = vectorMode ? 1 : gap
    for title in sections {
      let b = headers[title]!
      let open = !closed.contains(title)
      b.image = icon(open ? "chevronDown" : "chevronRight")
      let r = title == "Layers"
      (r ? right : left).place(
        b, pad, r ? 0 : y,
        (r ? rightWidth : dockContent) - 2 * pad
          - (r
            ? (vectorMode ? 6 : depth ? 5 : painting ? 3 : 2) * (small + layerGap)
            : (painting && title == "Brush options" ? 78 : 0)),
        header)
      if !r { y += header }
      switch title {
      case "Tools":
        for (i, id)
          in (["tool.brush", "tool.eraser"] + (painting ? ["tool.eyedropper"] : []) + regionTools)
          .enumerated()
        {
          let btn = buttons[id]!
          let side = size("iconButton")
          btn.isHidden = !open
          left.place(
            btn, pad + CGFloat(i % 6) * (side + gap), y + CGFloat(i / 6) * (side + gap), side, side)
        }
        if open { y += size("iconButton") + (editingMode ? size("iconButton") + gap : 0) }
      case "Brush options":
        if vectorMode { inkPanel.layout(&y, open) }
        if selections {
          let other = !current.regionTool.isEmpty
          b.title =
            other
            ? (current.regionTool == "tool.move"
              ? "TRANSFORM" : current.regionTool == "tool.fill" ? "FILL OPTIONS" : "SELECT OPTIONS")
            : "BRUSH OPTIONS"
          if editingMode {
            if editTools.contains(current.regionTool) {
              b.title =
                current.regionTool == "tool.shape"
                ? "SHAPE" : current.regionTool == "tool.object" ? "OBJECT" : "POINTS"
            }
            editingPanel.layout(&y, open)
          }
          editor.open.isHidden = other
          regions.layout(&y, open && !editTools.contains(current.regionTool))
          if other {
            editor.choices.forEach { $0.isHidden = true }
            settings.forEach { $0.isHidden = true }
            break
          }
        }
        if painting { editor.layout(&y, open) }
        for s in settings {
          s.isHidden = !open || (painting && !editor.promoted(s.path))
          if !s.isHidden {
            left.place(s, pad, y, dockContent - 2 * pad, row)
            y += row
          }
        }
      case "Color":
        swatch.isHidden = !open
        hexField.isHidden = !open
        if painting {
          let swap = buttons["color.swap"]!
          for v in [backSwatch, swap, resetColors] { v.isHidden = !open }
          left.place(backSwatch, pad + 26, y + 22, 38, 32)
          left.place(swatch, pad, y, 38, 32)
          left.place(swap, pad + 42, y - 2, 24, 24)
          left.place(resetColors, pad, y + 32, 22, 22)
          resetColors.image = icon("defaultColors")
          style(resetColors, false)
          for v in [swatch, backSwatch] {
            v.layer?.borderWidth = 1
            v.layer?.borderColor = NSColor.gray.cgColor
          }
          left.place(hexField, dockContent - pad - 100, y + 15, 100, small)
          colors.box.isHidden = !open
          let width = dockContent - 2 * pad
          let height = colors.arrange(width)
          left.place(colors.box, pad, y + 60, width, height)
          if open { y += height + 64 }
        } else {
          left.place(swatch, pad, y, 46, small)
          left.place(hexField, pad + 46 + gap, y, size("hexField"), small)
          if open { y += row }
        }
      default:
        for (i, id)
          in (depth
          ? vectorButtons + [
            "layer.delete", "layer.duplicate", "layer.addMask", "layer.newGroup", "layer.new",
          ]
          : painting
            ? ["layer.delete", "layer.duplicate", "layer.new"] : ["layer.delete", "layer.new"])
          .enumerated()
        {
          right.place(
            buttons[id]!, rightWidth - pad - small - CGFloat(i) * (small + layerGap), 2, small,
            small)
        }
        opacity.isHidden = !open
        list.isHidden = !open
        right.place(opacity, pad, header, rightWidth - 2 * pad, row)
        let extra = depth ? depthPanel.layout(open) : 0
        right.place(
          list, 0, header + row + gap + extra, rightWidth, max(0, mid - header - row - gap - extra))
      }
      y += number("spacing.sectionGap")
    }
    left.frame = NSRect(x: 0, y: 0, width: leftWidth, height: max(mid, y))
    if retry && dockContent != scroll.contentSize.width {
      arrangeDocks(retry: false)
      return
    }
    if rows.frame.width != list.contentSize.width && list.contentSize.width > 0 { updateRows() }
    var x = w - pad
    for id in [
      "view.mirrorY", "view.mirrorX", "view.rotateRight", "angle", "view.rotateLeft", "view.zoomIn",
      "view.zoomOut", "view.actual", "view.fit",
    ] {
      if painting && id == "view.zoomOut" {
        x -= size("zoomMenu")
        status.place(zoomMenu, x, 2, size("zoomMenu"), small)
        x -= gap
      }
      let width =
        id == "angle"
        ? size("angleField") : id == "view.actual" ? 46 : id == "view.fit" ? 34 : small
      x -= width
      status.place(id == "angle" ? angle : buttons[id]!, x, 2, width, small)
      x -= gap
    }
    status.place(line, pad, 6, x - pad, 17)
    if !picker.isHidden { positionPicker() }
    if tabMode { pages.layout() }
    root.place(notice, frame.midX - 180, strip + 14, 360, 30)
  }
  package func layerWarning(_ text: String) {
    message(text)
    guard layers.indices.contains(current.selected) else { return }
    let row = layers[current.selected]
    row.scrollToVisible(row.bounds)
    // A refresh on pen-up restores the normal style. Keep the warning
    // independent of it, including when contact and lift share one frame.
    let pulse = CABasicAnimation(keyPath: "borderColor")
    pulse.fromValue = color("warning").cgColor
    pulse.toValue = color("accent").cgColor
    pulse.duration = 0.7
    pulse.repeatCount = 2
    row.layer?.add(pulse, forKey: "blockedStroke")
  }
  package func message(_ text: String) {
    hide?.invalidate()
    notice.stringValue = text
    notice.isHidden = false
    hide = Timer.scheduledTimer(withTimeInterval: 3, repeats: false) { [weak self] _ in
      DispatchQueue.main.async { self?.notice.isHidden = true }
    }
  }
}

final class DockEdge: NSView {
  weak var shell: Shell?
  private var start: CGFloat = 0, original: CGFloat = 0
  override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
  override func mouseDown(with event: NSEvent) {
    guard let s = shell else { return }
    start = event.locationInWindow.x
    original = self === s.leftEdge ? s.leftWidth : s.rightWidth
    if event.clickCount == 2 { resize(0) }
  }
  override func mouseDragged(with event: NSEvent) {
    resize(original + (event.locationInWindow.x - start) * (self === shell?.leftEdge ? 1 : -1))
  }
  func resize(_ width: CGFloat) {
    guard let s = shell else { return }
    let left = self === s.leftEdge
    let base = left ? minLeft : minRight
    let other = left ? s.rightWidth : s.leftWidth
    let value = max(
      base,
      min(
        width.rounded(), 2 * base, s.root.bounds.width - other - 320 - 2 * number("spacing.border"))
    )
    s.preferredLeft = left ? value : other
    s.preferredRight = left ? other : value
    s.store.set(s.preferredLeft, forKey: "studio.leftWidth")
    s.store.set(s.preferredRight, forKey: "studio.rightWidth")
    s.layout()
  }
  override func draw(_ rect: NSRect) {
    NSColor.separatorColor.setFill()
    NSBezierPath(
      roundedRect: NSRect(x: bounds.midX - 1.5, y: bounds.midY - 22, width: 3, height: 44),
      xRadius: 1.5, yRadius: 1.5
    ).fill()
  }
}
