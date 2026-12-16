import Artwork
import Cocoa
import Core
import MacShell

let measuring = CommandLine.arguments.contains("--measure")
let testing = CommandLine.arguments.contains("--selftest")
let app = NSApplication.shared
func hexString(_ p: Pixel) -> String {
  String(format: "#%02X%02X%02X", Int(p.x), Int(p.y), Int(p.z))
}
@MainActor final class Studio: NSObject, Client, NSApplicationDelegate {
  lazy var editUI = EditingUI(self)
  lazy var inkUI = InkUI(self)
  lazy var files = Files(self)
  var nextPage = 2
  lazy var regionUI = RegionUI(self)
  let surface = Canvas(), model = Painter()
  var shell: Shell!
  var canvas: NSView { surface }
  var doc: PaintDocument { model.current }
  var dropper = false, background = Pixel(repeating: 255)
  var changingBrush = false
  func saveBrush() {
    guard painting && !testing && !measuring else { return }
    BrushPreferences.save(model.brush, to: .standard)
  }
  func restoreBrushes(from store: UserDefaults) {
    for tip in PaintBrush.Tip.allCases {
      if let value = BrushPreferences.load(tip, from: store) {
        model.choose(tip.rawValue)
        model.brush = value
      }
    }
    model.choose("Round")
  }
  var output = 0
  var layerOnly = false
  func maskImage(_ index: Int) -> NSImage {
    NSImage(
      cgImage: Artwork.image(doc.maskThumb(index), 40, 30), size: NSSize(width: 40, height: 30))
  }
  var noThumbnails = false
  var thumbnails = [UUID: (UUID, NSImage)]()
  func thumbnail(_ index: Int) -> NSImage {
    if noThumbnails { return NSImage(size: NSSize(width: 40, height: 30)) }
    let layer = doc.layers[index]
    if let cached = thumbnails[layer.id], cached.0 == layer.version { return cached.1 }
    let image = NSImage(
      cgImage: Artwork.image(doc.thumbnail(index), 40, 30), size: NSSize(width: 40, height: 30))
    thumbnails[layer.id] = (layer.version, image)
    return image
  }
  lazy var previewStroke = recording("long", [0], P(248, 74))[0]
  func preview() -> NSImage {
    let d = PaintDocument(260, 88)
    let erase = model.erasing || model.eraseWithBrush
    if erase {
      d.loadPixels(
        Array(repeating: Pixel(82, 102, 134, 255), count: 260 * 88), width: 260, height: 88)
    }
    if model.brush.wet && !erase {
      let base = (0..<260 * 88).map {
        $0 % 260 < 130 ? Pixel(198, 46, 87, 255) : Pixel(61, 103, 205, 255)
      }
      d.loadPixels(base, width: 260, height: 88)
    }
    var brush = model.brush
    let scale = min(1, 48 / max(1, brush.size))
    brush.size *= scale
    brush.minimum *= scale
    d.begin(brush, color: model.color, erase: erase)
    for (index, raw) in previewStroke.enumerated() {
      var s = raw
      s.p += P(6, 7)
      s.pressure = 0.03 + 0.97 * Double(index) / Double(max(1, previewStroke.count - 1))
      if brushes {
        let t = Double(index) / Double(max(1, previewStroke.count - 1))
        s.tilt = P(60 * sin(t * 6.28), 40 * cos(t * 6.28))
        s.twist = 360 * t
        s.time = t * 0.2 + t * t * 1.5
      }
      d.append(s)
    }
    d.commit()
    return NSImage(
      cgImage: Artwork.image(d.flattened(transparent: false), 260, 88),
      size: NSSize(width: 260, height: 88))
  }
  var heldAt = 0.0, wasErasing = false, used = false
  func applicationDidFinishLaunching(_ notification: Notification) {
    surface.host = self
    model.round.smoothing = 1
    model.round.pressureMode = 1
    model.eraser.smoothing = 1
    model.eraser.amount = 10
    model.eraser.pressureMode = 1
    if brushes { loadMotion() }
    if painting && !testing && !measuring { restoreBrushes(from: .standard) }
    if !testing && !measuring, let i = CommandLine.arguments.firstIndex(of: "--foreground"),
      CommandLine.arguments.indices.contains(i + 1),
      let color = InkColor.decode(CommandLine.arguments[i + 1])
    {
      model.color = color
    }
    shell = Shell(self, test: testing || measuring)
    NSEvent.addLocalMonitorForEvents(matching: .tabletProximity) { [weak self] e in
      self?.surface.proximity(e)
      return e
    }
    shell.show()
    shell.refresh()
    if fileMode {
      files.start()
      if !testing && !measuring, let i = CommandLine.arguments.firstIndex(of: "--open"),
        CommandLine.arguments.indices.contains(i + 1)
      {
        files.open(URL(fileURLWithPath: CommandLine.arguments[i + 1]))
      }
    }
    NSLog("Studio started on %@", shell.window.screen?.localizedName ?? "unknown")
    if !testing && !measuring, let index = CommandLine.arguments.firstIndex(of: "--brush-settings")
    {
      shell.showBrushSettings(section: CommandLine.arguments.dropFirst(index + 1).first)
    }
    if CommandLine.arguments.contains("--gallery") { shell.showGallery() }
    if measuring { Task { await Bench(self).measure() } }
    if testing {
      Task { @MainActor in
        for _ in 0..<40 {
          if self.shell.window.isKeyWindow && self.shell.window.isVisible { break }
          try? await Task.sleep(for: .milliseconds(50))
        }
        if painting && CommandLine.arguments.contains("--stress") {
          if vectorMode {
            inkUI.stress()
          } else if fileMode {
            try! await self.saveStress()
          } else if selections {
            self.regionStress()
          } else {
            self.stressPainting()
          }
          exit(0)
        }
        await self.checks()
      }
    }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if shell.window.isVisible && !shell.allowQuit() { return .terminateCancel }
    return .terminateNow
  }
  func surround(_ color: NSColor) {
    surface.display.background = SIMD4(
      Float(color.redComponent), Float(color.greenComponent), Float(color.blueComponent), 1)
    surface.display.pending = true
  }
  func snapshot() -> Snapshot {
    var s = Snapshot()
    let b = model.brush
    let v = doc.view
    s.width = doc.width
    s.height = doc.height
    s.angle = v.angle * 180 / .pi
    s.fg = hexString(model.color)
    s.brush = b.tip.rawValue
    s.eraseWith = model.eraseWithBrush
    s.paper = hexString(doc.paper)
    s.paperVisible = doc.showPaper
    s.layers = doc.layers.map { ($0.name, $0.visible, Int(($0.opacity * 100).rounded())) }
    s.selected = doc.selected
    if painting {
      s.bg = hexString(background)
      s.locks = doc.layers.map { ($0.locked, $0.alphaLock) }
      let layer = doc.layers[doc.selected]
      if layer.locked {
        s.checked.insert("layer.toggleLock")
        s.disabled["edit.clear"] = "Unlock this layer before clearing."
        s.disabled["layer.clear"] = s.disabled["edit.clear"]
      }
      if layer.alphaLock { s.checked.insert("layer.alphaLock") }
    }
    s.dirty = model.documents.contains { $0.dirty } || !surface.samples.isEmpty
    s.checked.insert(dropper ? "tool.eyedropper" : model.erasing ? "tool.eraser" : "tool.brush")
    if v.mirror { s.checked.insert("view.mirrorX") }
    if v.vertical { s.checked.insert("view.mirrorY") }
    if !doc.canUndo { s.disabled["edit.undo"] = "Nothing to undo" }
    if !doc.canRedo { s.disabled["edit.redo"] = "Nothing to redo" }
    if depth {
      let node = doc.layers[doc.selected]
      s.nodes = doc.layers
      s.onMask = doc.onMask
      s.layerOnly = layerOnly
      if node.clipped { s.checked.insert("layer.clip") }
      if node.group && node.isolated { s.checked.insert("layer.isolated") }
      if node.mask?.enabled == false { s.checked.insert("layer.toggleMask") }
      if !node.paintable { s.disabled["layer.alphaLock"] = "Select a paint layer." }
      if !node.group { s.disabled["layer.isolated"] = "Select a group." }
      if !doc.canClip {
        s.disabled["layer.clip"] = "A paint layer or isolated group is required below."
      }
      if let reason = doc.mergeBlock { s.disabled["layer.mergeDown"] = reason }
      if !doc.canRemove { s.disabled["layer.delete"] = "Keep at least one layer." }
      if node.mask == nil { s.disabled["layer.toggleMask"] = "Add a mask first." }
      if node.mask == nil || !node.paintable || doc.isLocked(doc.selected) {
        s.disabled["layer.applyMask"] = "Select an unlocked paint layer with a mask."
      }
      if let reason = doc.paintBlock {
        s.disabled["edit.clear"] = reason
        s.disabled["layer.clear"] = reason
      }
      if let a = doc.previewAdjustment { s.nodes[doc.selected].adjustment = a }
    }
    if doc.layers.count == 1 { s.disabled["layer.delete"] = "Keep at least one layer." }
    s.values = [
      "size": b.size, "opacity": 100 * b.opacity, "low": 100 * b.low, "high": 100 * b.high,
      "bend": 100 * b.bend, "smoothing": Double(b.smoothing),
      "pressureMode": Double(b.pressureMode), "amount": b.amount,
      "pressureAmount": b.pressureAmount, "taper": b.taper, "minimum": b.minimum,
      "endTaper": b.endTaper ? 1 : 0,
      "layer.opacity": 100 * (doc.previewOpacity ?? doc.layers[doc.selected].opacity),
    ]
    s.values["antialias"] = Double(b.antialias)
    s.values["hardness"] = 100 * b.hardness
    s.values["grain"] = 100 * b.grain
    s.values["flow"] = 100 * b.flow
    s.values["rate"] = b.rate
    s.values["spray"] = b.spray ? 1 : 0
    if brushes { motionSnapshot(&s) }
    s.values["zoom"] = v.zoom * surface.scale
    let flip = (v.mirror ? " · Mirror H" : "") + (v.vertical ? " · Mirror V" : "")
    let memory = String(format: "%.1f MB", Double(doc.historyBytes) / 1e6)
    s.status =
      "\(Int((v.zoom*surface.scale*100).rounded()))% · \(Int(s.angle.rounded()))°\(flip) · \(b.tip.rawValue) \(Int(b.size)) px · \(doc.layers[doc.selected].name) · Undo \(memory)"
    if painting {
      s.status =
        (dropper ? "Eyedropper" : model.erasing || model.eraseWithBrush ? "Erase" : "Paint " + s.fg)
        + " · " + s.status
    }
    if depth {
      if dropper {
        s.status = (layerOnly ? "Layer only · " : "Composite · ") + s.status
      } else if doc.onMask {
        s.status = "MASK · " + s.status
      }
    }
    if selections { regionUI.snapshot(&s) }
    if vectorMode { inkUI.snapshot(&s) }
    if editingMode { editUI.snapshot(&s) }
    if tabMode { tabSnapshot(&s) }
    if surface.eraserNearby && doc.floating == nil {
      s.checked = s.checked.filter { !$0.hasPrefix("tool.") }
      s.checked.insert("tool.eraser")
      s.values["pen.eraser"] = 1
      s.status =
        "Pen eraser · " + String(Int(model.eraser.size)) + " px · " + doc.layers[doc.selected].name
    }
    return s
  }
  func held(_ id: String, _ down: Bool) {
    surface.drain()
    if id == "tool.pan" {
      surface.pan = down
      shell.window.invalidateCursorRects(for: surface)
      return
    }
    if selections && doc.floating != nil { return }
    if selections && down { regionUI.reset() }
    if down {
      dropper = false
      heldAt = ProcessInfo.processInfo.systemUptime
      wasErasing = model.erasing
      used = false
      model.erasing = true
    } else {
      model.erasing =
        used || ProcessInfo.processInfo.systemUptime - heldAt > 0.35 ? wasErasing : !wasErasing
    }
  }
  func run(_ id: String) {
    surface.drain()
    let center = surface.center
    let scale = surface.scale
    if doc.active { return }
    if fileMode && files.command(id) { return }
    if tabMode && tabCommand(id) { return }
    if editingMode && editUI.run(id) {
      surface.display.pending = true
      return
    }
    if vectorMode && inkUI.run(id) {
      surface.display.pending = true
      return
    }
    if selections && regionUI.run(id) {
      surface.display.pending = true
      return
    }
    switch id {
    case "file.import", "file.exportOnPaper", "file.exportTransparent":
      Artwork.file(id, doc: doc, window: shell.window) { [weak self] msg in
        guard let self else { return }
        self.surface.display.pending = true
        self.shell.refresh()
        if let msg { self.shell.message(msg) }
      }
    case "layer.newGroup", "layer.wrapInGroup": doc.wrapGroup()
    case "layer.moveOut": doc.moveOut()
    case "layer.clip": doc.toggleClip()
    case "layer.isolated": doc.toggleIsolation()
    case "layer.addMask": doc.addMask()
    case "layer.toggleMask": doc.toggleMask()
    case "layer.deleteMask": doc.removeMask()
    case "layer.applyMask": doc.applyMask()
    case "layer.mergeDown": if let note = doc.mergeDown() { shell.message(note) }
    case "layer.duplicate": doc.duplicate()
    case "layer.toggleLock", "layer.alphaLock": doc.lock(alpha: id == "layer.alphaLock")
    case "edit.clear", "layer.clear": doc.clear()
    case "color.swap":
      let old = model.color
      model.color = background
      background = old
    case "tool.eyedropper": dropper = true
    case "edit.undo": doc.undo()
    case "edit.redo": doc.redo()
    case "layer.new": doc.addLayer()
    case "layer.delete": doc.deleteLayer()
    case "layer.toggleVisible": doc.toggleVisibility()
    case "view.fit": surface.fit()
    case "view.actual": doc.view.adjust(about: center, scale: scale, zoom: 1)
    case "view.zoomIn", "view.zoomOut":
      doc.view.step(id == "view.zoomIn", center: center, scale: scale)
    case "view.rotateLeft", "view.rotateRight", "view.resetRotation":
      let angle = doc.view.angle * 180 / .pi
      doc.view.adjust(
        about: center, scale: scale,
        degrees: id == "view.resetRotation" ? 0 : angle + (id == "view.rotateLeft" ? -15 : 15))
    case "view.mirrorX", "view.mirrorY":
      doc.view.adjust(
        about: center, scale: scale, flipX: id == "view.mirrorX", flipY: id == "view.mirrorY")
    case "tool.brush", "tool.eraser":
      dropper = false
      model.erasing = id == "tool.eraser"
    case "brush.smaller", "brush.larger":
      defer { saveBrush() }
      let n = model.brush.size
      model.brush.size = min(
        300, max(1, n + (id == "brush.larger" ? 1 : -1) * max(1, (n * 0.125).rounded())))
    default: break
    }
    surface.display.pending = true
  }
  func setValue(_ key: String, _ value: String, _ phase: MacShell.Phase) {
    surface.drain()
    let n = Double(value.replacingOccurrences(of: "°", with: "")) ?? 0
    guard n.isFinite, !doc.active else { return }
    if editingMode && editUI.set(key, n, phase) { return }
    if vectorMode && inkUI.set(key, n, phase) { return }
    if selections && regionUI.set(key, n, phase) { return }
    let before = model.brush
    defer {
      if phase == .end && key != "brush.current" && (before != model.brush || changingBrush) {
        saveBrush()
        changingBrush = false
      } else if phase == .change && before != model.brush {
        changingBrush = true
      }
    }
    if brushes && motionSetting(key, n) { return }
    let i = Int(value) ?? 0
    switch key {
    case "brush.current":
      model.choose(value)
      dropper = false
    case "brush.paintOrErase": model.eraseWithBrush = value == "erase"
    case "antialias": model.brush.antialias = Int(n)
    case "hardness": model.brush.hardness = n / 100
    case "grain": model.brush.grain = n / 100
    case "flow": model.brush.flow = n / 100
    case "rate": model.brush.rate = n
    case "spray": model.brush.spray = n > 0
    case "size": model.brush.size = n
    case "opacity": model.brush.opacity = n / 100
    case "low": model.brush.low = min(n / 100, model.brush.high - 0.01)
    case "high": model.brush.high = max(n / 100, model.brush.low + 0.01)
    case "bend": model.brush.bend = n / 100
    case "smoothing": model.brush.smoothing = Int(n)
    case "pressureMode": model.brush.pressureMode = Int(n)
    case "amount": model.brush.amount = n
    case "pressureAmount": model.brush.pressureAmount = n
    case "taper": model.brush.taper = n
    case "minimum": model.brush.minimum = n
    case "endTaper": model.brush.endTaper = n > 0
    case "view.zoom": doc.view.adjust(about: surface.center, scale: surface.scale, zoom: n)
    case "view.angle": doc.view.adjust(about: surface.center, scale: surface.scale, degrees: n)
    case "color.fg", "color.bg", "paper.color":
      guard let pixel = InkColor.decode(value) else {
        shell.message("Enter three or six hexadecimal digits.")
        return
      }
      if key == "color.bg" {
        background = pixel
      } else if key == "color.fg" {
        model.color = pixel
      } else {
        doc.setPaper(pixel, visible: doc.showPaper)
      }
    case "pick.layer": layerOnly = n > 0
    case "layer.target": doc.onMask = value == "mask" && doc.layers[doc.selected].mask != nil
    case "layer.blend":
      if phase == .end {
        if let mode = Blend(rawValue: value) { doc.setBlend(mode) } else { doc.previewBlend = nil }
      } else {
        doc.previewBlend = Blend(rawValue: value)
      }
    case "layer.adjust": if let kind = Adjustment.Kind(rawValue: value) { doc.addAdjustment(kind) }
    case "layer.settings":
      if var a = doc.layers[doc.selected].adjustment {
        let values = value.split(separator: ",").compactMap { Double($0) }
        guard values.count == a.values.count, values.allSatisfy({ $0.isFinite }) else { return }
        a.values = values
        if phase == .end { doc.changeAdjustment(a) } else { doc.previewAdjustment = a }
      }
    case "layer.name": doc.rename(value)
    case "layer.move": doc.move(to: i)
    case "layer.current": doc.select(i)
    case "layer.visible":
      if value == "paper" {
        doc.setPaper(doc.paper, visible: !doc.showPaper)
      } else {
        doc.select(i)
        doc.toggleVisibility()
      }
    case "layer.opacity":
      doc.previewOpacity = phase == .end ? nil : n / 100
      doc.invalidateAll()
      if phase == .end { doc.setOpacity(n / 100) }
    default: break
    }
    surface.display.pending = true
  }
}
let studio = MainActor.assumeIsolated { Studio() }
app.delegate = studio
app.setActivationPolicy(.regular)
NSEvent.isMouseCoalescingEnabled = false
app.run()
