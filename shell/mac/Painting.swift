import Cocoa

let zoomLevels: [Double] = [0.25, 1 / 3, 0.5, 2 / 3, 1, 1.5, 2, 3, 4, 8]
private final class Grip: NSView {
  var context: () -> Void = {}
  override func rightMouseDown(with event: NSEvent) { context() }
  var startDrag: ((NSEvent) -> Void)?
  override func mouseDown(with event: NSEvent) { startDrag?(event) }
  override func draw(_ dirtyRect: NSRect) {
    NSColor.secondaryLabelColor.setFill()
    for i in -1...1 { NSRect(x: 2, y: bounds.midY + CGFloat(i * 3), width: 8, height: 1).fill() }
  }
}
private final class KeyList: NSObject, NSSearchFieldDelegate {
  let search = NSSearchField(), output = NSTextView(),
    view = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 310))
  override init() {
    super.init()
    search.delegate = self
    search.placeholderString = "Find a command or shortcut"
    view.place(search, 0, 280, 400, 28)
    let scroll = NSScrollView()
    view.place(scroll, 0, 0, 400, 270)
    scroll.hasVerticalScroller = true
    output.isEditable = false
    output.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    output.isVerticallyResizable = true
    output.autoresizingMask = [.width]
    scroll.documentView = output
    update()
  }
  func control(_ control: NSControl, textView: NSTextView, doCommandBy command: Selector) -> Bool {
    guard command == #selector(NSResponder.cancelOperation(_:)),
      let sheet = search.window, let owner = sheet.sheetParent
    else { return false }
    owner.endSheet(sheet, returnCode: .cancel)
    return true
  }
  func controlTextDidChange(_ obj: Notification) { update() }
  func update() {
    output.string = table.map { c in
      let keys = (c["keys"] as! [String]).joined(separator: ", ").replacingOccurrences(
        of: "Ctrl+", with: "⌘")
      return (c["label"] as! String).padding(toLength: 31, withPad: " ", startingAt: 0) + keys
    }.filter {
      search.stringValue.isEmpty || $0.localizedCaseInsensitiveContains(search.stringValue)
    }.joined(separator: "\n")
  }
}
extension Shell {
  @objc func chooseZoom() {
    let i = zoomMenu.indexOfSelectedItem
    if zoomLevels.indices.contains(i) { set("view.zoom", String(zoomLevels[i]), .end) }
  }
  func renameSelected() {
    let a = NSAlert()
    let name = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    name.stringValue = current.layers[current.selected].name
    a.messageText = "Rename layer"
    a.accessoryView = name
    a.window.initialFirstResponder = name
    a.addButton(withTitle: "Rename")
    a.addButton(withTitle: "Cancel")
    a.beginSheetModal(for: window) { [weak self] response in
      if response == .alertFirstButtonReturn { self?.set("layer.name", name.stringValue, .end) }
    }
  }
  func shortcuts() {
    let list = KeyList()
    let a = NSAlert()
    a.messageText = "Keyboard shortcuts"
    a.accessoryView = list.view
    a.addButton(withTitle: "Done").keyEquivalent = "\u{1b}"
    a.window.initialFirstResponder = list.search
    a.beginSheetModal(for: window) { [weak self, list] _ in
      list.search.delegate = nil
      if let self { self.window.makeFirstResponder(self.client.canvas) }
    }
  }
  func layerTools(_ i: Int, _ y: CGFloat, _ eye: Button) {
    if rowTools.count == 4 * i {
      let grip = Grip()
      grip.toolTip = "Drag to reorder"
      grip.setAccessibilityLabel(grip.toolTip)
      grip.context = { [weak self] in self?.layerMenu(i) }
      grip.startDrag = { [weak self] event in self?.trackLayer(i, event) }
      layers[i].startDrag = grip.startDrag
      layers[i].toolTip = depth ? "Drag onto a folder to move inside" : "Drag to reorder"
      let lock = Button("") { [weak self] in
        self?.set("layer.current", String(i), .end)
        self?.run("layer.toggleLock")
      }
      let alpha = Button("") { [weak self] in
        self?.set("layer.current", String(i), .end)
        self?.run("layer.alphaLock")
      }
      let thumb = Button("") { [weak self] in self?.set("layer.current", String(i), .end) }
      thumb.startDrag = grip.startDrag
      for b in [lock, alpha, thumb] { b.context = { [weak self] in self?.layerMenu(i) } }
      rowTools += [grip, lock, alpha, thumb]
    }
    let start = i * 4
    let lock = rowTools[start + 1] as! Button
    let alpha = rowTools[start + 2] as! Button
    let thumb = rowTools[start + 3] as! Button
    let (locked, clipped) = current.locks[i]
    rows.place(rowTools[start], 1, y, 12, 40)
    rows.place(eye, 13, y + 10, 20, 20)
    rows.place(lock, 33, y + 10, 20, 20)
    rows.place(alpha, 53, y + 10, 20, 20)
    rows.place(thumb, 78 + layerIndent(i), y + 5, thumbWidth(i), 30)
    lock.image = icon(locked ? "lock" : "unlock")
    alpha.image = icon("alphaLock")
    style(lock, locked)
    style(alpha, clipped)
    lock.toolTip = locked ? "Unlock" : "Lock"
    alpha.toolTip = clipped ? "Unlock transparency" : "Alpha lock · Preserve transparency"
    thumb.image = client.thumbnail(i)
    thumb.toolTip = current.layers[i].name
    let board = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
      NSColor.white.setFill()
      rect.fill()
      NSColor(white: 0.8, alpha: 1).setFill()
      NSRect(x: 0, y: 0, width: 4, height: 4).fill()
      NSRect(x: 4, y: 4, width: 4, height: 4).fill()
      return true
    }
    thumb.layer?.backgroundColor = NSColor(patternImage: board).cgColor
    for b in [thumb, lock, alpha] { b.setAccessibilityLabel(b.toolTip) }
  }
}

extension Shell {
  func thumbWidth(_ i: Int) -> CGFloat {
    if depth && current.nodes[i].mask != nil && rows.frame.width < 265 { return 26 }
    return 40
  }
  func layerInset(_ i: Int) -> CGFloat {
    (current.nodes[i].mask == nil ? 126 : 112 + thumbWidth(i)) + layerIndent(i)
  }
  func layerIndent(_ i: Int) -> CGFloat {
    guard depth else { return 0 }
    var parent = current.nodes[i].parent
    var offset: CGFloat = 0
    while let id = parent, offset < 48, let node = current.nodes.first(where: { $0.id == id }) {
      offset += 16
      parent = node.parent
    }
    return max(
      0,
      min(
        offset, rows.frame.width - (current.nodes[i].mask == nil ? 126 : 112 + thumbWidth(i)) - 79))
  }
  // Resolve against actual row frames. A folded branch has no hit targets.
  func dropRow(_ source: Int, _ point: NSPoint) -> Int? {
    guard rows.visibleRect.contains(point),
      let target = current.layers.indices.first(where: {
        !layers[$0].isHidden && layers[$0].frame.contains(point)
      }),
      target != source
    else { return nil }
    if depth && current.nodes[source].group {
      var parent = current.nodes[target].parent
      while let id = parent {
        if id == current.nodes[source].id { return nil }
        parent = current.nodes.first(where: { $0.id == id })?.parent
      }
    }
    return target
  }
  func trackLayer(_ source: Int, _ first: NSEvent) {
    let marker = CALayer()
    marker.borderColor = color("accent").cgColor
    marker.borderWidth = 2
    marker.zPosition = 100
    marker.backgroundColor = color("accent").withAlphaComponent(0.14).cgColor
    rows.layer?.addSublayer(marker)
    defer { marker.removeFromSuperlayer() }
    var event = first
    while true {
      if event.type == .leftMouseDragged { rows.autoscroll(with: event) }
      let target = dropRow(source, rows.convert(event.locationInWindow, from: nil))
      if event.type == .leftMouseUp {
        guard let target else { return }
        if depth && current.nodes[target].group {
          depthPanel.collapsed.remove(current.nodes[target].id)
        }
        set("layer.current", String(source), .end)
        guard current.selected == source else { return }
        set("layer.move", String(target), .end)
        return
      }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      marker.isHidden = target == nil
      if let target {
        let frame = layers[target].frame
        if depth && current.nodes[target].group {
          marker.frame = frame.insetBy(dx: 1, dy: 1)
        } else {
          marker.frame = NSRect(
            x: 0, y: target > source ? frame.minY : frame.maxY - 3, width: frame.width, height: 3)
        }
      }
      CATransaction.commit()
      guard let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) else { return }
      event = next
    }
  }
}
