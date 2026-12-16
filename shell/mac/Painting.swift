import Cocoa

let zoomLevels: [Double] = [0.25, 1 / 3, 0.5, 2 / 3, 1, 1.5, 2, 3, 4, 8]
private final class Grip: NSView {
  var context: () -> Void = {}
  override func rightMouseDown(with event: NSEvent) { context() }
  var move: (CGFloat) -> Void = { _ in }
  override func mouseDown(with event: NSEvent) {
    while let e = window?.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
      if e.type == .leftMouseUp {
        move(event.locationInWindow.y - e.locationInWindow.y)
        return
      }
      autoscroll(with: e)
    }
  }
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
      grip.move = { [weak self] dy in
        guard let self else { return }
        let target = min(
          self.current.layers.count - 1, max(0, i - Int((dy / size("layerRow")).rounded())))
        self.set("layer.current", String(i), .end)
        self.set("layer.move", String(target), .end)
      }
      let lock = Button("") { [weak self] in
        self?.set("layer.current", String(i), .end)
        self?.run("layer.toggleLock")
      }
      let alpha = Button("") { [weak self] in
        self?.set("layer.current", String(i), .end)
        self?.run("layer.alphaLock")
      }
      let thumb = Button("") { [weak self] in self?.set("layer.current", String(i), .end) }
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
    rows.place(thumb, 78, y + 5, 40, 30)
    lock.image = icon(locked ? "lock" : "unlock")
    alpha.image = icon("alphaLock")
    style(lock, locked)
    style(alpha, clipped)
    lock.toolTip = locked ? "Unlock" : "Lock"
    alpha.toolTip = "Alpha lock"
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
