import Cocoa
import Core
import MacShell

extension Studio {
  func qualify() {
    let original = model.front
    let patch = PaintDocument(64, 64)
    let colors = (0..<4096).map { i in
      Pixel(
        UInt8(truncatingIfNeeded: i * 53), UInt8(truncatingIfNeeded: i * 137 + i / 64),
        UInt8(truncatingIfNeeded: i * 231), 255)
    }
    patch.loadPixels(colors, width: 64, height: 64)
    model.add(patch)
    let expected = colors.map { Pixel($0.z, $0.y, $0.x, 255) }
    let board = PaintDocument(64, 64)
    board.loadPixels(
      (0..<4096).map { i in
        (i + i / 64) % 2 == 0 ? Pixel(0, 0, 0, 255) : Pixel(repeating: 255)
      }, width: 64, height: 64)
    for scale in [1.0, 1.25, 1.5, 2, 2.25, 3] {
      for v in [ViewMap(0.4, 1, true), ViewMap(1.2, -2), ViewMap(5, 0, true), ViewMap(1, 3)] {
        let p = P(10.2, 105.3)
        let delta = v.doc(v.screen(p)) - p
        precondition(hypot(delta.x, delta.y) < 1e-8)
      }
      patch.view = ViewMap(1 / scale)
      precondition(pixels(64, 64, scale) == expected)
      patch.view = ViewMap(1 / scale, .pi / 2, false, P(64 / scale, 0))
      let rotated = pixels(64, 64, scale)
      for i in expected.indices {
        precondition(rotated[i] == expected[(63 - i % 64) * 64 + i / 64])
      }
      patch.view = ViewMap(4 / scale)
      let big = pixels(256, 256, scale)
      for i in big.indices { precondition(big[i] == expected[(i / 1024) * 64 + i % 256 / 4]) }
      if model.documents.last !== board {
        model.add(board)
      } else {
        model.focus(model.documents.count - 1)
      }
      board.view = ViewMap(0.25 / scale)
      precondition(pixels(16, 16, scale).allSatisfy { abs(Int($0.x) - 128) <= 1 })
      model.focus(model.documents.count - 2)
    }
    print("V4/V5 passed random patch, 90 degrees, 4x blocks and checkerboard at six scales")
    print("Screen capture permission:", CGPreflightScreenCaptureAccess())
    let full = PaintDocument()
    full.loadPixels(
      Array(repeating: Pixel(repeating: 255), count: 12_000_000), width: 4000, height: 3000)
    full.deleteLayer()
    precondition(full.historyBytes >= 48_000_000)
    print("Deleted full layer history bytes", full.historyBytes)
    let a = Painter()
    let d = a.current
    for i in 0..<3 {
      d.select(i)
      d.loadPixels(Array(repeating: Pixel(120, 60, 0, 128), count: 65536), width: 256, height: 256)
    }
    var times = [Double]()
    for _ in 0..<12 {
      d.invalidateAll()
      var tiles = 0
      let start = now()
      d.flush { _, _, _, _, _ in tiles += 1 }
      times.append((now() - start) * 1000)
      precondition(tiles == 16)
    }
    a.begin(Sample(P(4, 4), 0, 1))
    d.append(Sample(P(3995, 2995), 1, 1))
    let start = now()
    d.commit()
    print(
      "PF6 three layers 256-square ms", stats(Array(times.dropFirst())), "diagonal commit ms",
      (now() - start) * 1000, "tiles", d.strokeTiles)
    model.add(d)
    let scale = 2.25
    let desc = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .bgra8Unorm, width: 1706, height: 1670, mipmapped: false)
    desc.usage = [.renderTarget, .shaderRead]
    let target = surface.display.gpu.makeTexture(descriptor: desc)!
    func frame() -> Double {
      let start = now()
      surface.drain()
      surface.display.render(doc, scale, into: target)
      return (now() - start) * 1000
    }
    surface.fit()
    _ = frame()
    var whole = [Double]()
    var small = [Double]()
    for i in 0..<12 {
      d.view.pan.x += 1
      whole.append(frame())
      d.begin(a.round, color: a.color, erase: false)
      d.append(Sample(d.view.screen(P(300 + Double(i), 360)), 0, 1))
      small.append(frame())
      d.cancel()
    }
    print("PF7 full view ms", stats(whole), "small updates ms", stats(small))
    for z in [0, 2] {
      for kind in ["fast", "figureEight", "taper"] {
        if z == 2 && kind == "taper" { continue }
        let fresh = PaintDocument()
        model.add(fresh)
        surface.fit()
        if z == 2 { doc.view.adjust(about: surface.center, scale: scale, zoom: 2) }
        let path = recording(kind == "fast" ? "fast" : "figureEight", [0], surface.center * 2)[0]
        for erase in [false, true] {
          model.erasing = erase
          model.brush.smoothing = 1
          model.brush.pressureMode = 1
          model.brush.size = kind == "fast" ? 16 : 300
          model.brush.taper = kind == "taper" ? 1000 : 0
          model.brush.endTaper = kind == "taper"
          model.brush.amount = kind == "taper" ? 80 : (erase ? 10 : 50)
          shell.refresh()
          _ = frame()
          var work = [Double]()
          var idx = 0
          let rev = doc.revision
          while idx < path.count {
            let end = Double(work.count + 1) / 60
            while idx < path.count && path[idx].time <= end {
              surface.send(idx == 0 ? .down : .move, path[idx])
              idx += 1
            }
            work.append(frame())
          }
          surface.send(.up, path.last!)
          let lift = frame()
          let means = stride(from: 0, to: work.count, by: 60).map { i in
            let slice = work[i..<min(i + 60, work.count)]
            return slice.reduce(0, +) / Double(slice.count)
          }
          print(
            "PF8", z == 0 ? "Fit" : "200%", kind, erase ? "eraser" : "round", "means", means,
            "stats", stats(work), "lift", lift, "steps", doc.revision - rev, "redraw",
            doc.redrawnTiles, "of", doc.strokeTiles)
          precondition(doc.revision - rev == 1)
        }
      }
    }
    model.focus(original)
    surface.fit()
    shell.refresh()
  }
}
