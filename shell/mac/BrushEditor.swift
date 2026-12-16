import Cocoa
import Core

final class Curve: Box {
  var low = 0.0, high = 1.0, bend = 0.0
  var lower = true, send: (String, Double) -> Void = { _, _ in }
  var ink = NSColor.controlAccentColor, grid = NSColor.gridColor
  var span: CGFloat { bounds.width - 14 }
  override func draw(_ dirtyRect: NSRect) {
    grid.setStroke()
    for i in 0...4 {
      let x = 7 + Double(i) * span / 4
      NSBezierPath.strokeLine(from: NSPoint(x: x, y: 7), to: NSPoint(x: x, y: span + 7))
      NSBezierPath.strokeLine(from: NSPoint(x: 7, y: x), to: NSPoint(x: span + 7, y: x))
    }
    let line = NSBezierPath()
    line.move(to: NSPoint(x: 7, y: span + 7))
    for i in 0...160 {
      let t = Double(i) / 160
      let y = pow(min(1, max(0, (t - low) / (high - low))), pow(4, -bend))
      line.line(to: NSPoint(x: 7 + t * span, y: 7 + span * (1 - y)))
    }
    ink.setStroke()
    line.lineWidth = 2
    line.stroke()
    ink.setFill()
    for p in [NSPoint(x: low * span, y: span), NSPoint(x: high * span, y: 0)] {
      NSBezierPath(ovalIn: NSRect(origin: p, size: NSSize(width: 14, height: 14))).fill()
    }
  }
  func move(_ p: NSPoint) {
    let t = (p.x - 7) / span
    send(
      lower ? "low" : "high",
      round(100 * (lower ? max(0, min(high - 0.01, t)) : min(1, max(low + 0.01, t)))))
  }
  override func mouseDown(with event: NSEvent) {
    let p = convert(event.locationInWindow, from: nil)
    lower = p.y > bounds.midY
    move(p)
  }
  override func mouseDragged(with event: NSEvent) {
    move(convert(event.locationInWindow, from: nil))
  }
}

@MainActor final class BrushEditor {
  unowned let shell: Shell
  let panel = Box(), content = Box(), scroll = NSScrollView(), curve = Curve(),
    image = NSImageView()
  let title = label(), caption = label("Pressure curve"), open = Button("") {},
    dismiss = Button("") {}, reset = Button("Reset") {}
  var choices = [Button](), copies = [Setting](), eyes = [Button]()
  // Keep the settings and dock indices stable. Only the flyout groups them.
  let groups: [(name: String, paths: [String])] = [
    (
      "Basics",
      [
        "size", "opacity", "hardness", "antialias", "flow", "rate", "spray", "strength", "carry",
        "pigment", "allLayers",
      ]
    ),
    (
      "Stroke",
      brushes ? ["spacing", "scatter", "taper", "endTaper"] : ["minimum", "taper", "endTaper"]
    ),
    ("Tip & texture", ["shape", "follow", "baseAngle", "texture", "textureScale", "grain"]),
    ("Smoothing", ["smoothing", "pressureMode"]),
    ("Pressure", ["bend"]),
    ("Symmetry", ["symmetry", "spokes"]),
  ]
  let smoothingHeaders = ["smoothing": label("Position"), "pressureMode": label("Pressure")]
  var tabs = [Button]()
  var group = 0
  let dynamics = Box(), closeDynamicsButton = Button("") {}
  let sensor = Setting(
    "Sensor", "source",
    choices: [
      "Dynamics off", "Pressure", "Tilt amount", "Tilt direction", "Twist", "Speed", "Random",
    ])
  let minimum = Setting("Minimum size", "minimum", 0, 300, "px")
  let bend = Setting("Bend", "bend", -100, 100, "%")
  weak var anchor: Button?
  var editingBrush = ""
  // Index in Motion.drivers. Keep the file format independent of the row order.
  let properties = ["size", "opacity", "flow", "baseAngle", "scatter", "strength"]
  let propertyNames = ["Size", "Opacity", "Flow", "Tip angle", "Scatter", "Strength"]
  func rows(_ index: Int) -> [Int] {
    groups[index].paths.compactMap { path in
      applicable(path) ? copies.firstIndex { $0.path == path } : nil
    }
  }
  func selectGroup(_ index: Int) {
    shell.window.makeFirstResponder(tabs[index])
    group = index
    shell.layout()
    content.scroll(.zero)
  }
  let names =
    ["Round", "Airbrush", "Pencil", "Eraser"] + (brushes ? ["Smudge", "Blender"] : []) + [
      "Paint", "Erase",
    ]
  var toolCount: Int { names.count - 2 }
  var key: String { "studio.promoted." + shell.current.brush }
  var defaults: [String] {
    var paths = ["size", "opacity"]
    if applicable("antialias") { paths.append("antialias") }
    if applicable("spray") { paths.append("spray") }
    return paths
  }
  var previewKey = ""
  init(_ shell: Shell) { self.shell = shell }
  func install() {
    let s = shell
    panel.isHidden = true
    s.root.addSubview(panel)
    panel.layer?.borderWidth = 1
    panel.addSubview(scroll)
    dynamics.isHidden = true
    if brushes {
      dynamics.layer?.cornerRadius = 10
      dynamics.layer?.borderWidth = 1
      closeDynamicsButton.toolTip = "Close dynamics"
      closeDynamicsButton.setAccessibilityLabel(closeDynamicsButton.toolTip)
      closeDynamicsButton.click = { [weak self] in self?.closeDynamics() }
      minimum.labelWidth = 92
      for v in [sensor, bend, minimum] {
        let path = v.path
        v.send = { [weak self] value, phase in self?.shell.set(path, String(value), phase) }
      }
    }
    for (i, section) in groups.enumerated() {
      let b = Button(section.name) { [weak self] in self?.selectGroup(i) }
      b.setAccessibilityLabel(section.name)
      b.font = .systemFont(ofSize: 13, weight: .medium)
      panel.addSubview(b)
      tabs.append(b)
    }
    scroll.documentView = content
    scroll.drawsBackground = false
    scroll.hasVerticalScroller = true
    scroll.scrollerStyle = .overlay
    s.left.addSubview(open)
    open.toolTip = "Brush Settings"
    open.setAccessibilityLabel(open.toolTip)
    open.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: open.toolTip)
    open.imagePosition = .imageOnly
    open.click = { [weak self] in self?.shell.run("brush.settings") }
    dismiss.click = { [weak self] in self?.close() }
    dismiss.toolTip = "Close settings"
    dismiss.setAccessibilityLabel(dismiss.toolTip)
    reset.click = { [weak self] in
      guard let self else { return }
      for (k, n) in [("low", "0"), ("high", "100"), ("bend", "0")] { self.shell.set(k, n, .end) }
    }
    for (i, name) in names.enumerated() {
      let b = Button("") { [weak self] in
        guard let self else { return }
        self.shell.set(
          i < self.toolCount ? "brush.current" : "brush.paintOrErase",
          i < self.toolCount ? name : name.lowercased(), .end)
      }
      b.toolTip = name + (i == 3 ? " (E)" : i == 0 ? " (B)" : "")
      b.setAccessibilityLabel(b.toolTip)
      s.left.addSubview(b)
      choices.append(b)
    }
    curve.send = { [weak self] k, n in self?.shell.set(k, String(n), .end) }
    let labels = [
      "smoothing": "Smoothing", "pressureMode": "Smoothing",
      "baseAngle": "Tip angle",
    ]
    for source in s.settings {
      let path = source.path
      let title = labels[path] ?? source.name.stringValue
      let duplicate = Setting(
        title, path, source.slider.minValue, source.slider.maxValue, source.unit,
        choices: source.popup.itemTitles)
      duplicate.labelWidth = 90
      duplicate.sendAmount = source.sendAmount
      var accessibleTitle = title
      if source.amountKey != nil {
        duplicate.labelWidth = 68
        accessibleTitle = source.name.stringValue + " smoothing"
        for control in [source, duplicate] {
          control.name.toolTip = accessibleTitle
          control.popup.toolTip = accessibleTitle
          control.popup.setAccessibilityLabel(accessibleTitle)
          control.slider.setAccessibilityLabel(accessibleTitle + " amount")
          control.field.setAccessibilityLabel(accessibleTitle + " amount")
        }
      }
      if brushes, let index = properties.firstIndex(of: path) {
        source.labelWidth = 52
        duplicate.labelWidth = 62
        for control in [source, duplicate] {
          let button = Button("DYN") {}
          button.font = .systemFont(ofSize: 10, weight: .semibold)
          button.layer?.cornerRadius = 9
          button.click = { [weak self, weak button] in
            if let button { self?.showDynamics(index, button) }
          }
          control.dynamics = button
          control.addSubview(button)
        }
      }
      duplicate.send = source.send
      copies.append(duplicate)
      let b = Button("") { [weak self] in
        guard let self else { return }
        var list = self.pinned
        if list.contains(path) { list.removeAll { $0 == path } } else { list.append(path) }
        self.shell.store.set(list, forKey: self.key)
        self.shell.refresh()
      }
      b.toolTip = "Show " + accessibleTitle + " in dock"
      b.setAccessibilityLabel(b.toolTip)
      eyes.append(b)
      content.addSubview(duplicate)
      content.addSubview(b)
    }
  }
  var pinned: [String] {
    var paths = shell.store.stringArray(forKey: key) ?? defaults
    for (old, combined) in [("amount", "smoothing"), ("pressureAmount", "pressureMode")]
    where paths.contains(old) {
      if !paths.contains(combined) { paths.append(combined) }
    }
    return paths.filter { !["amount", "pressureAmount", "string", "catchUp"].contains($0) }
  }
  func promoted(_ path: String) -> Bool {
    applicable(path) && pinned.contains(path)
  }
  func applicable(_ path: String) -> Bool {
    switch path {
    case "grain": return !brushes && shell.current.brush == "Pencil"
    case "strength", "carry", "allLayers":
      return ["Smudge", "Blender"].contains(shell.current.brush)
    case "pigment": return shell.current.brush == "Blender"
    case "spokes": return shell.current.values["symmetry"] == 4
    case "flow", "rate", "spray": return shell.current.brush == "Airbrush"
    case "antialias", "hardness": return ["Round", "Eraser"].contains(shell.current.brush)
    default: return true
    }
  }
  func layoutModes(_ y: inout CGFloat, _ visible: Bool) {
    let show = visible && shell.current.brush != "Eraser"
    for i in toolCount..<names.count {
      let b = choices[i]
      b.isHidden = !show
      let x = shell.dockContent - pad - CGFloat(names.count - i) * 28
      shell.left.place(b, x, y + 2, 28, 28)
    }
    if show { y += 32 }
  }
  func layout(_ y: inout CGFloat, _ visible: Bool) {
    let s = shell
    let heading = s.headers["Brush options"]!.frame
    s.left.place(open, s.dockContent - pad - small, heading.midY - small / 2, small, small)
    for (i, b) in choices.prefix(toolCount).enumerated() {
      b.isHidden = !visible
      s.left.place(b, pad + CGFloat(i) * 34, y, 28, 28)
    }
    if visible { y += 34 }
    if !dynamics.isHidden { positionDynamics() }
    if panel.isHidden { return }
    let width = size("flyoutWidth")
    let h = s.root.bounds.height - strip - bar
    s.root.place(panel, s.leftWidth, strip, width, h)
    panel.place(title, pad, 9, width - 50, 20)
    panel.place(dismiss, width - 34, 4, 24, 24)
    panel.place(image, (width - 260) / 2, 32, 260, 88)
    if rows(group).isEmpty { group = 0 }
    var count = 0
    let tabWidth = (width - 2 * pad - gap) / 2
    for (i, tab) in tabs.enumerated() {
      let indices = rows(i)
      tab.isHidden = indices.isEmpty
      if tab.isHidden { continue }
      tab.toolTip = indices.map { copies[$0].name.stringValue }.joined(separator: ", ")
      tab.setAccessibilityValue(i == group ? 1 : 0)
      s.style(tab, i == group)
      let lastSingle = i == tabs.count - 1 && count % 2 == 0
      panel.place(
        tab, pad + CGFloat(count % 2) * (tabWidth + gap), 124 + CGFloat(count / 2) * 34,
        lastSingle ? width - 2 * pad : tabWidth,
        30)
      count += 1
    }
    let start = 124 + CGFloat((count + 1) / 2) * 34
    let scrollY = start + 6
    panel.place(scroll, 1, scrollY, width - 2, max(0, h - scrollY - 1))
    let indices = rows(group)
    let graph = groups[group].paths.contains("bend")
    if !brushes { for v in [curve as NSView, caption, reset] { v.isHidden = !graph } }
    for (i, v) in copies.enumerated() {
      v.isHidden = !indices.contains(i)
      eyes[i].isHidden = v.isHidden
    }
    for heading in smoothingHeaders.values { heading.isHidden = true }
    var top: CGFloat = 0
    for i in indices {
      let v = copies[i]
      if let heading = smoothingHeaders[v.path] {
        if top > 0 { top += 12 }
        heading.isHidden = false
        heading.font = .systemFont(ofSize: 14, weight: .semibold)
        heading.textColor = s.color("text")
        content.place(heading, pad + 2, top + 3, width - 2 * pad - 4, 20)
        top += 28
      }
      if v.path == "bend" {
        content.place(caption, pad, top + 9, 160, 18)
        content.place(reset, width - pad - 60, top + 4, 60, 24)
        content.place(curve, (width - 180) / 2, top + 34, 180, 180)
        top += 222
      }
      content.place(eyes[i], 8, top + 2, 24, 24)
      content.place(v, 38, top, width - 58, row)
      top += row + 3
    }
    content.frame = NSRect(
      x: 0, y: 0, width: width - 2, height: max(scroll.contentSize.height, top + 10))
  }
  func toggle() {
    if !panel.isHidden {
      close()
      return
    }
    panel.isHidden = false
    shell.window.makeFirstResponder(dismiss)
    refresh()
    shell.layout()
  }
  func close() {
    closeDynamics()
    panel.isHidden = true
    shell.window.makeFirstResponder(open)
  }
  func refresh() {
    let s = shell
    let state = s.current
    s.style(open, false)
    for (i, b) in choices.enumerated() {
      b.image = s.icon(names[i].lowercased())
      if vectorMode && ["Smudge", "Blender"].contains(names[i]) {
        b.isEnabled = state.values["ink.target"] != 1
        b.toolTip = b.isEnabled ? names[i] : "Needs pixels to sample. Choose a paint layer."
      }
      s.style(
        b,
        state.values["pen.eraser"] == 1
          ? names[i] == "Eraser"
          : i < toolCount ? state.brush == names[i] : (i == names.count - 1) == state.eraseWith)
    }
    if brushes { refreshDynamics() }
    if panel.isHidden && dynamics.isHidden { return }
    title.stringValue = state.brush.uppercased() + " SETTINGS"
    if let size = state.values["size"], size > 48 {
      title.stringValue += " · Preview " + String(Int((4800 / size).rounded())) + "%"
    }
    title.textColor = s.color("text")
    caption.textColor = s.color(brushes ? "text" : "textMuted")
    panel.layer?.backgroundColor = s.color("panelRaised").cgColor
    panel.layer?.borderColor = s.color("border").cgColor
    dismiss.image = s.icon("close")
    s.style(dismiss, false)
    s.style(reset, false)
    let values = state.values
    curve.low = (values["low"] ?? 0) / 100
    curve.high = (values["high"] ?? 100) / 100
    curve.bend = (values["bend"] ?? 0) / 100
    curve.ink = s.color("accent")
    curve.grid = s.color("border")
    curve.needsDisplay = true
    for v in copies + (brushes ? [sensor, bend, minimum] : []) {
      v.name.textColor = s.color("textMuted")
      v.field.textColor = s.color("text")
      v.field.drawsBackground = false
      v.field.layer?.backgroundColor = s.color("bg").cgColor
      v.field.layer?.borderColor = s.color("border").cgColor
      v.slider.trackFillColor = s.color("accent")
      v.showBrushValues(values)
    }
    if panel.isHidden { return }
    for (i, v) in copies.enumerated() {
      eyes[i].image = s.icon(promoted(v.path) ? "eye" : "eyeOff")
    }
    let stamp =
      state.brush + state.fg + String(state.eraseWith)
      + String(describing: copies.map { values[$0.path] ?? 0 })
      + "|\(values["amount"] ?? 0)|\(values["pressureAmount"] ?? 0)"
      + "|\(values["minimum"] ?? 0)|\(curve.low)|\(curve.high)|\(curve.bend)"
      + String(describing: state.drivers)
    if stamp != previewKey {
      previewKey = stamp
      image.image = s.client.preview()
    }
  }
}

extension BrushEditor {
  func showDynamics(_ index: Int, _ button: Button) {
    shell.window.makeFirstResponder(button)
    shell.set("output", String(index), .end)
    guard shell.current.values["output"] == Double(index) else { return }
    anchor = button
    editingBrush = shell.current.brush
    dynamics.isHidden = false
    if dynamics.superview == nil {
      shell.root.addSubview(dynamics, positioned: .above, relativeTo: nil)
    }
    refresh()
    positionDynamics()
    shell.window.makeFirstResponder(closeDynamicsButton)
  }

  func closeDynamics() {
    guard !dynamics.isHidden else { return }
    dynamics.isHidden = true
    shell.window.makeFirstResponder(anchor)
    anchor = nil
  }

  func positionDynamics() {
    guard let anchor, !anchor.isHiddenOrHasHiddenAncestor else {
      closeDynamics()
      return
    }
    let r = shell.root.convert(anchor.bounds, from: anchor)
    let w: CGFloat = 280
    let isSize = shell.current.values["output"] == 0
    let h: CGFloat = isSize ? 384 : 346
    let x = min(
      shell.root.bounds.width - w - pad, (panel.isHidden ? shell.leftWidth : panel.frame.maxX) + 6)
    let y = max(strip, min(shell.root.bounds.height - bar - h, r.midY - 46))
    shell.root.place(dynamics, x, y, w, h)
    dynamics.place(caption, 14, 10, w - 52, 20)
    dynamics.place(closeDynamicsButton, w - 36, 8, 24, 24)
    dynamics.place(sensor, 14, 42, w - 28, row)
    dynamics.place(curve, (w - 190) / 2, 80, 190, 190)
    dynamics.place(bend, 14, 280, w - 28, row)
    dynamics.place(reset, w - 70, 310, 56, 24)
    minimum.isHidden = !isSize
    if isSize { dynamics.place(minimum, 14, 344, w - 28, row) }
  }

  func refreshDynamics() {
    let s = shell
    for row in s.settings + copies {
      guard let b = row.dynamics, let i = properties.firstIndex(of: row.path),
        s.current.drivers.indices.contains(i)
      else { continue }
      let source = s.current.drivers[i].source
      let active = source != 0
      b.title = active ? "DYN ✓" : "DYN"
      b.toolTip = propertyNames[i] + " dynamics · " + sensor.popup.itemTitles[source]
      b.setAccessibilityLabel(b.toolTip)
      s.style(b, active)
      if !active {
        b.layer?.borderWidth = 1
        b.layer?.borderColor = s.color("border").cgColor
        b.contentTintColor = s.color("textMuted")
      }
    }
    guard !dynamics.isHidden else { return }
    guard editingBrush == s.current.brush, let value = s.current.values["output"] else {
      closeDynamics()
      return
    }
    caption.stringValue = propertyNames[Int(value)] + " dynamics"
    caption.font = .systemFont(ofSize: 14, weight: .semibold)
    dynamics.layer?.backgroundColor = s.color("panelRaised").cgColor
    dynamics.layer?.borderColor = s.color("border").cgColor
    closeDynamicsButton.image = s.icon("close")
    s.style(closeDynamicsButton, false)
  }
}
