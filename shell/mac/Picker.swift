import Cocoa

extension Shell {
  func preparePicker() {
    root.addSubview(picker)
    picker.isHidden = true
    picker.layer?.borderWidth = 1
    picker.layer?.cornerRadius = 8
    _ = flyColors
    pickerHex.submit = { [weak self] text in
      guard let self else { return }
      self.set(self.colorTarget, text, .end)
    }
    pickerHex.setAccessibilityLabel("Hex color")
    shield = NSEvent.addLocalMonitorForEvents(matching: [
      .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged,
      .otherMouseDragged, .leftMouseUp, .rightMouseUp, .otherMouseUp, .tabletPoint,
    ]) { [weak self] e in
      guard let self, e.window === self.window else { return e }
      let p = self.root.convert(e.locationInWindow, from: nil)
      return self.consume(e.type, p) ? nil : e
    }
  }
  func consume(_ type: NSEvent.EventType, _ p: NSPoint) -> Bool {
    if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(type) {
      if brushes && picker.isHidden && type == .leftMouseDown,
        let button = root.hitTest(root.convert(p, to: root.superview)) as? Button,
        let row = button.superview as? Setting, row.dynamics === button,
        button !== editor.anchor
      {
        if !editor.panel.isHidden && row.superview === left {
          editor.close()
        } else {
          editor.closeDynamics()
        }
        blocking = false
        return false
      }
      if brushes && !editor.dynamics.isHidden {
        if editor.dynamics.frame.contains(p) { return false }
        editor.closeDynamics()
        blocking = true
        return true
      }
      if painting && !editor.panel.isHidden && !editor.panel.frame.contains(p) {
        editor.close()
        blocking = true
        return true
      }
      blocking = !picker.isHidden && !picker.frame.contains(p)
      if blocking { closePicker() }
    }
    if blocking {
      if [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(type) { blocking = false }
      return true
    }
    return type == .tabletPoint
      && ((brushes && !editor.dynamics.isHidden) || !picker.isHidden
        || (painting && !editor.panel.isHidden))
  }
  func positionPicker() {
    let fg = colorTarget != "paper.color"
    let opener = fg ? (colorTarget == "color.bg" ? backSwatch : swatch) : paper
    let p = root.convert(opener.bounds, from: opener)
    let w = min(
      leftWidth, root.bounds.width - rightWidth - leftWidth, max(minLeft, root.bounds.height - 140))
    let body = flyColors.arrange(w - 2 * pad)
    let h = body + 2 * pad + 64
    picker.place(pickerTitle, pad, pad, w - 2 * pad, 18)
    picker.place(preview, pad, pad + 24, 48, 28)
    picker.place(pickerHex, pad + 60, pad + 26, w - 2 * pad - 60, 24)
    picker.place(flyColors.box, pad, pad + 64, w - 2 * pad, body)
    root.place(
      picker, fg ? leftWidth : root.bounds.width - rightWidth - w,
      min(root.bounds.height - h - pad, max(pad, p.midY - h / 2)), w, h)
  }
  func choose(_ key: String) {
    colorTarget = key
    pickerTitle.stringValue =
      key == "paper.color"
      ? "Paper color" : key == "color.bg" ? "Background color" : "Foreground color"
    positionPicker()
    picker.isHidden = false
    refreshPicker()
    window.makeFirstResponder(client.canvas)
  }
  func refreshPicker() {
    guard !picker.isHidden else { return }
    pickerTitle.textColor = color("text")
    pickerHex.drawsBackground = false
    pickerHex.layer?.backgroundColor = color("panel").cgColor
    pickerHex.textColor = color("text")
    pickerHex.layer?.borderColor = color("border").cgColor
    preview.layer?.borderWidth = 1
    preview.layer?.borderColor = color("border").cgColor
    preview.layer?.cornerRadius = 4
    preview.layer?.backgroundColor = hex(flyColors.value).cgColor
    if pickerHex.currentEditor() == nil { pickerHex.stringValue = flyColors.value }
    flyColors.refresh()
  }
  func closePicker() {
    picker.isHidden = true
    window.makeFirstResponder(
      colorTarget == "color.fg" ? swatch : colorTarget == "color.bg" ? backSwatch : paper)
  }
}
