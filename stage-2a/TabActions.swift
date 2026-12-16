import Artwork
import Cocoa
import Core
import Documents
import MacShell
import UniformTypeIdentifiers

@MainActor final class NewPage: NSObject, NSTextFieldDelegate {
  let name = NSTextField(), w = NSTextField(), h = NSTextField(),
    memory = NSTextField(wrappingLabelWithString: "")
  let preset = NSPopUpButton(), background = NSPopUpButton(), color = NSColorWell()
  let alert = NSAlert()
  var free = 0
  let sizes = [(4000, 3000), (2480, 3508), (1920, 1080), (2048, 2048)]
  func ask(_ model: Painter, _ number: Int) -> PaintDocument? {
    free = model.available
    alert.messageText = "New document"
    alert.addButton(withTitle: "Create")
    alert.addButton(withTitle: "Cancel")
    let box = NSView(frame: NSRect(x: 0, y: 0, width: 350, height: 230))
    alert.accessoryView = box
    name.stringValue = "Untitled " + String(number)
    preset.addItems(withTitles: ["4000 × 3000", "A4 · 300 dpi", "Full HD", "Square", "Custom"])
    background.addItems(withTitles: ["White", "Transparent", "Color"])
    color.color = .white
    preset.target = self
    preset.action = #selector(resize)
    let swap = NSButton(title: "Swap", target: self, action: #selector(exchange))
    let controls: [NSView] = [name, preset, w, h, background]
    for (i, text) in ["Name", "Preset", "Width (px)", "Height (px)", "Background"].enumerated() {
      let label = NSTextField(labelWithString: text)
      let y = 198 - 32 * i
      label.frame = NSRect(x: 0, y: y, width: 98, height: 24)
      controls[i].frame = NSRect(x: 100, y: y, width: i < 2 ? 245 : 160, height: 25)
      box.addSubview(label)
      box.addSubview(controls[i])
    }
    swap.frame = NSRect(x: 265, y: 118, width: 80, height: 30)
    color.frame = NSRect(x: 268, y: 70, width: 74, height: 25)
    memory.frame = NSRect(x: 0, y: 0, width: 350, height: 57)
    for v in [swap, color, memory] as [NSView] { box.addSubview(v) }
    w.delegate = self
    h.delegate = self
    resize()
    guard alert.runModal() == .alertFirstButtonReturn, let width = Int(w.stringValue),
      let height = Int(h.stringValue), (try? Images.validate(width, height, free)) != nil
    else { return nil }
    let d = PaintDocument(width, height)
    d.name = name.stringValue.isEmpty ? "Untitled " + String(number) : name.stringValue
    let c = color.color.usingColorSpace(.sRGB) ?? .white
    let paper =
      background.indexOfSelectedItem == 2
      ? Pixel(
        UInt8(clamping: Int(c.redComponent * 255)), UInt8(clamping: Int(c.greenComponent * 255)),
        UInt8(clamping: Int(c.blueComponent * 255)), 255) : Pixel(repeating: 255)
    d.initialize(d.layers, paper: paper, visible: background.indexOfSelectedItem != 1, selected: 1)
    return d
  }
  @objc func resize() {
    if sizes.indices.contains(preset.indexOfSelectedItem) {
      let size = sizes[preset.indexOfSelectedItem]
      w.integerValue = size.0
      h.integerValue = size.1
    }
    validate()
  }
  @objc func exchange() {
    let old = w.stringValue
    w.stringValue = h.stringValue
    h.stringValue = old
    custom()
  }
  func controlTextDidChange(_ obj: Notification) { custom() }
  func custom() {
    preset.selectItem(at: 4)
    validate()
  }
  func validate() {
    let x = Int(w.stringValue) ?? 0
    let y = Int(h.stringValue) ?? 0
    do {
      try Images.validate(x, y, free)
      memory.stringValue = String(
        format: "%.2f MiB per layer · %d MiB available", Double(x * y * 4) / 1_048_576,
        free / 1_048_576)
      memory.textColor = .secondaryLabelColor
      alert.buttons[0].isEnabled = true
    } catch {
      memory.stringValue = error.localizedDescription
      memory.textColor = .systemRed
      alert.buttons[0].isEnabled = false
    }
  }
}
extension Studio {
  func tabSnapshot(_ s: inout Snapshot) {
    model.trimHistory()
    s.front = model.front
    s.names = model.documents.map { $0.name + ($0.dirty ? " •" : "") }
    s.title = doc.name
    s.dirty = doc.dirty
    s.status =
      "Memory \(model.used/1_048_576) / 1024 MiB · "
      + (s.status.components(separatedBy: " · Undo ").first ?? "")
    if model.documents.count < 2 {
      for id in ["view.nextDocument", "view.previousDocument"] {
        s.disabled[id] = "Open another document first"
      }
    }
  }
  func changedTab(fit: Bool = false) {
    thumbnails.removeAll()
    regionUI.points = []
    regionUI.down = false
    regionUI.cached = nil
    if fit { surface.fit() }
    surface.display.pending = true
    shell.refresh()
    shell.window.makeFirstResponder(surface)
  }
  func present(_ d: PaintDocument) {
    guard model.openTab(d) else {
      shell.message("Insufficient space. Close a document first.")
      return
    }
    changedTab(fit: true)
  }
  func closePage(_ i: Int, quit: Bool = false) -> Bool {
    guard model.documents.indices.contains(i), model.canChange else { return false }
    let d = model.documents[i]
    if fileMode && files.state(d).saving {
      shell.message("Wait for saving to finish.")
      return false
    }
    if d.dirty {
      let a = NSAlert()
      a.messageText = "Save changes to “" + d.name + "”?"
      a.addButton(withTitle: "Save").isEnabled = fileMode
      a.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
      a.addButton(withTitle: "Don’t Save")
      if !fileMode {
        a.informativeText = "Editable saving is available in Documents. Closing discards changes."
      }
      let answer = a.runModal()
      if fileMode && answer == .alertFirstButtonReturn {
        files.save(d, close: true, quit: quit)
        return false
      }
      if answer != .alertThirdButtonReturn { return false }
    }
    if fileMode { files.closed(d) }
    guard model.closeTab(i) else { return false }
    changedTab()
    return true
  }
  func confirmExit() -> Bool {
    surface.drain()
    guard model.canChange else {
      shell.message("Finish the stroke or transform before closing.")
      return false
    }
    while !model.documents.isEmpty { if !closePage(model.front, quit: true) { return false } }
    return true
  }
  func openImage(_ url: URL) {
    if fileMode {
      files.open(url)
      return
    }
    do {
      present(
        try Images.open(Data(contentsOf: url), name: url.lastPathComponent, free: model.available))
    } catch { shell.message(error.localizedDescription) }
  }
  func tabCommand(_ id: String) -> Bool {
    let count = model.documents.count
    guard
      id.hasPrefix("tab.")
        || [
          "file.new", "file.close", "file.openImage", "view.nextDocument", "view.previousDocument",
        ].contains(id)
    else { return count == 0 }
    guard model.canChange, !regionUI.down, surface.owner == nil else {
      shell.message("Finish the current gesture first.")
      return true
    }
    let index = Int(id.split(separator: ".").last!) ?? model.front
    switch id {
    case "file.new":
      if let d = NewPage().ask(model, nextPage) {
        nextPage += 1
        present(d)
      }
    case "file.openImage":
      let panel = NSOpenPanel()
      panel.allowedContentTypes = [.png, .jpeg, .webP]
      if panel.runModal() == .OK, let url = panel.url { openImage(url) }
    case "file.close": _ = closePage(model.front)
    default:
      guard count > 0 else { return true }
      if id.hasPrefix("tab.close.") {
        _ = closePage(index)
      } else {
        let to =
          id.hasPrefix("tab.focus.")
          ? index : (model.front + (id == "view.nextDocument" ? 1 : count - 1)) % count
        model.focus(to)
        changedTab()
      }
    }
    return true
  }
}
extension Studio {
  func receive(_ url: URL, layer: Bool) -> Bool {
    surface.drain()
    guard model.canChange, surface.owner == nil, !regionUI.down else { return false }
    if !layer {
      openImage(url)
      return true
    }
    do {
      let scaled = try Artwork.insert(Data(contentsOf: url), into: doc, name: url.lastPathComponent)
      if scaled { shell.message("Image scaled to fit the document.") }
      surface.display.pending = true
      shell.refresh()
      return true
    } catch {
      shell.message(error.localizedDescription)
      return false
    }
  }
  func tabChecks() {
    let a = PaintDocument(128, 96)
    let b = PaintDocument(180, 200)
    present(a)
    a.loadPixels([Pixel(255, 0, 0, 255)], width: 1, height: 1)
    let before = a.view.zoom
    shell.depthAction("edit.copy")
    present(b)
    shell.depthAction("edit.paste")
    precondition(b.floating != nil)
    shell.depthAction("view.previousDocument")
    precondition(doc === b)
    shell.depthAction("transform.apply")
    shell.depthAction("view.previousDocument")
    precondition(doc === a && a.view.zoom == before && !a.dirty)
    shell.depthAction("file.close")
    precondition(doc === b && b.dirty)
    shell.depthAction("edit.undo")
    precondition(!b.dirty)
    shell.depthAction("file.close")
    print(
      "Tabs passed cross-size paste, transform guard, separate views, dirty state, closing and history"
    )
  }
}
