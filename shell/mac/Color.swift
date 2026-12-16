import Cocoa
import Core

final class Wheel: Box {
  var selected = InkColor()
  var draggingHue = false
  var send: (String) -> Void = { _ in }
  var cached: CGImage?, cachedHue = -1.0
  var radius: Double { bounds.width / 2 }
  func update(_ p: P) {
    if draggingHue { selected.onRing(p) } else { selected.triangle(p / 0.74) }
    send(selected.hex)
    needsDisplay = true
  }
  func point(_ event: NSEvent) -> P {
    let p = convert(event.locationInWindow, from: nil)
    return P(p.x, p.y) / radius - P(repeating: 1)
  }
  override func mouseDown(with e: NSEvent) {
    let p = point(e)
    draggingHue = hypot(p.x, p.y) > 0.79
    update(p)
  }
  override func mouseDragged(with e: NSEvent) { update(point(e)) }
  override func draw(_ dirtyRect: NSRect) {
    let n = Int(bounds.width * (window?.backingScaleFactor ?? 1))
    guard n > 0 else { return }
    if cachedHue != selected.hue || cached?.width != n {
      var pixels = [Pixel](repeating: .zero, count: n * n)
      var color = selected
      for y in 0..<n {
        for x in 0..<n {
          let p = (P(Double(x), Double(y)) + P(repeating: 0.5)) * (2 / Double(n)) - P(repeating: 1)
          let d = p.x * p.x + p.y * p.y
          if d >= 0.64 && d <= 1 {
            color.saturation = 1
            color.value = 1
            color.onRing(p)
          } else if d <= 0.74 * 0.74 && p.x >= -0.37 && abs(p.y) <= (0.74 - p.x) / sqrt(3) {
            color.hue = selected.hue
            color.triangle(p / 0.74)
          } else {
            continue
          }
          pixels[y * n + x] = color.rgb
        }
      }
      cached = CGImage(
        width: n, height: n, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: n * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: CGDataProvider(data: pixels.withUnsafeBytes { Data($0) } as CFData)!, decode: nil,
        shouldInterpolate: true, intent: .defaultIntent)
      cachedHue = selected.hue
    }
    let c = NSGraphicsContext.current!.cgContext
    c.saveGState()
    c.translateBy(x: 0, y: bounds.height)
    c.scaleBy(x: 1, y: -1)
    c.draw(cached!, in: bounds)
    c.restoreGState()
    for p in [selected.ring * 0.9, selected.point * 0.74] {
      let dot = NSBezierPath(
        ovalIn: NSRect(x: radius * (1 + p.x) - 5, y: radius * (1 + p.y) - 5, width: 10, height: 10))
      NSColor.black.setStroke()
      dot.lineWidth = 4
      dot.stroke()
      NSColor.white.setStroke()
      dot.lineWidth = 2
      dot.stroke()
    }
  }
}
private final class Favorites: Box {
  var slots = Array(repeating: "", count: 8)
  var tap: (Int, Int) -> Void = { _, _ in }
  var gapWidth: Double { (bounds.width - 8 * size("favoriteSwatch")) / 7 }
  func index(_ p: NSPoint) -> Int { min(7, max(0, Int(p.x / (size("favoriteSwatch") + gapWidth)))) }
  override func mouseDown(with e: NSEvent) {
    let source = index(convert(e.locationInWindow, from: nil))
    guard let up = window?.nextEvent(matching: .leftMouseUp) else { return }
    let p = convert(up.locationInWindow, from: nil)
    if bounds.contains(p) { tap(source, index(p)) }
  }
  override func rightMouseDown(with e: NSEvent) {
    let m = NSMenu()
    let item = m.addItem(
      withTitle: "Clear favorite", action: #selector(clearSlot(_:)), keyEquivalent: "")
    item.target = self
    item.tag = index(convert(e.locationInWindow, from: nil))
    item.isEnabled = !slots[item.tag].isEmpty
    NSMenu.popUpContextMenu(m, with: e, for: self)
  }
  @objc func clearSlot(_ item: NSMenuItem) { tap(item.tag, -1) }
  override func draw(_ dirtyRect: NSRect) {
    let w = size("favoriteSwatch")
    for (i, s) in slots.enumerated() {
      let r = NSRect(x: Double(i) * (w + gapWidth) + 0.5, y: 0.5, width: w - 1, height: w - 1)
      let b = NSBezierPath(roundedRect: r, xRadius: 4, yRadius: 4)
      if !s.isEmpty {
        hex(s).setFill()
        b.fill()
      }
      NSColor.separatorColor.setStroke()
      b.stroke()
      if s.isEmpty {
        NSColor.secondaryLabelColor.setStroke()
        NSBezierPath.strokeLine(
          from: NSPoint(x: r.midX - 4, y: r.midY), to: NSPoint(x: r.midX + 4, y: r.midY))
        NSBezierPath.strokeLine(
          from: NSPoint(x: r.midX, y: r.midY - 4), to: NSPoint(x: r.midX, y: r.midY + 4))
      }
    }
  }
}
@MainActor final class Colors {
  unowned let shell: Shell
  let wheel = Wheel(), box = Box(), fields = [Field(), Field(), Field()]
  private let favorites = Favorites()
  init(_ s: Shell) {
    shell = s
    s.left.addSubview(box)
    let side = size("colorWheel.diameter")
    box.place(wheel, (leftWidth - 2 * pad - side) / 2, 0, side, side)
    wheel.send = { [weak s] value in s?.set("color.fg", value, .end) }
    for (i, f) in fields.enumerated() {
      let name = ["R", "G", "B"][i]
      box.place(label(name), Double(i) * 75, side + 11, 14, 18)
      box.place(f, Double(i) * 75 + 16, side + 6, 51, 24)
      f.setAccessibilityLabel(name)
      f.submit = { [weak self] value in
        guard let self, let v = Int(value), var p = InkColor.decode(self.shell.current.fg) else {
          return
        }
        p[i] = UInt8(clamping: v)
        self.wheel.selected.read(p)
        self.shell.set("color.fg", self.wheel.selected.hex, .end)
      }
    }
    box.place(favorites, 0, side + 39, leftWidth - 2 * pad, 24)
    favorites.toolTip = "Click to save or pick, drag to swap, right-click to clear"
    if let stored = s.store.stringArray(forKey: "studio.favorites"), stored.count == 8,
      stored.allSatisfy({
        $0.isEmpty || ($0.hasPrefix("#") && $0.count == 7 && InkColor.decode($0) != nil)
      })
    {
      favorites.slots = stored
    }
    favorites.tap = { [weak self] a, b in self?.favorite(a, b) }
  }
  func favorite(_ a: Int, _ b: Int) {
    if b < 0 {
      favorites.slots[a] = ""
    } else if a != b {
      favorites.slots.swapAt(a, b)
    } else if favorites.slots[a].isEmpty {
      favorites.slots[a] = shell.current.fg
    } else {
      shell.set("color.fg", favorites.slots[a], .end)
    }
    shell.store.set(favorites.slots, forKey: "studio.favorites")
    favorites.needsDisplay = true
  }
  func refresh() {
    guard let p = InkColor.decode(shell.current.fg) else { return }
    if p != wheel.selected.rgb {
      wheel.selected.read(p)
      wheel.needsDisplay = true
    }
    for (i, f) in fields.enumerated() {
      if f.currentEditor() == nil { f.stringValue = String(p[i]) }
      f.backgroundColor = shell.color("panelRaised")
      f.textColor = shell.color("text")
      f.layer?.borderColor = shell.color("border").cgColor
    }
  }
}
