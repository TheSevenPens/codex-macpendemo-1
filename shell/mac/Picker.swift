import Cocoa

extension Shell {
  func preparePicker() {
    root.addSubview(picker)
    picker.isHidden = true
    picker.layer?.borderWidth = 1
    picker.layer?.cornerRadius = 8
    picker.place(preview, pad, pad, 40, 3 * row)
    for (i, slider) in channels.enumerated() {
      slider.maxValue = 255
      slider.trackFillColor = [NSColor.systemRed, .systemGreen, .systemBlue][i]
      slider.setAccessibilityLabel(["Red", "Green", "Blue"][i])
      picker.place(slider, 60, pad + CGFloat(i) * row, 160, small)
      slider.change = { [weak self] _, _ in
        guard let self else { return }
        let text =
          "#" + self.channels.map { String(format: "%02X", Int($0.doubleValue.rounded())) }.joined()
        self.preview.layer?.backgroundColor = hex(text).cgColor
        self.set(self.colorTarget, text, .end)
      }
    }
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
    return type == .tabletPoint && (!picker.isHidden || (painting && !editor.panel.isHidden))
  }
  func positionPicker() {
    let fg = colorTarget != "paper.color"
    let opener = fg ? (colorTarget == "color.bg" ? backSwatch : swatch) : paper
    let p = root.convert(opener.bounds, from: opener)
    let h = 2 * pad + 3 * row
    let w = leftWidth
    root.place(
      picker, fg ? leftWidth : root.bounds.width - rightWidth - w,
      min(root.bounds.height - h - pad, max(pad, p.midY - h / 2)), w, h)
  }
  func choose(_ key: String) {
    colorTarget = key
    let c = hex(key == "paper.color" ? current.paper : key == "color.bg" ? current.bg : current.fg)
    preview.layer?.backgroundColor = c.cgColor
    for (slider, v) in zip(channels, [c.redComponent, c.greenComponent, c.blueComponent]) {
      slider.doubleValue = v * 255
    }
    positionPicker()
    picker.isHidden = false
    window.makeFirstResponder(channels[0])
  }
  func closePicker() {
    picker.isHidden = true
    window.makeFirstResponder(
      colorTarget == "color.fg" ? swatch : colorTarget == "color.bg" ? backSwatch : paper)
  }
}
