import Cocoa
import Core

let tokens = read("tokens.json")
let commands = read("commands.json")
let artwork = read("icons.json")
package let editingMode =
  CommandLine.arguments.contains("--editing")
  || Bundle.main.object(forInfoDictionaryKey: "EditingMode") as? Bool == true
package let vectorMode =
  editingMode || CommandLine.arguments.contains("--vectors")
  || Bundle.main.object(forInfoDictionaryKey: "VectorsMode") as? Bool == true
let vectorButtons = vectorMode ? ["layer.newVector"] : []
package let fileMode =
  vectorMode || CommandLine.arguments.contains("--documents")
  || Bundle.main.object(forInfoDictionaryKey: "DocumentsMode") as? Bool == true
package let tabMode =
  fileMode || CommandLine.arguments.contains("--tabs")
  || Bundle.main.object(forInfoDictionaryKey: "TabsMode") as? Bool == true
package let selections =
  tabMode || CommandLine.arguments.contains("--selections")
  || Bundle.main.object(forInfoDictionaryKey: "SelectionsMode") as? Bool == true
let editTools = editingMode ? ["tool.shape", "tool.object", "tool.controlPoint"] : []
let regionTools = (selections ? ["tool.select", "tool.fill", "tool.move"] : []) + editTools
package let brushes =
  selections || CommandLine.arguments.contains("--brushes")
  || Bundle.main.object(forInfoDictionaryKey: "BrushesMode") as? Bool == true
package let depth =
  brushes || CommandLine.arguments.contains("--depth")
  || Bundle.main.object(forInfoDictionaryKey: "DepthMode") as? Bool == true
package let painting =
  depth || CommandLine.arguments.contains("--painting")
  || Bundle.main.object(forInfoDictionaryKey: "PaintingMode") as? Bool == true
let table = (commands["commands"] as! [JSON]).filter {
  $0["stage"] as? String == "2A"
    || (painting && $0["stage"] as? String == "2B") || (depth && $0["stage"] as? String == "3A")
    || (selections && $0["stage"] as? String == "3C") || (tabMode && $0["stage"] as? String == "4A")
    || (fileMode && $0["stage"] as? String == "4B")
    || (vectorMode && $0["stage"] as? String == "5A")
    || (editingMode && $0["stage"] as? String == "5B")
}
func number(_ path: String) -> CGFloat {
  var node: Any = tokens
  for key in path.split(separator: ".") { node = (node as! JSON)[String(key)]! }
  return CGFloat((node as! NSNumber).doubleValue)
}
func size(_ key: String) -> CGFloat { number("controls." + key) }
let pad = number("spacing.dockPadding")
let gap = number("spacing.gap")
let row = size("settingRow")
let header = size("sectionHeader")
let small = size("smallIconButton")
let minLeft = number("regions.leftDock.width")
let minRight = number("regions.rightDock.width")
let strip = number("regions.tabStrip.height")
let bar = number("regions.statusBar.height")
func hex(_ s: String) -> NSColor {
  let n = Int(s.dropFirst(), radix: 16) ?? 0
  return NSColor(
    srgbRed: Double(n >> 16) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255,
    alpha: 1)
}
func label(_ text: String = "", small: Bool = false) -> NSTextField {
  let l = NSTextField(labelWithString: text)
  l.lineBreakMode = .byTruncatingTail
  l.font = .monospacedDigitSystemFont(
    ofSize: number(small ? "text.small" : "text.body"), weight: .regular)
  return l
}
class Box: NSView {
  override var isFlipped: Bool { true }
  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
  }
  required init?(coder: NSCoder) { fatalError() }
}
extension NSView {
  func place(_ v: NSView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
    if v.superview !== self { addSubview(v) }
    v.frame = NSRect(x: x, y: y, width: w, height: h)
  }
}
final class Button: NSButton {
  var click: () -> Void = {}
  var hover: NSColor?, rest: NSColor?
  var startDrag: ((NSEvent) -> Void)?
  var double: (() -> Void)?
  var context: (() -> Void)?
  init(_ title: String = "", _ handler: @escaping () -> Void) {
    super.init(frame: .zero)
    self.title = title
    click = handler
    isBordered = false
    wantsLayer = true
    layer?.cornerRadius = number("spacing.radius")
    target = self
    action = #selector(invoke)
    font = .systemFont(ofSize: number("text.body"))
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc func invoke() { click() }
  override func mouseDown(with e: NSEvent) {
    if e.clickCount == 2, let double {
      double()
      return
    }
    if let context {
      let start = e.timestamp
      while let next = window?.nextEvent(
        matching: [.leftMouseUp, .leftMouseDragged], until: Date(timeIntervalSinceNow: 0.5),
        inMode: .eventTracking, dequeue: true)
      {
        if let startDrag, next.type == .leftMouseDragged,
          hypot(
            next.locationInWindow.x - e.locationInWindow.x,
            next.locationInWindow.y - e.locationInWindow.y) >= 4
        {
          startDrag(next)
          return
        }
        if next.timestamp - start >= 0.5 {
          context()
          return
        }
        if next.type == .leftMouseUp {
          if bounds.contains(convert(next.locationInWindow, from: nil)) { click() }
          return
        }
      }
      context()
      return
    }
    super.mouseDown(with: e)
  }
  override func rightMouseDown(with e: NSEvent) { context?() }
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for t in trackingAreas where t.owner as? Button === self { removeTrackingArea(t) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
        owner: self, userInfo: nil))
  }
  override func mouseEntered(with event: NSEvent) {
    if let hover { layer?.backgroundColor = hover.cgColor }
  }
  override func mouseExited(with event: NSEvent) {
    if let rest { layer?.backgroundColor = rest.cgColor }
  }
}
private final class ValueCell: NSTextFieldCell {
  override func drawingRect(forBounds rect: NSRect) -> NSRect {
    var r = super.drawingRect(forBounds: rect)
    let h = min(r.height, ceil(cellSize.height))
    r.origin.y = floor(r.midY - h / 2)
    r.size.height = h
    return r
  }
}
final class Field: NSTextField {
  override class var cellClass: AnyClass? {
    get { ValueCell.self }
    set {}
  }
  var submit: (String) -> Void = { _ in }
  var reset: (() -> Void)?
  init() {
    super.init(frame: .zero)
    target = self
    action = #selector(done)
    alignment = .center
    usesSingleLineMode = true
    font = .monospacedDigitSystemFont(ofSize: number("text.body"), weight: .regular)
    isBezeled = false
    isBordered = false
    wantsLayer = true
    layer?.cornerRadius = number("spacing.radius")
    layer?.borderWidth = 1
    cell?.sendsActionOnEndEditing = true
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc func done() { submit(stringValue) }
  override func mouseDown(with e: NSEvent) {
    if e.clickCount == 2, let reset { reset() } else { super.mouseDown(with: e) }
  }
}
package enum Phase { case begin, change, end }
final class Drag: NSSlider {
  var change: (Double, Phase) -> Void = { _, _ in }
  var dragging = false
  init() {
    super.init(frame: .zero)
    controlSize = .small
    isContinuous = true
    target = self
    action = #selector(update)
  }
  required init?(coder: NSCoder) { fatalError() }
  override func mouseDown(with event: NSEvent) {
    dragging = true
    change(doubleValue, .begin)
    super.mouseDown(with: event)
    dragging = false
    change(doubleValue, .end)
  }
  @objc func update() { change(doubleValue, dragging ? .change : .end) }
}
final class Setting: Box {
  let name: NSTextField, slider = Drag(), field = Field(), popup = NSPopUpButton(),
    check = NSButton(checkboxWithTitle: "", target: nil, action: nil)
  let path: String, unit: String
  var labelWidth = size("settingLabel")
  var stackedMenu = false
  var send: (Double, Phase) -> Void = { _, _ in }
  init(
    _ title: String, _ key: String, _ lo: Double = 0, _ hi: Double = 100, _ suffix: String = "",
    choices: [String] = []
  ) {
    path = key
    unit = suffix
    name = label(title)
    name.toolTip = title
    super.init(frame: .zero)
    let x = size("settingLabel") + gap
    let w = minLeft - pad * 2
    let fw = size("numberField.width")
    let h = size("height")
    place(name, 0, 6, x - gap, 18)
    if !choices.isEmpty {
      popup.addItems(withTitles: choices)
      popup.controlSize = .small
      popup.target = self
      popup.action = #selector(pick)
      place(popup, x, 2, w - x, h)
    } else if ["endTaper", "spray", "allLayers", "catchUp"].contains(key) {
      check.target = self
      check.action = #selector(pick)
      place(check, x, 2, 24, h)
    } else {
      slider.minValue = lo
      slider.maxValue = hi
      place(slider, x, 2, w - fw - gap - x, h)
      place(field, w - fw, 2, fw, h)
      slider.change = { [weak self] value, phase in self?.send(value.rounded(), phase) }
      field.submit = { [weak self] text in
        guard let self else { return }
        let n =
          Double(text.trimmingCharacters(in: CharacterSet(charactersIn: " %°px")))
          ?? self.slider.doubleValue
        self.send(n.isFinite ? min(hi, max(lo, n.rounded())) : self.slider.doubleValue, .end)
      }
    }
    for v in [slider as NSControl, field, popup, check] { v.setAccessibilityLabel(title) }
  }
  required init?(coder: NSCoder) { fatalError() }
  @objc func pick() {
    send(
      ["endTaper", "spray", "allLayers", "catchUp"].contains(path)
        ? (check.state == .on ? 1 : 0) : Double(popup.indexOfSelectedItem), .end)
  }
  override func layout() {
    super.layout()
    if stackedMenu {
      name.frame = NSRect(x: 2, y: 3, width: bounds.width - 26, height: 18)
      popup.frame = NSRect(x: 0, y: 26, width: bounds.width, height: size("height"))
      return
    }
    let x = labelWidth + gap
    name.frame.size.width = labelWidth
    for v in [slider as NSView, popup, check] { v.frame.origin.x = x }
    let w = bounds.width
    let fw = size("numberField.width")
    guard w > x + fw + gap else { return }
    slider.frame.size.width = w - fw - gap - x
    field.frame.origin.x = w - fw
    popup.frame.size.width = w - x
  }
  func show(_ n: Double) {
    if popup.superview != nil {
      popup.selectItem(at: Int(n))
    } else if check.superview != nil {
      check.state = n > 0 ? .on : .off
    } else {
      if !slider.dragging { slider.doubleValue = n }
      if field.currentEditor() == nil { field.stringValue = String(Int(n.rounded())) + unit }
    }
  }
}
