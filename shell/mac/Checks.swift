import Cocoa
import Core

extension Shell {
  package func exercise(_ theme: String) {
    func check(_ ok: Bool, _ reason: String) {
      if !ok {
        NSLog("FAILED %@", reason)
        exit(1)
      }
    }
    run("view.theme" + theme)
    let canvas = client.canvas
    let frame = canvas.frame
    Gallery(self).check()
    run("view.theme" + theme)
    check(
      frame.width >= 744 && frame.height >= 700 && scroll.frame.width == 240
        && right.frame.width == 240 && tabs.frame.height == 30 && status.frame.height == 28, "C1")
    var keys = Set<String>()
    for c in table {
      let id = c["id"] as! String
      if c["menu"] is String {
        let expected = id == "file.quit" ? "Studio" : c["menu"] as! String
        let item = items[id]!
        check(
          item.title == c["label"] as! String
            && (item.menu?.title == expected || id == "file.quit"), "C2 " + id)
        check(
          item.keyEquivalent == shortcut((c["keys"] as! [String]).first ?? "").0, "C2 key " + id)
      }
      for k in c["keys"] as! [String] { check(keys.insert(k).inserted, "C9 " + k) }
    }
    for (id, b) in buttons {
      if command(id)["icon"] != nil {
        check(b.image != nil && b.toolTip != nil && b.accessibilityLabel() == b.toolTip, "C3 " + id)
        check(b.frame.height == (id.hasPrefix("tool") ? 28 : 24), "C4 " + id)
      }
    }
    check(
      headers.values.allSatisfy { $0.frame.height == 28 }
        && layers.allSatisfy { $0.frame.height == 40 }, "C4 headers")
    for s in settings + [opacity] where !s.isHidden {
      check(s.frame.height == 28 && s.frame.maxX <= 240, "C4 row")
      if s.field.superview != nil {
        let widest =
          String(Int(s.slider.minValue < 0 ? s.slider.minValue : s.slider.maxValue)) + s.unit
        let w = (widest as NSString).size(withAttributes: [.font: s.field.font!]).width
        check(s.field.frame.width >= w + 4 && s.field.frame.width == 48, "C5 " + widest)
      }
    }
    if painting {
      check(editor.choices.last!.frame.maxX == leftWidth - pad, "C15")
      check(
        colors.wheel.bounds.width == colors.wheel.bounds.height && colors.wheel.bounds.width == 200,
        "K4")
      set("color.fg", "#abc", .end)
      colors.favorite(0, 0)
      set("color.fg", "#112233", .end)
      colors.favorite(0, 1)
      colors.favorite(1, 1)
      check(current.fg == "#AABBCC", "K5")
      colors.favorite(1, -1)
      set("color.fg", "#000000", .end)
      run("brush.settings")
      let graph = editor.curve
      check(
        editor.image.image != nil && graph.frame.width == graph.frame.height
          && graph.frame.width > 100, "T6 preview")
      graph.lower = false
      graph.move(NSPoint(x: 7 + graph.span * 0.7, y: 7))
      graph.lower = true
      graph.move(NSPoint(x: graph.span, y: graph.span))
      check(current.values["low"] == 69 && current.values["high"] == 70, "T6 nodes")
      editor.reset.click()
      let hard = settings.firstIndex { $0.path == "hardness" }!
      editor.eyes[hard].click()
      editor.eyes[1].click()
      check(!settings[hard].isHidden && settings[1].isHidden, "promote hardness")
      editor.copies[hard].send(65, .end)
      check(settings[hard].slider.doubleValue == 65, "dock setting sync")
      settings[hard].send(100, .end)
      editor.eyes[hard].click()
      editor.eyes[1].click()
      capture(".cache/brush-" + theme + ".png")
      let outside = NSPoint(x: canvas.frame.maxX - 5, y: canvas.frame.midY)
      check(
        consume(.leftMouseDown, outside) && editor.panel.isHidden
          && consume(.leftMouseDragged, outside) && consume(.leftMouseUp, outside), "C8 brush")
      for i in [1, 2, 3, 0] {
        editor.choices[i].click()
        check(current.brush == editor.names[i], "brush choice")
      }
      let start = current.selected
      let original = current.layers.map { $0.name }
      let other = start == 0 ? 1 : 0
      let menu = contextMenu(for: other)
      check(current.selected == other && menu.items.count == 7, "Layer menu selection")
      guard
        let delete = menu.items.firstIndex(where: {
          $0.representedObject as? String == "layer.delete"
        })
      else { fatalError("No Delete") }
      menu.performActionForItem(at: delete)
      var expected = original
      expected.remove(at: other)
      check(current.layers.map { $0.name } == expected, "Layer menu delete")
      run("edit.undo")
      check(
        current.layers.map { $0.name } == original && current.selected == other, "Layer menu undo")
      set("layer.current", String(start), .end)
      run("layer.duplicate")
      check(current.selected == start + 1 && current.layers.count == 4, "Duplicate")
      run("layer.toggleLock")
      check(current.locks[start + 1].0 && current.disabled["layer.clear"] != nil, "Lock")
      run("edit.undo")
      run("edit.undo")
      run("view.hidePanels")
      check(canvas.frame == root.bounds && right.isHidden, "Hide panels")
      run("view.hidePanels")
      check(canvas.frame == frame && !right.isHidden, "Restore panels")
      let old = current.fg
      run("color.swap")
      check(current.bg == old, "Color swap")
      run("color.swap")
      check(rowTools.count == 12, "Layer controls")
    }
    let first = settings[0]
    buttons["tool.eraser"]!.performClick(nil)
    run("brush.larger")
    check(
      first === settings[0] && first.slider.doubleValue == current.values["size"]
        && current.checked.contains("tool.eraser"), "C13")
    run("tool.brush")
    for section in sections {
      fold(section)
      check(canvas.frame == frame, "C6 fold")
      fold(section)
    }
    for _ in 0..<10 { run("layer.new") }
    message("Test notice")
    line.stringValue = String(repeating: "text", count: 400)
    layout()
    check(canvas.frame == frame && current.layers.count == 13, "C6 layers")
    for _ in 0..<10 { run("edit.undo") }
    for key in ["color.fg", "paper.color"] {
      choose(key)
      check(root.bounds.contains(picker.frame) && canvas.frame == frame, "C7")
      let p = NSPoint(x: frame.midX, y: frame.midY)
      check(
        consume(.leftMouseDown, p) && picker.isHidden && consume(.leftMouseDragged, p)
          && consume(.leftMouseUp, p) && !blocking, "C8")
    }
    check(palette["panel"] == (theme == "Dark" ? "#22262e" : "#f7f8fa"), "C10")
    window.setContentSize(NSSize(width: 960, height: 600))
    layout()
    check(
      left.frame.width == 240 && left.frame.height >= scroll.frame.height
        && settings.allSatisfy {
          $0.frame.maxX <= left.bounds.width && $0.frame.maxY <= left.bounds.height
        } && line.frame.width > 0, "C11")
    window.setContentSize(NSSize(width: 1240, height: 800))
    layout()
    let keyEvent = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 1,
      windowNumber: window.windowNumber, context: nil, characters: "]",
      charactersIgnoringModifiers: "]", isARepeat: false, keyCode: 30)!
    first.field.selectText(nil)
    check(!key(keyEvent), "C12 editing")
    window.makeFirstResponder(first.slider)
    let value = first.slider.doubleValue
    check(key(keyEvent) && first.slider.doubleValue > value, "C12 slider")
    window.makeFirstResponder(canvas)
    check(line.stringValue.hasPrefix("\(current.width) × \(current.height) px"), "C14")
    check(canvas.frame == frame, "C6 end")
    notice.isHidden = true
    print("Shell \(theme) passed native layout, command, control, picker and focus checks")
  }
  package func capture(_ path: String) {
    root.layoutSubtreeIfNeeded()
    let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds)!
    root.cacheDisplay(in: root.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
  }
}

extension Shell {
  package func themeForTest(_ name: String) {
    precondition(testing)
    run("view.theme" + name)
  }
}

extension Shell {
  package func checkShortcutSheet() async {
    precondition(testing && painting)
    func event(_ w: NSWindow, _ code: UInt16, _ text: String, _ up: Bool = false) -> NSEvent {
      NSEvent.keyEvent(
        with: up ? .keyUp : .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
        context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false,
        keyCode: code)!
    }
    run("help.shortcuts")
    for _ in 0..<50 {
      if let sheet = window.attachedSheet, sheet.isKeyWindow, sheet.firstResponder is NSTextView {
        break
      }
      try? await Task.sleep(for: .milliseconds(20))
    }
    guard let sheet = window.attachedSheet, let field = sheet.firstResponder as? NSTextView else {
      NSLog("FAILED shortcut search focus")
      exit(1)
    }
    field.insertText("layer", replacementRange: field.selectedRange())
    sheet.sendEvent(event(sheet, 53, "\u{1b}"))
    for _ in 0..<50 {
      if window.attachedSheet == nil && window.isKeyWindow { break }
      try? await Task.sleep(for: .milliseconds(20))
    }
    guard window.attachedSheet == nil, key(event(window, 14, "e")),
      key(event(window, 14, "e", true)),
      current.brush == "Eraser"
    else {
      NSLog("FAILED shortcut Escape and E")
      exit(1)
    }
    run("tool.brush")
    print("Shortcut search dismissed with Escape and restored E")
  }
}
