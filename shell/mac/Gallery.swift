import Cocoa

// Standalone instances of the controls, with no document mutations.
@MainActor final class Gallery: NSObject {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 510, height: 510), styleMask: [.titled, .closable],
    backing: .buffered, defer: false)
  let root = Box(), sample = Box(), sizeField = label()
  let width = Drag(), log = NSTextView(), theme = Button("Dark") {}, disabled = Button("Disable") {}
  let examples = [
    Setting("Size", "size", 1, 300, "px"), Setting("Bend", "bend", -100, 100, "%"),
    Setting("Position", "smoothing", choices: ["None", "Basic", "Pulled string"]),
    Setting("End taper", "endTaper"),
  ]
  let brush = Button("") {}, eraser = Button("") {},
    layer = Button("Long layer name that exceeds the available row width") {}, eye = Button("") {}
  let hexField = Field()
  var enabled = true
  unowned let shell: Shell
  init(_ shell: Shell) {
    self.shell = shell
    super.init()
    window.title = "Studio · Control gallery"
    window.isReleasedWhenClosed = false
    window.contentView = root
    for (i, n) in [210, 260, 320, 380].enumerated() {
      let b = Button(String(n)) { [weak self] in self?.resize(n) }
      root.place(b, 12 + CGFloat(i) * 54, 10, 50, 28)
    }
    root.place(theme, 266, 10, 100, 28)
    root.place(disabled, 370, 10, 112, 28)
    theme.click = { [weak self] in self?.switchTheme() }
    disabled.click = { [weak self] in self?.toggle() }
    root.place(width, 16, 44, 360, 24)
    root.place(sizeField, 390, 48, 95, 20)
    width.minValue = 180
    width.maxValue = 480
    width.change = { [weak self] n, _ in self?.resize(Int(n)) }
    root.addSubview(sample)
    for (i, s) in examples.enumerated() {
      sample.place(s, 0, 40 + CGFloat(i) * row, 220, row)
      s.show([300, -100, 2, 1][i])
      s.send = { [weak self, weak s] n, phase in
        s?.show(n)
        self?.event("\(s?.path ?? "")  \(phase)  \(n)")
      }
    }
    sample.place(brush, 0, 4, 28, 28)
    sample.place(eraser, 34, 4, 28, 28)
    sample.place(hexField, 80, 6, 72, 24)
    brush.click = { [weak self] in self?.event("Brush") }
    eraser.click = { [weak self] in self?.event("Eraser") }
    hexField.stringValue = "#FFFFFF"
    hexField.submit = { [weak self] in self?.event("Color " + $0) }
    layer.cell?.lineBreakMode = .byTruncatingTail
    layer.click = { [weak self] in self?.event("Layer") }
    eye.click = { [weak self] in self?.event("Visibility") }
    sample.place(eye, 0, 170, 20, 20)
    sample.place(layer, 24, 160, 180, 40)
    let scroll = NSScrollView()
    root.place(scroll, 14, 308, 482, 188)
    log.isEditable = false
    log.isVerticallyResizable = true
    log.autoresizingMask = [.width]
    log.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    scroll.hasVerticalScroller = true
    scroll.documentView = log
    resize(210)
    style()
  }
  func event(_ text: String) {
    log.string += text + "\n"
    log.scrollToEndOfDocument(nil)
  }
  func resize(_ n: Int) {
    width.doubleValue = Double(n)
    sizeField.stringValue = "\(n) pt"
    sample.frame = NSRect(x: 14, y: 86, width: n, height: 210)
    for s in examples { s.frame.size.width = CGFloat(n) }
    layer.frame.size.width = CGFloat(n) - 24
    sample.layoutSubtreeIfNeeded()
    event("Width \(n)")
  }
  func toggle() {
    enabled.toggle()
    disabled.title = enabled ? "Disable" : "Enable"
    for s in examples { for case let c as NSControl in s.subviews { c.isEnabled = enabled } }
    for c in [brush, eraser, layer, eye, hexField] as [NSControl] { c.isEnabled = enabled }
    event("Enabled \(enabled)")
  }
  func switchTheme() {
    shell.run(shell.palette["panel"] == "#22262e" ? "view.themeLight" : "view.themeDark")
    style()
    event("Theme " + shell.theme)
  }
  func style() {
    window.appearance = shell.window.appearance
    root.layer?.backgroundColor = shell.color("bg").cgColor
    sample.layer?.backgroundColor = shell.color("panel").cgColor
    theme.title = shell.palette["panel"] == "#22262e" ? "Light" : "Dark"
    for b in [brush, eraser, layer, eye] { shell.style(b, b === brush) }
    brush.image = shell.icon("brush")
    eraser.image = shell.icon("eraser")
    eye.image = shell.icon("eye")
  }
  func check() {
    for _ in 0..<2 {
      switchTheme()
      for n in [210, 260, 320, 380, 255] {
        resize(n)
        precondition(examples[0].field.frame.maxX == CGFloat(n))
      }
      toggle()
      precondition(!brush.isEnabled)
      toggle()
    }
    brush.performClick(nil)
    precondition(log.string.contains("Brush"))
  }
}
extension Shell {
  package func showGallery() {
    gallery = Gallery(self)
    gallery?.window.center()
    gallery?.window.makeKeyAndOrderFront(nil)
  }
}
