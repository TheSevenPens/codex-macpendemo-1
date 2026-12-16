import Artwork
import Cocoa
import Core
import MacShell

extension Studio {
  func paintingChecks() {
    let original = model.front
    let d = PaintDocument(200, 150)
    model.add(d)
    let p = P(80, 66)
    d.view = ViewMap(2, 0.55, true)
    d.view.pan = surface.center - d.view.screen(p)
    model.color = Pixel(41, 99, 80, 255)
    model.begin(Sample(surface.center, 0, 1))
    d.commit()
    let rev = d.revision
    let png = try! Artwork.png(d, transparent: true)
    for theme in ["Light", "Dark", "System"] {
      shell.themeForTest(theme)
      model.color = Pixel(0, 0, 0, 255)
      let pt = surface.convert(NSPoint(x: surface.center.x, y: surface.center.y), to: nil)
      for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
        let e = NSEvent.mouseEvent(
          with: type, location: pt, modifierFlags: .option, timestamp: 5,
          windowNumber: shell.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
          pressure: 0)!
        shell.window.sendEvent(e)
      }
      surface.drain()
      precondition(model.color == Pixel(41, 99, 80, 255) && d.revision == rev)
      let encoded = try! Artwork.png(d, transparent: true)
      precondition(png == encoded)
    }
    // Clear through the shell key path, then undo exactly once.
    shell.backspaceForTest()
    precondition(d.revision == rev + 1 && d.flattened(transparent: true).allSatisfy { $0.w == 0 })
    d.undo()
    let restored = try! Artwork.png(d, transparent: true)
    precondition(restored == png)
    d.lock(alpha: false)
    shell.refresh()
    let locked = d.revision
    shell.backspaceForTest()
    precondition(d.revision == locked)
    d.undo()
    let previewRevision = d.revision
    for tip in ["Pencil", "Round", "Airbrush", "Eraser"] {
      model.choose(tip)
      let result = preview()
      precondition(result.size.width > 0 && d.revision == previewRevision && d.layers.count == 3)
    }
    model.choose("Round")
    model.focus(original)
    surface.fit()
    shell.refresh()
    print("Stage 2B passed eyedropper, theme-independent PNG and isolated preview checks")
  }

  // Accelerated timeline, work includes the GPU fence. Display-link intervals are measured separately.
  func stressPainting() {
    let scale = 2.25
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: 1706, height: 1670, mipmapped: false)
    desc.usage = [.renderTarget, .shaderRead]
    let target = surface.display.gpu.makeTexture(descriptor: desc)!
    func frame(_ t: Double) -> Double {
      let start = now()
      surface.drain()
      _ = doc.tick(t)
      surface.display.render(doc, scale, into: target)
      return (now() - start) * 1000
    }
    func trial(_ name: String, _ mode: String, _ zoom: Double) {
      let d = PaintDocument()
      model.add(d)
      if depth && !brushes { buildDepthScene(d) }
      if brushes && mode != "radial" {
        let half =
          Array(repeating: Pixel(183, 28, 69, 255), count: 2000)
          + Array(repeating: Pixel(45, 73, 217, 255), count: 2000)
        var base = [Pixel]()
        base.reserveCapacity(12_000_000)
        for _ in 0..<3000 { base.append(contentsOf: half) }
        d.loadPixels(base, width: 4000, height: 3000)
        if mode == "empty" { d.addLayer() }
      }
      surface.fit()
      if zoom == 2 { d.view.adjust(about: surface.center, scale: scale, zoom: 2) }
      model.choose(name)
      let big =
        (brushes && mode != "radial") || mode == "max" || mode == "upright" || mode == "still"
        || mode == "taper"
      model.brush.size = big ? 300 : name == "Pencil" ? 8 : name == "Airbrush" ? 80 : 16
      if brushes {
        model.brush.motion?.shape = name == "Round" && big ? 3 : 0
        model.brush.motion?.visible = mode == "empty" && name == "Smudge"
        if mode == "radial" {
          d.guides.symmetry = 4
          d.guides.copies = 12
        }
      }
      model.brush.spray = mode == "still"
      model.brush.endTaper = mode == "taper"
      model.brush.taper = mode == "taper" ? 1000 : 0
      if mode == "taper" { model.brush.amount = 80 }
      model.color = Pixel(84, 102, 231, 255)
      var samples = recording(big ? "figureEight" : "fast", [0], surface.center * 2)[0]
      if depth && name == "Eraser" {
        d.begin(PaintBrush.roundTip(300), color: Pixel(50, 80, 180, 255), erase: false)
        for sample in samples { d.append(sample) }
        d.commit()
      } else if name == "Eraser" || mode == "import" {
        d.importLayer(Array(repeating: Pixel(190, 140, 55, 255), count: 12_000_000), named: "Base")
        if name != "Eraser" { d.addLayer() }
      }
      if name == "Pencil" {
        for i in samples.indices { samples[i].tilt = mode == "upright" ? .zero : P(65, 0) }
      }
      let rev = d.revision
      noThumbnails = mode == "no-thumb"
      shell.refresh()
      let setup = frame(0)
      var cold = 0.0
      var warm = 0.0
      var priorOps = 0
      var warmOps = 0
      if depth && !brushes {
        let p = Sample(surface.center, 0, 1)
        model.begin(p)
        let t = now()
        let before = d.operations
        _ = d.pixel(2000, 1500)
        priorOps = d.operations - before
        cold = (now() - t) * 1000
        let t2 = now()
        let ops = d.operations
        _ = d.pixel(2000, 1500)
        warm = (now() - t2) * 1000
        warmOps = d.operations - ops
        precondition(warmOps == 2 && priorOps == 15)
        d.cancel()
        _ = frame(0)
      }
      var times = [Double]()
      var i = 0
      if mode == "still" {
        surface.send(.down, Sample(surface.center, 0, 1))
        for j in 0..<180 { times.append(frame(Double(j) / 60)) }
      } else {
        while i < samples.count {
          let end = Double(times.count + 1) / 60
          while i < samples.count && samples[i].time <= end {
            surface.send(i == 0 ? .down : .move, samples[i])
            i += 1
          }
          times.append(frame(end))
        }
      }
      if depth && !brushes {
        print(
          "3A setup", setup, "cold tile", cold, "warm tile", warm, "ops", priorOps, warmOps,
          "prefix bytes", d.cacheBytes)
      }
      surface.send(.up, samples.last!)
      let lift = frame(Double(times.count + 1) / 60)
      let means = stride(from: 0, to: times.count, by: 60).map { k -> Double in
        let slice = times[k..<min(k + 60, times.count)]
        return slice.reduce(0, +) / Double(slice.count)
      }
      let passed = lift < 150 && means.allSatisfy { $0 < 1000 / 60 } && d.revision == rev + 1
      print(
        brushes ? "3B" : depth ? "3A" : "2B", mode, name, zoom == 2 ? "200%" : "Fit", "seconds",
        means, "p95",
        stats(times)["p95"]!,
        "lift", lift, "history", d.revision - rev, "pass", passed)
      precondition(d.revision == rev + 1)
      model.removeTestDocument()
      thumbnails.removeAll()
    }
    if brushes {
      for tip in ["Smudge", "Blender", "Round"] {
        for z in [1.0, 2.0] {
          for mode in ["boundary", "empty"] { autoreleasepool { trial(tip, mode, z) } }
        }
      }
      trial("Round", "radial", 1)
      return
    }
    for tip in ["Round", "Eraser", "Airbrush", "Pencil"] {
      for z in [1.0, 2.0] {
        if tip == "Pencil" { autoreleasepool { trial(tip, "upright", z) } }
        for mode in depth ? ["fast", "max"] : ["fast", "no-thumb", "import", "max"] {
          autoreleasepool { trial(tip, mode, z) }
        }
      }
    }
    trial("Airbrush", "still", 1)
    trial("Round", "taper", 1)
  }
}
