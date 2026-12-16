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
  let title = label(), caption = label("Pressure curve"), open = Button("Settings…") {},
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
    ("Stroke", ["spacing", "scatter", "minimum", "taper", "endTaper"]),
    ("Tip & texture", ["shape", "follow", "baseAngle", "texture", "textureScale", "grain"]),
    ("Smoothing", ["smoothing", "amount", "pressureMode", "pressureAmount", "string", "catchUp"]),
    ("Dynamics", ["output", "source", "bend"]),
    ("Symmetry", ["symmetry", "spokes"]),
  ]
  var tabs = [Button]()
  var group = 0
  let hint = label("", small: true)
  let mappingArrow = label("←")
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
    mappingArrow.font = .systemFont(ofSize: 20, weight: .medium)
    mappingArrow.alignment = .center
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
      "output": "Characteristic", "amount": "Position amt.", "pressureMode": "Pressure",
      "pressureAmount": "Pressure amt.", "baseAngle": "Tip angle",
    ]
    for source in s.settings {
      let path = source.path
      let title = labels[path] ?? source.name.stringValue
      let duplicate = Setting(
        title, path, source.slider.minValue, source.slider.maxValue, source.unit,
        choices: source.popup.itemTitles)
      duplicate.labelWidth = 90
      duplicate.stackedMenu = path == "source" || path == "output"
      if duplicate.stackedMenu { duplicate.popup.toolTip = title }
      duplicate.send = source.send
      copies.append(duplicate)
      let b = Button("") { [weak self] in
        guard let self else { return }
        var list = self.shell.store.stringArray(forKey: self.key) ?? self.defaults
        if list.contains(path) { list.removeAll { $0 == path } } else { list.append(path) }
        self.shell.store.set(list, forKey: self.key)
        self.shell.refresh()
      }
      b.toolTip = "Show " + title + " in dock"
      b.setAccessibilityLabel(b.toolTip)
      eyes.append(b)
      content.addSubview(duplicate)
      content.addSubview(b)
    }
  }
  func promoted(_ path: String) -> Bool {
    applicable(path) && (shell.store.stringArray(forKey: key) ?? defaults).contains(path)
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
  func layout(_ y: inout CGFloat, _ visible: Bool) {
    let s = shell
    let w = s.dockContent - 2 * pad
    let heading = s.headers["Brush options"]!.frame
    s.left.place(open, s.dockContent - pad - 76, heading.midY - 12, 76, 24)
    for (i, b) in choices.enumerated() {
      b.isHidden = !visible || (i >= toolCount && s.current.brush == "Eraser")
      let x = i < toolCount ? CGFloat(i) * 34 : w - Double(names.count - i) * 28
      s.left.place(b, pad + x, y + (brushes && i >= toolCount ? 32 : 0), 28, 28)
    }
    if visible { y += brushes ? 66 : 34 }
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
      panel.place(
        tab, pad + CGFloat(count % 2) * (tabWidth + gap), 124 + CGFloat(count / 2) * 34, tabWidth,
        30)
      count += 1
    }
    let start = 124 + CGFloat((count + 1) / 2) * 34
    panel.place(hint, pad, start + 4, width - 2 * pad, 18)
    hint.textColor = s.color("textMuted")
    hint.stringValue =
      groups[group].paths.contains("bend")
      ? "Drag the two dots to set the curve limits."
      : "Use the eye to show a setting in the dock."
    let scrollY = start + 30
    panel.place(scroll, 1, scrollY, width - 2, max(0, h - scrollY - 1))
    let indices = rows(group)
    let graph = groups[group].paths.contains("bend")
    for v in [curve as NSView, caption, reset] { v.isHidden = !graph }
    for (i, v) in copies.enumerated() {
      v.isHidden = !indices.contains(i)
      eyes[i].isHidden = v.isHidden
    }
    var top: CGFloat = 0
    mappingArrow.isHidden = !graph || !brushes
    if !mappingArrow.isHidden {
      let arrowWidth: CGFloat = 28
      let menuWidth = (width - 2 * pad - 2 - arrowWidth) / 2
      mappingArrow.textColor = s.color("text")
      content.place(mappingArrow, pad + menuWidth, 25, arrowWidth, 26)
      for i in indices where copies[i].stackedMenu {
        let x = copies[i].path == "output" ? pad : pad + menuWidth + arrowWidth
        content.place(copies[i], x, 0, menuWidth, 54)
        content.place(eyes[i], x + menuWidth - 24, 0, 24, 24)
      }
      top = 58
    }
    for i in indices where !copies[i].stackedMenu {
      let v = copies[i]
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
    if panel.isHidden { return }
    title.stringValue = state.brush.uppercased() + " SETTINGS"
    if let size = state.values["size"], size > 48 {
      title.stringValue += " · Preview " + String(Int((4800 / size).rounded())) + "%"
    }
    title.textColor = s.color("text")
    if brushes {
      let index = Int(state.values["output"] ?? 0)
      caption.stringValue =
        ["Size", "Opacity", "Flow", "Angle", "Scatter", "Strength"][index] + " curve"
    }
    caption.textColor = s.color("textMuted")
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
    for (i, v) in copies.enumerated() {
      v.name.textColor = s.color("textMuted")
      v.field.textColor = s.color("text")
      v.field.drawsBackground = false
      v.field.layer?.backgroundColor = s.color("bg").cgColor
      v.field.layer?.borderColor = s.color("border").cgColor
      v.slider.trackFillColor = s.color("accent")
      v.show(values[v.path] ?? 0)
      eyes[i].image = s.icon(promoted(v.path) ? "eye" : "eyeOff")
    }
    let stamp =
      state.brush + state.fg + String(state.eraseWith)
      + String(describing: copies.map { values[$0.path] ?? 0 })
      + "|\(curve.low)|\(curve.high)"
    if stamp != previewKey {
      previewKey = stamp
      image.image = s.client.preview()
    }
  }
}
