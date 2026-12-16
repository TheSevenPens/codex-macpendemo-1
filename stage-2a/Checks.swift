import Cocoa
import Core
import MacShell

private func verify(_ ok: Bool, _ reason: String) {
  if !ok {
    NSLog("FAILED %@", reason)
    exit(1)
  }
}
extension Studio {
  func pixels(_ w: Int, _ h: Int, _ scale: Double) -> [Pixel] {
    let t = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
    t.usage = [.renderTarget, .shaderRead]
    let target = surface.display.gpu.makeTexture(descriptor: t)!
    surface.display.render(doc, scale, into: target)
    var result = [Pixel](repeating: .zero, count: w * h)
    result.withUnsafeMutableBytes {
      target.getBytes(
        $0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    }
    return result
  }
  func checks() async {
    historyChecks()
    verify(shell.window.firstResponder === surface, "canvas startup focus")
    surface.tick()
    for theme in ["Light", "Dark"] {
      shell.exercise(theme)
      shell.capture((painting ? ".cache/painting-" : ".cache/studio-") + theme + ".png")
    }
    replayCanvas()
    let parent = doc
    model.add(PaintDocument(1001, 777))
    surface.fit()
    shell.refresh()
    verify(snapshot().width == 1001 && snapshot().height == 777, "second document")
    run("layer.new")
    for (phase, n) in [
      (MacShell.Phase.begin, "100"), (.change, "50"), (.change, "35"), (.end, "20"),
    ] { setValue("layer.opacity", n, phase) }
    verify(doc.layers[2].opacity == 0.2, "drag")
    run("edit.undo")
    verify(doc.layers[2].opacity == 1, "one step opacity")
    run("layer.delete")
    run("edit.undo")
    verify(parent.layers.count == 3 && doc.layers.count == 4, "front layer")
    let point = P(45, 55)
    model.round.size = 20
    model.round.smoothing = 0
    model.round.pressureMode = 0
    model.color = Pixel(215, 44, 89, 255)
    doc.view = ViewMap()
    surface.samples = [(.down, Sample(point, 0, 1)), (.up, Sample(P(900, 600), 1, 0))]
    surface.drain()
    for scale in [1.0, 1.25, 1.5, 2, 2.25, 3] {
      doc.view = ViewMap(1 / scale)
      let a = pixels(96, 96, scale)
      for y in 0..<96 {
        for x in 0..<96 {
          let p = doc.pixel(x, y)
          verify(
            a[y * 96 + x] == Pixel(p.z, p.y, p.x, p.w), "100% Metal pixel \(x),\(y) scale \(scale)")
        }
      }
      doc.view = ViewMap(1 / scale, .pi / 2, false, P(96 / scale, 0))
      let b = pixels(96, 96, scale)
      for y in 0..<96 {
        for x in 0..<96 { verify(b[y * 96 + x] == a[(95 - x) * 96 + y], "rotated pixel") }
      }
    }
    doc.view = ViewMap()
    held("tool.eraser", true)
    held("tool.eraser", false)
    verify(model.erasing, "tap E")
    run("tool.brush")
    held("tool.eraser", true)
    surface.samples = [(.down, Sample(point, 2, 1)), (.up, Sample(point, 3, 0))]
    held("tool.eraser", false)
    verify(!model.erasing && doc.pixel(45, 55) == Pixel(repeating: 255), "held E")
    run("edit.undo")
    let before = pixels(96, 96, 1)
    run("layer.toggleVisible")
    surface.samples = [(.down, Sample(point, 0, 1)), (.up, Sample(point, 1, 0))]
    surface.drain()
    run("layer.toggleVisible")
    verify(before == pixels(96, 96, 1), "hidden layer")
    model.focus(0)
    shell.refresh()
    verify(doc === parent && !doc.dirty, "first document unchanged")
    if painting {
      await shell.checkShortcutSheet()
      paintingChecks()
      if depth { depthChecks() }
      if brushes { brushChecks() }
      if selections {
        selectionChecks()
        eraserChecks()
      }
      if tabMode { tabChecks() }
      if fileMode { try! await fileChecks() }
      if vectorMode { inkUI.checks() }
      if editingMode {
        editUI.checks()
        model.add(PaintDocument(160, 120))
        shell.refresh()
        shell.dockChecks()
        model.removeTestDocument()
        shell.refresh()
      }
    } else {
      qualify()
      await screenCheck()
    }
    print("Studio passed display-scale, layer, history, keyboard and document checks")
    exit(0)
  }
}
extension Studio {
  func replayCanvas() {
    let original = doc
    model.add(PaintDocument())
    surface.fit()
    shell.refresh()
    let replay = recording("fast", [0], P(4000, 3000))[0]
    let view = doc.view
    for (i, s) in replay.enumerated() {
      var q = s
      q.p = view.screen(s.p)
      surface.samples.append((i == 0 ? .down : .move, q))
      if i % 3 == 2 { surface.drain() }
    }
    surface.samples.append((.up, replay.last!))
    surface.tick()
    verify(doc.canUndo && !doc.active, "queued replay")
    let painted = pixels(758, 742, 1)
    run("edit.undo")
    let blank = pixels(758, 742, 1)
    verify(painted != blank && !doc.canUndo, "replay stroke count")
    run("edit.redo")
    verify(pixels(758, 742, 1) == painted, "replay exact redo")
    run("edit.undo")
    let sample = P(1822, 1234)
    doc.view = ViewMap(2.5, 0.45, true)
    doc.view.pan = surface.center - doc.view.screen(sample)
    let pt = surface.convert(NSPoint(x: surface.center.x, y: surface.center.y), to: nil)
    for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
      let event = NSEvent.mouseEvent(
        with: type, location: pt, modifierFlags: [], timestamp: 2,
        windowNumber: shell.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
        pressure: 0)!
      shell.window.sendEvent(event)
    }
    surface.tick()
    verify(doc.pixel(1822, 1234).x == 0, "AppKit mouse through inverse view")
    run("edit.undo")
    model.focus(0)
    surface.fit()
    shell.refresh()
    verify(doc === original, "return to original")
  }
}

extension Studio {
  func eraserChecks() {
    let d = PaintDocument(100, 100)
    model.add(d)
    d.view = ViewMap()
    let point = P(50, 50)
    var brush = model.round
    brush.size = 35
    d.begin(brush, color: Pixel(20, 40, 60, 255), erase: false)
    d.append(Sample(point, 0, 1))
    d.commit()
    let before = d.layers
    shell.refresh()
    for tool in ["tool.fill", "tool.select", "tool.eyedropper"]
      + (editingMode ? ["tool.shape"] : [])
    {
      shell.depthAction(tool)
      precondition(snapshot().checked.contains(tool))
      surface.proximity(777, true)
      let state = snapshot()
      precondition(state.checked.contains("tool.eraser") && !state.checked.contains(tool))
      for force in [1.0, 0.0] {
        surface.route(
          Sample(point, 1 - force, force, nil, nil, 32, "eraser", 777), contact: force > 0)
      }
      surface.drain()
      precondition(d.planeAt(d.selected)[5050].w == 0)
      surface.proximity(777, nil)
      precondition(snapshot().checked.contains(tool))
      d.undo()
      precondition(d.layers == before)
    }
    shell.depthAction("tool.brush")
    model.removeTestDocument()
    shell.refresh()
    print(
      "Physical eraser routing, temporary palette, tool restore and undo passed with simulated input"
    )
  }
}
