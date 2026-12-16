import Cocoa
import Core

extension Shell {
  func command(_ id: String) -> JSON { table.first { $0["id"] as? String == id }! }
  func shortcut(_ key: String) -> (String, NSEvent.ModifierFlags) {
    var flags = NSEvent.ModifierFlags()
    if key.contains("Ctrl+") { flags.insert(.command) }
    if key.contains("Shift+") { flags.insert(.shift) }
    let k = String(key.split(separator: "+").last ?? "").lowercased()
    if k == "tab" { return ("\t", flags) }
    if k == "backspace" { return ("\u{8}", flags) }
    if k == "delete" { return ("\u{7f}", flags) }
    return (k == "space" ? " " : k == "plus" ? "+" : k, flags)
  }
  // Validate the actual AppKit bindings, including aliases and key case,
  // before installing any shortcuts in the window.
  func validateShortcuts() {
    var bindings = [String: String]()
    for command in table {
      let id = command["id"] as! String
      for raw in command["keys"] as! [String] {
        let (key, flags) = shortcut(raw)
        let binding = String(flags.rawValue) + "/" + key
        if let previous = bindings.updateValue(id, forKey: binding) {
          NSLog("FAILED C9 %@ assigned to both %@ and %@", raw, previous, id)
          exit(1)
        }
      }
    }
  }
  func menus() {
    validateShortcuts()
    let main = NSMenu()
    for title in ["Studio"] + (commands["menus"] as! [String]) {
      let group = table.filter {
        ($0["id"] as? String == "file.quit" ? "Studio" : $0["menu"] as? String) == title
      }
      if group.isEmpty { continue }
      let menu = NSMenu(title: title)
      menu.autoenablesItems = false
      let parent = NSMenuItem()
      main.addItem(parent)
      main.setSubmenu(menu, for: parent)
      if title == "Help" { NSApp.helpMenu = menu }
      var previous: Int?
      for c in group {
        let id = c["id"] as! String
        let g = c["group"] as? Int
        if previous != nil && g != previous { menu.addItem(.separator()) }
        previous = g
        let (key, flags) = shortcut((c["keys"] as! [String]).first ?? "")
        let item = menu.addItem(
          withTitle: c["label"] as! String, action: #selector(performCommand(_:)),
          keyEquivalent: key)
        item.keyEquivalentModifierMask = flags
        item.target = self
        item.representedObject = id
        items[id] = item
      }
    }
    NSApp.mainMenu = main
  }
  @objc func performCommand(_ item: NSMenuItem) { run(item.representedObject as! String) }
  func key(_ e: NSEvent) -> Bool {
    guard e.window === window, NSApp.modalWindow == nil else { return false }
    if e.type == .keyUp {
      if let id = pressed.removeValue(forKey: e.keyCode) {
        client.held(id, false)
        refresh()
        return true
      }
      return false
    }
    let flags = e.modifierFlags.intersection([.command, .shift, .option, .control])
    let k = e.charactersIgnoringModifiers?.lowercased() ?? ""
    if !tabMode && flags == .command && k == "w" {
      window.performClose(nil)
      return true
    }
    if brushes && !editor.dynamics.isHidden && e.keyCode == 53 {
      editor.closeDynamics()
      return true
    }
    if painting && !editor.panel.isHidden && e.keyCode == 53 {
      editor.close()
      return true
    }
    if !picker.isHidden && e.keyCode == 53 {
      closePicker()
      return true
    }
    if current.regionTool == "tool.move", !(window.firstResponder is NSTextView),
      [53, 36, 76].contains(e.keyCode)
    {
      run(e.keyCode == 53 ? "transform.cancel" : "transform.apply")
      return true
    }
    if let text = window.firstResponder as? NSTextView {
      if flags == .command {
        switch k {
        case "a": text.selectAll(nil)
        case "x": text.cut(nil)
        case "c": text.copy(nil)
        case "v": text.paste(nil)
        case "z": text.undoManager?.undo()
        default: return false
        }
        return true
      }
      if flags.isEmpty && ["4", "5", "6", "m"].contains(k) {
        text.keyDown(with: e)
        return true
      }
      return false
    }
    if painting && (e.keyCode == 51 || e.keyCode == 117) && flags.isEmpty {
      run("edit.clear")
      return true
    }
    if painting && (k == "?" || e.characters == "?") && flags.subtracting(.shift).isEmpty {
      run("help.shortcuts")
      return true
    }
    for c in table {
      for key in c["keys"] as! [String] {
        let (char, mods) = shortcut(key)
        guard
          (char == k && flags == mods) || (char == "+" && k == "+" && flags == [.command, .shift])
        else { continue }
        let id = c["id"] as! String
        if id == "tool.eraser" || id == "tool.pan" {
          if !e.isARepeat {
            pressed[e.keyCode] = id
            client.held(id, true)
            refresh()
          }
        } else {
          run(id)
        }
        return true
      }
    }
    return false
  }
  package func showBrushSettings(section: String? = nil) {
    guard painting else { return }
    if editor.panel.isHidden { run("brush.settings") }
    if brushes && section == "Size" {
      editor.selectGroup(0)
      root.layoutSubtreeIfNeeded()
      editor.copies.first { $0.path == "size" }?.dynamics?.click()
      return
    }
    if let index = editor.groups.firstIndex(where: { $0.name == section }),
      !editor.tabs[index].isHidden
    {
      editor.selectGroup(index)
    }
  }
  func run(_ id: String) {
    notice.isHidden = true
    if regionTools.contains(id) || id == "edit.transform" {
      editor.close()
      closed.remove("Brush options")
    }
    if let reason = current.disabled[id] {
      if id == "layer.clear" || id == "edit.clear" { layerWarning(reason) } else { message(reason) }
      return
    }
    switch id {
    case "brush.settings": editor.toggle()
    case "view.hidePanels":
      if painting {
        editor.close()
        closePicker()
      }
      panelsHidden.toggle()
      window.makeFirstResponder(client.canvas)
    case "layer.rename": renameSelected()
    case "help.shortcuts": shortcuts()
    case "file.quit": window.performClose(nil)
    case "help.notes":
      let a = NSAlert()
      a.messageText = painting ? "Studio · Stage 2B" : "Studio · Stage 2A"
      a.informativeText =
        "Use B for Round. Tap E to switch to Eraser or hold it for one stroke. Hold Space and drag to pan. Use the wheel to zoom.\n\nThis build has no file saving. Closing the window discards the painting."
      if painting {
        a.informativeText =
          "B paints, E erases and I picks color. Tab hides panels. Exported PNGs flatten layers and omit undo history. Closing discards the editable painting.\n\nThis version has no touch input, blend modes, groups, masks, selections, layer transforms or fill tool."
      }
      if depth {
        a.messageText = "Depth · Stage 3A"
        a.informativeText =
          "Layers blend in 8-bit sRGB. Dark gradients can show steps. Clipping uses paint and mask coverage regardless of base opacity. On masks, black and the eraser hide, white reveals. Drag onto a folder to move inside. Use the row menu to move out.\n\nPNG export flattens layers. Closing discards the editable drawing. No touch, selections or paint mixing."
      }
      if selections {
        a.messageText = "Selections · Stage 3C"
        a.informativeText =
          "S selects, G fills and V transforms. Shift adds, Option subtracts, both intersect. Control constrains the shape and Command draws from the center. Drag a corner to scale or the round handle to turn. Enter applies and Escape cancels. Applying clips outside pixels. PNG export flattens the drawing. Closing discards editable layers."
      }
      if tabMode {
        a.messageText = fileMode ? "Documents · Stage 4B" : "Tabs · Stage 4A"
        a.informativeText +=
          fileMode
          ? "\n\nCommand-S saves editable OpenRaster layers, groups, masks, clips, adjustments, paper, locks and blend settings. Other apps may show simplified fallbacks. History and selections stay in memory. Recovery copies are local."
          : "\n\nUse Command-N for a new document. Export PNG before closing."
      }
      if vectorMode {
        a.messageText = editingMode ? "Vector editing · Stage 5B" : "Vectors · Stage 5A"
        a.informativeText +=
          "\n\n◇ marks a vector layer, ★ marks a reference. Erasing follows center lines. The swipe previews each changed cut during contact and commits one step on lift. Show paths in View. Smudge and Blender require pixels. Rasterize before partial pixel edits."
      }
      a.beginSheetModal(for: window)
    case "view.themeLight", "view.themeDark", "view.themeSystem":
      theme = String(id.dropFirst("view.theme".count))
      store.set(theme, forKey: "studio.theme")
      applyTheme()
    default: client.run(id)
    }
    refresh()
  }
  func set(_ key: String, _ value: String, _ phase: Phase) {
    client.setValue(key, value, phase)
    if phase != .begin { refresh() }
  }
  func color(_ key: String) -> NSColor { hex(palette[key]!) }
  func icon(_ key: String) -> NSImage {
    if let image = icons[key] { return image }
    let grid = artwork["viewBox"] as! Int
    let path = (artwork["paths"] as! [String: String])[key]!
    let svg = """
      <svg xmlns="http://www.w3.org/2000/svg" width="\(grid)" height="\(grid)" viewBox="0 0 \(grid) \(grid)"><path stroke="\(palette["text"]!)" fill="none" stroke-linecap="round" stroke-linejoin="round" stroke-width="\(artwork["strokeWidth"]!)" d="\(path)"/></svg>
      """
    let image = NSImage(data: Data(svg.utf8))!
    image.size = NSSize(width: size("icon"), height: size("icon"))
    icons[key] = image
    return image
  }
  @objc func systemChanged() {
    if theme == "System" {
      applyTheme()
      refresh()
    }
  }
  func applyTheme() {
    let dark =
      theme == "Dark"
      || (theme == "System"
        && NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua)
    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    palette = (tokens["colors"] as! [String: [String: String]])[dark ? "dark" : "light"]!
    icons.removeAll()
    root.layer?.backgroundColor = color("border").cgColor
    for v in [tabs, status, left, right, rows] {
      v.layer?.backgroundColor = color(v === tabs ? "bg" : "panel").cgColor
    }
    for v in [line, tab, notice, angle, hexField] + (settings + [opacity]).map({ $0.field }) {
      v.textColor = color(v === line ? "textMuted" : "text")
      if v !== line {
        v.drawsBackground = true
        v.backgroundColor = color("panelRaised")
      }
    }
    for f in [hexField, angle] + (settings + [opacity]).map({ $0.field }) {
      f.drawsBackground = false
      f.layer?.backgroundColor = color("panelRaised").cgColor
      f.layer?.borderColor = color("border").cgColor
    }
    picker.layer?.backgroundColor = color("panelRaised").cgColor
    picker.layer?.borderColor = color("border").cgColor
    for s in settings + [opacity] {
      s.name.textColor = color("textMuted")
      s.slider.trackFillColor = color("accent")
    }
    for b in headers.values { style(b, false) }
    for (id, b) in buttons { if let name = command(id)["icon"] as? String { b.image = icon(name) } }
    client.surround(color("canvasSurround"))
  }
  func style(_ b: Button, _ selected: Bool) {
    b.contentTintColor = color("text")
    b.rest = color(selected ? "selected" : "panel")
    b.hover = color("hover")
    b.layer?.backgroundColor = b.rest?.cgColor
    b.layer?.borderWidth = selected ? number("spacing.border") : 0
    b.layer?.borderColor = color("accent").cgColor
  }
  func layerMenu(_ index: Int) {
    let menu = contextMenu(for: index)
    menu.popUp(positioning: nil, at: .zero, in: layers[index])
  }
  func contextMenu(for index: Int) -> NSMenu {
    set("layer.current", String(index), .end)
    let menu = NSMenu()
    menu.autoenablesItems = false
    for id
      in (painting
      ? [
        "layer.rename", "layer.duplicate", "layer.toggleVisible", "layer.toggleLock",
        "layer.alphaLock", "layer.clear", "layer.delete",
      ] : ["layer.delete", "layer.toggleVisible"])
    {
      let action = items[id]!.copy() as! NSMenuItem
      if id == "layer.toggleVisible" {
        action.title = current.layers[index].visible ? "Hide" : "Show"
      }
      if id == "layer.toggleLock" { action.title = current.locks[index].0 ? "Unlock" : "Lock" }
      menu.addItem(action)
    }
    if depth { depthPanel.addContext(menu, index) }
    return menu
  }
  func updateRows() {
    let n = current.layers.count
    if layers.count != n + 1 {
      if depth {
        for mask in depthPanel.masks { mask.removeFromSuperview() }
        depthPanel.masks = []
        for v in depthPanel.badges + depthPanel.percentages { v.removeFromSuperview() }
        depthPanel.badges = []
        depthPanel.percentages = []
      }
      paper.removeFromSuperview()
      for v in rowTools { v.removeFromSuperview() }
      rowTools = []
      for b in layers + eyes { b.removeFromSuperview() }
      layers = []
      eyes = []
      for i in 0...n {
        let btn = Button("") { [weak self] in
          if i < n { self?.set("layer.current", String(i), .end) }
        }
        btn.alignment = .left
        if i < n {
          if painting {
            btn.double = { [weak self] in
              self?.set("layer.current", String(i), .end)
              self?.renameSelected()
            }
          }
          btn.context = { [weak self] in self?.layerMenu(i) }
        }
        let eye = Button("") { [weak self] in
          self?.set("layer.visible", i == n ? "paper" : String(i), .end)
        }
        if i < n && painting { eye.context = btn.context }
        layers.append(btn)
        eyes.append(eye)
      }
    }
    let h = size("layerRow")
    let side = size("layerRowIcon")
    let shown = depth ? depthPanel.visibleRows() : Array((0..<n).reversed())
    rows.frame = NSRect(x: 0, y: 0, width: rightWidth, height: CGFloat(shown.count + 1) * h)
    if list.contentSize.width > 0 { rows.frame.size.width = list.contentSize.width }
    for i in 0...n {
      let btn = layers[i]
      let eye = eyes[i]
      let isPaper = i == n
      let hidden = !isPaper && !shown.contains(i)
      let y = CGFloat(isPaper ? shown.count : shown.firstIndex(of: i) ?? 0) * h
      btn.isHidden = hidden
      eye.isHidden = hidden
      let visible = isPaper ? current.paperVisible : current.layers[i].visible
      var title = isPaper ? "Paper" : current.layers[i].name
      var inset = painting ? 126.0 : 40.0
      if depth && !isPaper {
        let node = current.nodes[i]
        if node.ink != nil { title = "◇ " + title }
        if node.reference { title = "★ " + title }
        inset = layerInset(i)
        if node.clipped { title = "↳ " + title }
      }
      rows.place(btn, 0, y, rows.frame.width, h)
      style(btn, i == current.selected)
      let text = NSMutableAttributedString(
        string: title,
        attributes: [
          .font: NSFont.systemFont(ofSize: number("text.body")), .foregroundColor: color("text"),
        ])
      if !isPaper {
        text.append(
          NSAttributedString(
            string: depth ? "\n " : "\n\(current.layers[i].opacity)%",
            attributes: [
              .font: NSFont.monospacedDigitSystemFont(
                ofSize: number("text.small"), weight: .regular),
              .foregroundColor: color("textMuted"),
            ]))
      }
      let para = NSMutableParagraphStyle()
      para.firstLineHeadIndent = isPaper ? 78 : inset
      para.headIndent = inset
      para.lineBreakMode = .byTruncatingTail
      text.addAttribute(
        .paragraphStyle, value: para, range: NSRange(location: 0, length: text.length))
      btn.attributedTitle = text
      btn.cell?.wraps = true
      rows.place(eye, pad, y + (h - side) / 2, side, side)
      eye.image = icon(visible ? "eye" : "eyeOff")
      eye.toolTip = (visible ? "Hide " : "Show ") + title
      eye.setAccessibilityLabel(eye.toolTip)
      if painting && !isPaper { layerTools(i, y, eye) }
      if depth && !isPaper {
        let start = i * 4
        for k in start..<start + 4 { rowTools[k].isHidden = hidden }
        depthPanel.rowDetails(i, y, rowTools[start + 2] as! Button, rowTools[start + 3] as! Button)
        if hidden {
          rowTools[start + 2].isHidden = true
          depthPanel.masks[i].isHidden = true
        }
      }
      if isPaper {
        rows.place(paper, 39, y + 8, 28, 24)
        paper.layer?.backgroundColor = hex(current.paper).cgColor
      }
    }
  }
  package func refresh() {
    current = client.snapshot()
    if tabMode && current.names.isEmpty {
      for c in table {
        let key = c["id"] as! String
        if !["file.new", "file.open", "file.openImage", "file.openRecent", "file.quit"].contains(
          key) && !key.hasPrefix("help.")
        {
          current.disabled[key] = "Open a document first"
        }
      }
    }
    if painting {
      backSwatch.layer?.backgroundColor = hex(current.bg).cgColor
      if panelsHidden { current.checked.insert("view.hidePanels") }
      zoomMenu.selectItem(at: -1)
      zoomMenu.title = String(Int(((current.values["zoom"] ?? 1) * 100).rounded())) + "%"
    }
    current.checked.insert("view.theme" + theme)
    tab.stringValue = current.title + (current.dirty ? "  •" : "")
    line.stringValue = "\(current.width) × \(current.height) px  ·  " + current.status
    if angle.currentEditor() == nil { angle.stringValue = "\(Int(current.angle.rounded()))°" }
    if hexField.currentEditor() == nil { hexField.stringValue = current.fg }
    swatch.layer?.backgroundColor = hex(current.fg).cgColor
    for s in settings + [opacity] { s.show(current.values[s.path] ?? 0) }
    for (id, b) in buttons {
      style(b, current.checked.contains(id))
      b.isEnabled = current.disabled[id] == nil
    }
    for (id, item) in items {
      item.isEnabled = current.disabled[id] == nil
      item.state = current.checked.contains(id) ? .on : .off
    }
    if depth { depthPanel.refresh() }
    updateRows()
    refreshPicker()
    if painting {
      editor.refresh()
      colors.refresh()
    }
    layout()
  }
}
