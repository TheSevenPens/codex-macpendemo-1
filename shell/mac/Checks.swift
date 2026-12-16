import Cocoa
import Core

extension Shell {
  package func checkBrushHeader(vector: Bool, paths: Bool) {
    precondition(testing && vectorMode)
    let button = editor.open
    let heading = headers["Brush options"]!
    precondition(!button.isHidden && button.frame.midY == heading.frame.midY)
    precondition(!button.frame.intersects(heading.frame))
    for field in inkPanel.fields where !field.isHidden {
      precondition(!field.frame.intersects(button.frame))
    }
    precondition(inkPanel.fields[3].isHidden == !(vector && paths))
    let center = NSPoint(x: button.frame.midX, y: button.frame.midY)
    precondition(left.hitTest(left.convert(center, to: left.superview)) === button)
    button.performClick(nil)
    precondition(!editor.panel.isHidden)
    editor.close()
  }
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
      check(editor.choices.last!.frame.maxX == dockContent - pad, "C15")
      check(
        editor.open.image != nil && editor.open.title.isEmpty
          && editor.open.accessibilityLabel() == "Brush Settings", "Settings gear")
      func checkModeOrder() {
        for button in editor.choices.suffix(2) {
          check(button.isHidden == (current.brush == "Eraser"), "Mode visibility")
          if !button.isHidden {
            check(
              settings.allSatisfy { $0.isHidden || $0.frame.maxY <= button.frame.minY }
                && button.frame.maxY <= headers["Color"]!.frame.minY, "Modes after promoted rows")
          }
        }
      }
      checkModeOrder()
      check(
        colors.wheel.bounds.width == colors.wheel.bounds.height && colors.wheel.bounds.width == 160
          && colors.wheel.frame.midX == colors.box.bounds.midX,
        "K4")
      set("color.fg", "#abc", .end)
      colors.favorite(0, 0)
      set("color.fg", "#112233", .end)
      colors.favorite(0, 1)
      colors.favorite(1, 1)
      check(current.fg == "#AABBCC", "K5")
      let saved = store.stringArray(forKey: "studio.favorites")
      let wheel = colors.wheel
      func drag(_ from: NSPoint, _ to: NSPoint) {
        for (type, point) in [
          (NSEvent.EventType.leftMouseDown, from), (.leftMouseDragged, to), (.leftMouseUp, to),
        ] {
          let mouse = NSEvent.mouseEvent(
            with: type, location: wheel.convert(point, to: nil),
            modifierFlags: [], timestamp: 5, windowNumber: window.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 0)!
          window.sendEvent(mouse)
        }
      }
      let saturation = wheel.selected.saturation
      let value = wheel.selected.value
      drag(NSPoint(x: 80, y: 8), NSPoint(x: 80, y: 112))
      check(
        wheel.selected.hue == 240 && wheel.selected.saturation == saturation
          && wheel.selected.value == value, "K4 ring drag")
      drag(NSPoint(x: 80, y: 80), NSPoint(x: 152, y: 80))
      check(current.fg == "#0000FF" && !current.dirty, "K4 triangle drag")
      check(
        saved?[1] == "#AABBCC" && store.stringArray(forKey: "studio.favorites") == saved,
        "K6 unchanged favorites")
      colors.favorite(1, -1)
      set("color.fg", "#000000", .end)
      run("brush.settings")
      let grouped = editor.groups.flatMap { $0.paths }
      check(
        Set(grouped).count == grouped.count && settings.allSatisfy { grouped.contains($0.path) },
        "Every brush setting grouped once")
      for i in editor.tabs.indices where !editor.tabs[i].isHidden {
        editor.tabs[i].click()
        root.layoutSubtreeIfNeeded()
        let active = editor.copies.indices.filter { !editor.copies[$0].isHidden }
        check(Set(active) == Set(editor.rows(i)) && !active.isEmpty, "Visible brush group")
        for k in active {
          let v = editor.copies[k]
          check(
            !editor.eyes[k].isHidden && editor.content.bounds.contains(v.frame),
            "Grouped brush control")
          check(
            v.name.intrinsicContentSize.width <= v.name.frame.width + 1,
            "Brush label fits " + v.path)
        }
        let smoothing = editor.groups[i].name == "Smoothing"
        check(
          editor.smoothingHeaders.values.allSatisfy { $0.isHidden != smoothing },
          "Smoothing headings visible only in Smoothing")
        if smoothing {
          check(active.count == 2, "One smoothing row per section")
          for k in active {
            let v = editor.copies[k]
            check(
              v.name.stringValue == "Smoothing" && v.amountKey != nil && v.slider.frame.width >= 48
                && v.slider.frame.minX > v.popup.frame.maxX
                && v.field.frame.minX > v.slider.frame.maxX, "Smoothing row " + v.path)
          }
          let i = editor.copies.firstIndex { $0.path == "smoothing" }!
          let pos = editor.copies[i]
          let force = editor.copies.first { $0.path == "pressureMode" }!
          let savedPins = store.stringArray(forKey: editor.key)
          let old = current.values
          store.set(["amount", "pressureAmount"], forKey: editor.key)
          refresh()
          check(
            !settings[i].isHidden && editor.promoted("pressureMode"),
            "Carry over old smoothing pins")
          editor.eyes[i].click()
          check(settings[i].isHidden, "Unpin combined row")
          editor.eyes[i].click()
          pos.popup.selectItem(at: 2)
          pos.pick()
          pos.field.submit("17.5px")
          force.popup.selectItem(at: 0)
          force.pick()
          root.layoutSubtreeIfNeeded()
          check(
            pos.popup.title == "PULL" && pos.popup.itemTitles == ["None", "Basic", "Pulled string"]
              && current.values["amount"] == 35 && settings[i].field.stringValue == "17.5px",
            "Pulled string length in both rows")
          check(
            force.popup.title == "OFF" && force.popup.numberOfItems == 2 && !force.field.isEnabled
              && !force.slider.isEnabled
              && current.values["pressureAmount"] == old["pressureAmount"],
            "Pressure off keeps amount")
          capture(".cache/dyn-Pull" + theme + ".png")
          settings[i].popup.selectItem(at: 1)
          settings[i].pick()
          check(pos.popup.title == "BAS" && pos.field.stringValue == "35", "Shared position amount")
          for key in ["smoothing", "amount", "pressureMode"] { set(key, String(old[key]!), .end) }
          store.set(savedPins, forKey: editor.key)
          refresh()
          let position = editor.smoothingHeaders["smoothing"]!.frame
          let pressure = editor.smoothingHeaders["pressureMode"]!.frame
          for k in active {
            let v = editor.copies[k]
            let pressureRow = v.path == "pressureMode"
            check(
              pressureRow
                ? v.frame.minY >= pressure.maxY
                : (v.frame.minY >= position.maxY && v.frame.maxY <= pressure.minY),
              "Smoothing section " + v.path)
          }
        }
        if ["Basics", "Smoothing"].contains(editor.groups[i].name) {
          capture(".cache/group-" + editor.groups[i].name + theme + ".png")
        }
      }
      if brushes {
        editor.tabs[0].click()
        root.layoutSubtreeIfNeeded()
        let source = editor.sensor
        let size = editor.copies[0].dynamics!
        check(
          size.title == settings[0].dynamics?.title
            && !editor.copies.contains { $0.path == "output" }, "Size and dock agree")
        for (index, path) in editor.properties.enumerated() {
          let row = settings.first { $0.path == path }!
          check(
            row.dynamics != nil
              && row.dynamics?.title == (current.drivers[index].source == 0 ? "DYN" : "DYN ✓"),
            "Sensor state " + path)
        }
        check(editor.copies.first { $0.path == "hardness" }?.dynamics == nil, "No DYN for hardness")
        let old = current.drivers[0]
        size.click()
        check(
          !editor.dynamics.isHidden && editor.caption.stringValue == "Size dynamics",
          "Open size editor")
        source.popup.selectItem(at: 0)
        source.pick()
        check(
          source.popup.titleOfSelectedItem == "Dynamics off" && size.title == "DYN"
            && settings[0].dynamics?.title == "DYN", "Off state")
        let floorControl = editor.minimum
        check(
          !floorControl.isHiddenOrHasHiddenAncestor
            && floorControl.frame.minY >= editor.reset.frame.maxY
            && !settings.contains { $0.path == "minimum" }, "Minimum size in Size dynamics only")
        let before = current.values["minimum"]!
        let preview = editor.previewKey
        floorControl.send(17, .end)
        check(
          current.values["minimum"] == 17 && editor.previewKey != preview
            && current.drivers[0].source == 0, "Minimum size independent of sensor")
        floorControl.send(before, .end)
        source.popup.selectItem(at: 1)
        source.pick()
        check(size.title == "DYN ✓" && settings[0].dynamics?.title == "DYN ✓", "Enabled state")
        source.popup.selectItem(at: old.source)
        source.pick()
        capture(".cache/dyn-Size" + theme + ".png")
        let opacityButton = editor.copies[1].dynamics!
        let rect = root.convert(opacityButton.bounds, from: opacityButton)
        let p = NSPoint(x: rect.midX, y: rect.midY)
        check(
          root.hitTest(root.convert(p, to: root.superview)) === opacityButton
            && !consume(.leftMouseDown, p),
          "Switch DYN in one click")
        opacityButton.click()
        check(
          current.values["output"] == 1 && editor.caption.stringValue == "Opacity dynamics"
            && floorControl.isHidden,
          "Opacity popup")
        editor.closeDynamicsButton.click()
        editor.tabs[editor.groups.firstIndex { $0.name == "Tip & texture" }!].click()
        root.layoutSubtreeIfNeeded()
        let angle = current.drivers[3]
        editor.copies.first { $0.path == "baseAngle" }!.dynamics!.click()
        source.popup.selectItem(at: 3)
        source.pick()
        set("bend", "35", .end)
        check(
          current.drivers[0] == old && current.drivers[3].source == 3 && editor.curve.bend == 0.35,
          "Independent sensor and bend")
        set("bend", String(angle.bend * 100), .end)
        source.popup.selectItem(at: angle.source)
        source.pick()
        editor.closeDynamics()
        editor.tabs[0].click()
        size.click()
        check(
          source.popup.indexOfSelectedItem == old.source && editor.curve.bend == old.bend,
          "Recall size")
      } else {
        editor.tabs[editor.groups.firstIndex { $0.name == "Pressure" }!].click()
      }
      let graph = editor.curve
      check(
        editor.image.image != nil && graph.frame.width == graph.frame.height
          && graph.frame.width > 100, "T6 preview")
      check(
        !settings.contains { ["low", "high"].contains($0.path) }
          && (brushes
            ? editor.bend.superview === editor.dynamics
            : editor.copies.contains { $0.path == "bend" && !$0.isHidden }),
        "Direct endpoints and Bend")
      let initialPreview = editor.previewKey
      graph.lower = false
      graph.move(NSPoint(x: 7 + graph.span * 0.7, y: 7))
      check(editor.previewKey != initialPreview && graph.high == 0.7, "Upper endpoint preview")
      let upperPreview = editor.previewKey
      graph.lower = true
      graph.move(NSPoint(x: graph.span, y: graph.span))
      check(current.values["low"] == 69 && current.values["high"] == 70, "T6 nodes")
      check(editor.previewKey != upperPreview && graph.low == 0.69, "Lower endpoint preview")
      editor.reset.click()
      check(graph.low == 0 && graph.high == 1 && graph.bend == 0, "Curve reset")
      editor.closeDynamics()
      let hard = settings.firstIndex { $0.path == "hardness" }!
      editor.tabs[0].click()
      check(
        editor.curve.isHiddenOrHasHiddenAncestor && !editor.eyes[hard].isHidden, "Basics controls")
      editor.eyes[hard].click()
      editor.eyes[1].click()
      check(!settings[hard].isHidden && settings[1].isHidden, "promote hardness")
      checkModeOrder()
      editor.copies[hard].send(65, .end)
      check(settings[hard].slider.doubleValue == 65, "dock setting sync")
      editor.choices[2].click()
      check(settings[hard].isHidden && !settings[1].isHidden, "Pencil promoted settings")
      editor.choices[0].click()
      check(
        !settings[hard].isHidden && settings[1].isHidden && settings[hard].slider.doubleValue == 65,
        "Round promotions retained")
      settings[hard].send(100, .end)
      editor.eyes[hard].click()
      editor.eyes[1].click()
      capture(".cache/brush-" + theme + ".png")
      let outside = NSPoint(x: canvas.frame.maxX - 5, y: canvas.frame.midY)
      check(
        consume(.leftMouseDown, outside) && editor.panel.isHidden
          && consume(.leftMouseDragged, outside) && consume(.leftMouseUp, outside), "C8 brush")
      if brushes {
        root.layoutSubtreeIfNeeded()
        let dock = settings[0].dynamics!
        let rect = root.convert(dock.bounds, from: dock)
        check(
          root.hitTest(root.convert(NSPoint(x: rect.midX, y: rect.midY), to: root.superview))
            === dock
            && dock.frame.minX > settings[0].field.frame.maxX, "DYN beside dock value")
        dock.click()
        check(
          editor.panel.isHidden && !editor.dynamics.isHidden
            && !editor.minimum.isHiddenOrHasHiddenAncestor,
          "Open Size dynamics and minimum from dock")
        let original = current.drivers[0].source
        editor.sensor.popup.selectItem(at: original == 0 ? 1 : 0)
        editor.sensor.pick()
        check(dock.title == (original == 0 ? "DYN ✓" : "DYN"), "Dock sensor edit")
        editor.sensor.popup.selectItem(at: original)
        editor.sensor.pick()
        capture(".cache/dyn-Dock" + theme + ".png")
        check(
          consume(.leftMouseDown, outside) && editor.dynamics.isHidden
            && consume(.leftMouseUp, outside), "Dismiss dock editor without painting")
      }
      for i in [1, 2, 3, 0] {
        editor.choices[i].click()
        check(current.brush == editor.names[i], "brush choice")
        checkModeOrder()
      }
      let start = current.selected
      let original = current.layers.map { $0.name }
      let other = start == 0 ? 1 : 0
      let menu = contextMenu(for: other)
      check(
        current.selected == other && (depth ? menu.items.count > 7 : menu.items.count == 7),
        "Layer menu selection")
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

extension Shell {
  package func backspaceForTest() {
    precondition(testing && painting)
    window.makeFirstResponder(client.canvas)
    let e = NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 7,
      windowNumber: window.windowNumber, context: nil, characters: "\u{8}",
      charactersIgnoringModifiers: "\u{8}", isARepeat: false, keyCode: 51)!
    precondition(key(e))
  }
}

extension Shell {
  package func checkGroupDrop() {
    precondition(testing && depth && current.nodes[1].group)
    let id = current.nodes[1].id
    let child = current.nodes[0].id
    let outside = current.nodes[2].id
    precondition(rowTools[3].frame.minX == rowTools[11].frame.minX + 16)
    precondition(dropRow(1, NSPoint(x: 100, y: layers[0].frame.midY)) == nil)
    for thumb in [false, true] {
      let source = thumb ? rowTools[11] : layers[2]
      let dest = layers[1]
      if thumb { (rowTools[6] as! Button).click() }
      func mouse(_ type: NSEvent.EventType, _ v: NSView) -> NSEvent {
        let p = v.convert(NSPoint(x: v.bounds.maxX - 8, y: v.bounds.midY), to: nil)
        return NSEvent.mouseEvent(
          with: type, location: p, modifierFlags: [], timestamp: 10,
          windowNumber: window.windowNumber, context: nil, eventNumber: 1, clickCount: 1,
          pressure: 1)!
      }
      window.postEvent(mouse(.leftMouseUp, dest), atStart: true)
      window.postEvent(mouse(.leftMouseDragged, dest), atStart: true)
      window.sendEvent(mouse(.leftMouseDown, source))
      precondition(current.nodes[1].id == outside && current.nodes[1].parent == id)
      precondition(current.nodes[0].id == child && !layers[0].isHidden)
      precondition(rowTools[7].frame.minX == rowTools[3].frame.minX)
      run("edit.undo")
      precondition(current.nodes[2].id == outside && current.nodes[2].parent == nil)
    }
    print("Layer name and thumbnail drags, folder expansion, indentation and undo passed")
  }
}

extension Shell {
  package func checkJoinMode(drag: Bool) {
    precondition(testing && editingMode)
    let button = editingPanel.modes[drag ? 0 : 1]
    precondition(!button.isHidden)
    button.performClick(nil)
    precondition(current.values["ed.action"] == (drag ? 5 : 4))
  }
}

extension Shell {
  package func dockChecks() {
    precondition(testing && editingMode)
    precondition(client.canvas.layer?.masksToBounds == true)
    precondition(
      swatch.frame.size == backSwatch.frame.size && swatch.frame.intersects(backSwatch.frame))
    let fg = current.fg
    let bg = current.bg
    let paperColor = current.paper
    paper.performClick(nil)
    precondition(!picker.isHidden && colorTarget == "paper.color")
    precondition(flyColors.wheel.bounds.width == picker.bounds.width - 40)
    pickerHex.submit("#184870")
    flyColors.fields[0].submit("58")
    precondition(current.paper.uppercased() == "#3A4870" && current.fg == fg && current.bg == bg)
    flyColors.favorite(7, 7)
    capture(".cache/paper-picker.png")
    closePicker()
    backSwatch.performClick(nil)
    flyColors.favorite(7, 7)
    precondition(current.bg.uppercased() == "#3A4870")
    flyColors.favorite(7, -1)
    closePicker()
    resetColors.performClick(nil)
    precondition(current.fg == "#000000" && current.bg.uppercased() == "#FFFFFF")
    set("color.bg", bg, .end)
    set("color.fg", fg, .end)
    set("paper.color", paperColor, .end)
    opacity.field.selectText(nil)
    if let editor = opacity.field.currentEditor() {
      let r = opacity.field.convert(editor.bounds, from: editor)
      precondition(abs(r.midY - opacity.field.bounds.midY) <= 2)
    } else {
      preconditionFailure("Missing opacity field editor")
    }
    window.makeFirstResponder(client.canvas)
    let i = current.selected
    depthPanel.badges[i].performClick(nil)
    depthPanel.pick(depthPanel.blend.item(withTitle: "Multiply")!)
    precondition(current.nodes[i].blend == .multiply && depthPanel.badges[i].title == "M")
    run("edit.undo")
    depthPanel.percentages[i].performClick(nil)
    precondition(opacity.field.currentEditor() != nil)
    window.makeFirstResponder(client.canvas)
    let original = client.canvas.frame
    leftEdge.resize(500)
    rightEdge.resize(355)
    root.layoutSubtreeIfNeeded()
    precondition(
      leftWidth == 480 && rightWidth == 355
        && colors.wheel.bounds.width == ((dockContent - 40) * 0.8).rounded())
    precondition(client.canvas.frame.width >= 320 && depthPanel.badges[i].title == "Normal")
    precondition(root.hitTest(NSPoint(x: leftWidth - 3, y: 300)) === leftEdge)
    precondition(hexField.frame.maxX <= scroll.contentSize.width)
    capture(".cache/wide-panels.png")
    window.setContentSize(NSSize(width: 960, height: 600))
    layout()
    precondition(client.canvas.frame.width >= 320 && leftWidth >= 240 && rightWidth >= 240)
    window.setContentSize(NSSize(width: 1240, height: 800))
    layout()
    precondition(leftWidth == 480 && rightWidth == 355)
    leftEdge.resize(0)
    rightEdge.resize(0)
    precondition(client.canvas.frame == original)
    run("layer.newVector")
    run("tool.shape")
    for i in 0..<4 {
      editingPanel.shapes[i].performClick(nil)
      precondition(current.values["ed.shape"] == Double(i))
    }
    capture(".cache/shape-icons.png")
    run("tool.brush")
    print("Dock resize, clipping, color targets, centered editor, layer badges, shape icons passed")
  }
}
