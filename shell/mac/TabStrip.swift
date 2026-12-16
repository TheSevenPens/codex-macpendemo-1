import Cocoa
import Core

@MainActor final class TabStrip: NSObject {
  unowned let s: Shell
  let scroll = NSScrollView(), content = Box(), add = Button("+") {},
    overflow = NSPopUpButton(frame: .zero, pullsDown: true)
  let blank = Box(), new = Button("New…") {}, open = Button("Open image…") {}
  var marks = [String](), index = -1
  init(_ shell: Shell) {
    s = shell
    super.init()
    scroll.documentView = content
    shell.tab.isHidden = true
    for v in [scroll, add, overflow] as [NSView] { shell.tabs.addSubview(v) }
    overflow.target = self
    overflow.action = #selector(select)
    shell.root.addSubview(blank, positioned: .below, relativeTo: shell.notice)
    blank.addSubview(new)
    blank.addSubview(open)
    add.click = { [weak shell] in shell?.run("file.new") }
    add.toolTip = "New document"
    new.click = add.click
    if fileMode { open.title = "Open…" }
    open.click = { [weak shell] in shell?.run(fileMode ? "file.open" : "file.openImage") }
  }
  @objc func select() { s.run("tab.focus." + String(overflow.indexOfSelectedItem - 1)) }
  func layout() {
    let w = s.tabs.bounds.width
    let state = s.current
    let empty = state.names.isEmpty
    let width = CGFloat(state.names.count) * 166
    let more = width > w - 44
    let available = max(1, w - (more ? 90 : 44))
    s.tabs.place(scroll, 0, 0, available, strip)
    content.frame = NSRect(x: 0, y: 0, width: width, height: strip)
    s.tabs.place(add, min(width, available) + 3, 1, 32, 28)
    overflow.isHidden = !more
    s.tabs.place(overflow, w - 47, 1, 44, 28)
    s.style(add, false)
    if marks != state.names || index != state.front {
      marks = state.names
      index = state.front
      content.subviews.forEach { $0.removeFromSuperview() }
      overflow.removeAllItems()
      overflow.addItem(withTitle: "☰")
      for (i, name) in marks.enumerated() {
        let title = Button(name) { [weak s] in s?.run("tab.focus." + String(i)) }
        title.cell?.lineBreakMode = .byTruncatingMiddle
        title.toolTip = name
        let close = Button("×") { [weak s] in s?.run("tab.close." + String(i)) }
        close.setAccessibilityLabel("Close " + name)
        let x = CGFloat(i) * 166
        content.place(title, x, 1, 136, 28)
        content.place(close, x + 136, 1, 28, 28)
        overflow.menu?.addItem(withTitle: name, action: nil, keyEquivalent: "")
      }
      content.scrollToVisible(NSRect(x: CGFloat(index) * 166, y: 0, width: 166, height: strip))
    }
    for (i, v) in content.subviews.enumerated() {
      if let b = v as? Button { s.style(b, i / 2 == index) }
    }
    s.window.title = empty ? "Studio" : marks[index] + " — Studio"
    blank.isHidden = !empty
    s.client.canvas.isHidden = empty
    if empty {
      s.scroll.isHidden = true
      s.right.isHidden = true
      s.status.isHidden = true
      s.root.place(blank, 0, strip, w, s.root.bounds.height - strip)
      blank.place(new, w / 2 - 156, blank.bounds.midY - 20, 148, 40)
      blank.place(open, w / 2 + 8, blank.bounds.midY - 20, 148, 40)
      s.style(new, true)
      s.style(open, false)
    }
  }
}

final class DropRoot: Box {
  var drop: ((URL, CGPoint) -> Bool)?
  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    guard
      let url =
        (sender.draggingPasteboard.readObjects(
          forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL])?.first
    else { return false }
    return drop?(url, convert(sender.draggingLocation, from: nil)) ?? false
  }
}
extension Shell {
  package func recents(_ paths: [URL], _ pictures: [URL: NSImage]) {
    guard let item = items["file.openRecent"] else { return }
    let menu = NSMenu()
    for (i, path) in paths.enumerated() {
      let row = menu.addItem(
        withTitle: path.lastPathComponent, action: #selector(performCommand(_:)), keyEquivalent: "")
      row.target = self
      row.representedObject = "recent." + String(i)
      row.toolTip = path.path
      row.image = pictures[path]
    }
    item.submenu = menu
    item.isHidden = paths.isEmpty
  }
  package func progress(_ message: String) { line.stringValue = message }
}
