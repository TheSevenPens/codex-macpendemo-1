import Artwork
import Foundation
import Testing

@testable import Core

private let red = Pixel(255, 0, 0, 255)
private let white = Pixel(repeating: 255)
private let black = Pixel(0, 0, 0, 255)
private let green = Pixel(0, 255, 0, 255)
private func dab(_ a: Painter, _ color: Pixel, _ at: P = P(10, 10), erase: Bool = false) {
  a.color = color
  a.erasing = erase
  a.begin(Sample(at, 0, 1))
  a.current.commit()
  a.erasing = false
}
private func painter() -> Painter {
  let a = Painter()
  a.add(PaintDocument(64, 64))
  return a
}

@Test func guideModes() {
  let first = [0.3, 0.18, 0.3, 0, 0.72, 0.6, 0.857, 0.9, 0.44, 0.504, 0.36, 0.3, 0.54]
  let second = [0.8, 0.48, 0.6, 0.5, 0.92, 0.8, 1, 1, 0.84, 0.705, 0.84, 0.2, 0.44]
  for (i, m) in Blend.allCases.enumerated() {
    if i < 13 {
      #expect(abs(m.channel(0.6, 0.3) - first[i]) < 0.001)
      #expect(abs(m.channel(0.6, 0.8) - second[i]) < 0.001)
    }
    let src = Pixel(91, 51, 0, 124)
    #expect(m.over(.zero, src, 1) == src)
    #expect(m.over(green, src, 0) == green)
  }
  let b = RGB(0.2, 0.4, 0.6)
  let s = RGB(0.9, 0.1, 0.1)
  for (mode, expected) in [
    (Blend.color, RGB(0.922, 0.122, 0.122)), (.luminosity, RGB(0.178, 0.378, 0.578)),
    (.hue, RGB(0.642, 0.242, 0.242)), (.saturation, RGB(0.038, 0.438, 0.838)),
  ] {
    let diff = mode.mix(b, s) - expected
    #expect(max(abs(diff.min()), abs(diff.max())) < 1e-8)
  }
  #expect(Blend.normal.over(green, red, 0.5) == Pixel(128, 128, 0, 255))
  #expect(Blend.multiply.over(Pixel(0, 0, 0, 128), red, 1) == Pixel(127, 0, 0, 255))
  var bad = 0
  for x in 0...255 {
    for y in 0...255 {
      if Int(CoverageMask.multiply(UInt8(x), UInt8(y))) != Int((Double(x * y) / 255).rounded()) {
        bad += 1
      }
    }
  }
  #expect(bad == 0)
}
@Test func adjustmentMath() {
  let c = RGB(0.2, 0.4, 0.6)
  #expect(Adjustment(.invert).transform(c) == RGB(0.8, 0.6, 0.4))
  var a = Adjustment(.hsl)
  a.values = [120, 0, 0]
  #expect(a.transform(RGB(1, 0, 0)) == RGB(0, 1, 0))
  a.values = [0, -1, 0]
  #expect(a.transform(RGB(1, 0, 0)) == RGB(repeating: 0.5))
  a.values = [0, 0, 0.5]
  #expect(a.transform(RGB(0.5, 0, 0)) == RGB(1, 0.25, 0.25))
  a = Adjustment(.levels)
  a.values = [0.2, 0.8, 2, 0, 1]
  let v = a.transform(RGB(0.2, 0.5, 0.8))
  #expect(v.x == 0 && abs(v.y - sqrt(0.5)) < 1e-8 && v.z == 1)
}
@Test func groupedOpacityAndAdjustment() {
  let a = painter()
  let d = a.current
  dab(a, black)
  d.wrapGroup()
  d.select(1)
  d.addLayer()
  dab(a, black)
  d.select(3)
  d.setOpacity(0.5)
  #expect(d.pixel(10, 10).x == 128)
  d.toggleIsolation()
  #expect(d.pixel(10, 10).x == 64)
  d.toggleIsolation()
  d.setOpacity(1)
  d.select(2)
  d.addAdjustment(.invert)
  #expect(d.pixel(10, 10) == white && d.pixel(50, 50) == white)
  d.addMask()
  dab(a, Pixel(128, 128, 128, 255))
  #expect(d.pixel(10, 10).x == 128)
  d.toggleVisibility()
  #expect(d.pixel(10, 10) == black)
  d.undo()
  d.select(4)
  d.toggleIsolation()
  #expect(d.pixel(50, 50) == black)
}
@Test func masksAreReversible() {
  let a = painter()
  let d = a.current
  dab(a, red)
  let initial = d.layers
  d.addMask()
  dab(a, green, erase: true)
  #expect(d.pixel(10, 10) == white)
  d.toggleMask()
  #expect(d.pixel(10, 10) == red)
  d.toggleMask()
  d.clear()
  #expect(d.pixel(10, 10) == red)
  d.undo()
  d.removeMask()
  #expect(d.layers == initial)
  d.undo()
  d.applyMask()
  #expect(d.pixel(10, 10) == white && d.layers[1].mask == nil)
  d.undo()
  d.removeMask()
  #expect(d.layers == initial)
}
@Test func clippingAndMerge() {
  for mode in Blend.allCases {
    let a = painter()
    let d = a.current
    d.loadPixels(Array(repeating: Pixel(45, 130, 204, 255), count: 4096), width: 64, height: 64)
    d.addLayer()
    dab(a, Pixel(232, 26, 26, 255))
    d.setBlend(mode)
    d.toggleClip()
    d.setOpacity(0.6)
    d.addMask()
    dab(a, Pixel(128, 128, 128, 255))
    let before = d.layers
    let image = d.flattened(transparent: false)
    let notice = d.mergeDown()
    #expect(notice == nil && d.selected == 1 && d.layers.count == 3)
    let merged = d.flattened(transparent: false)
    #expect(image == merged)
    d.undo()
    #expect(d.layers == before && d.selected == 2)
  }
}
@Test func paintPreviewAndCache() {
  for scale in [1.0, 1.25, 1.5, 2, 2.25, 3] {
    let a = painter()
    let d = a.current
    dab(a, red)
    d.wrapGroup()
    d.addLayer()
    d.toggleClip()
    d.setBlend(.multiply)
    d.view = ViewMap(1 / scale)
    a.color = green
    let hit = d.view.screen(P(10, 10))
    a.begin(Sample(hit, 1, 1))
    let first = d.pixel(10, 10)
    #expect(first == black && d.pixel(40, 40) == white)
    let count = d.operations
    #expect(d.pixel(10, 10) == first && d.operations - count < 4)
    d.cancel()
    #expect(d.pixel(10, 10) == red)
    a.begin(Sample(hit, 2, 1))
    d.commit()
    #expect(d.pixel(10, 10) == first)
    d.select(2)
    d.toggleVisibility()
    #expect(d.pixel(10, 10) == white)
    d.toggleVisibility()
    d.addMask()
    a.color = black
    a.begin(Sample(hit, 3, 1))
    let masked = d.pixel(10, 10)
    d.commit()
    #expect(masked == white && d.pixel(10, 10) == masked)
    d.undo()
    #expect(d.pixel(10, 10) == black)
    d.select(3)
    d.previewBlend = .screen
    #expect(d.pixel(10, 10) == Pixel(255, 255, 0, 255))
    d.previewBlend = nil
    #expect(d.pixel(10, 10) == black)
  }
}

@Test func mergeRefusalAndGroupHistory() {
  let a = painter()
  let d = a.current
  func refuse() {
    let prior = d.revision
    let reason = d.mergeDown()
    #expect(reason != nil && d.revision == prior)
  }
  d.select(0)
  refuse()
  d.wrapGroup()
  refuse()
  d.select(2)
  refuse()
  d.select(0)
  d.addLayer()
  d.lock(alpha: false)
  refuse()
  d.undo()
  d.toggleVisibility()
  refuse()
  d.undo()
  d.select(2)
  d.lock(alpha: false)
  d.select(1)
  refuse()
  d.undo()
  d.select(2)
  d.addMask()
  dab(a, black)
  let original = d.layers
  d.duplicate()
  #expect(d.layers.count == 8 && d.layers[5].mask == d.layers[2].mask)
  #expect(d.layers[3].parent == d.layers[5].id && d.layers[4].parent == d.layers[5].id)
  d.select(3)
  d.moveOut()
  #expect(d.layers[d.selected].parent == nil)
  d.move(to: 2)
  #expect(d.layers[d.selected].parent != nil)
  d.undo()
  d.undo()
  d.undo()
  #expect(d.layers == original)
}

@Test func mergeOverTransparentBaseAndAdjustment() {
  let a = painter()
  let d = a.current
  d.loadPixels([Pixel](repeating: Pixel(128, 0, 0, 128), count: 4096), width: 64, height: 64)
  d.setPaper(green, visible: true)
  d.addLayer()
  dab(a, white)
  d.setBlend(.multiply)
  let expected = Blend.multiply.over(Pixel(128, 0, 0, 128), white, 1)
  let warning = d.mergeDown()
  #expect(warning != nil && d.pixel(10, 10) == expected)
  d.addAdjustment(.invert)
  let before = d.flattened(transparent: true)
  _ = d.mergeDown()
  let after = d.flattened(transparent: true)
  #expect(before == after)
}

@Test func clipRunAndMaskUndo() {
  let a = painter()
  let d = a.current
  dab(a, red)
  d.addMask()
  dab(a, Pixel(128, 128, 128, 255))
  d.setOpacity(0)
  d.addLayer()
  d.toggleClip()
  dab(a, black)
  #expect(d.pixel(10, 10).x == 127)
  d.addLayer()
  d.toggleClip()
  dab(a, red)
  #expect(d.pixel(10, 10).x == 191)
  d.select(1)
  d.toggleVisibility()
  #expect(d.pixel(10, 10) == white)
  d.undo()
  d.onMask = true
  dab(a, black)
  d.undo()
  dab(a, black, P(42, 42))
  #expect(d.pixel(10, 10).x == 191)
  d.addAdjustment(.invert)
  d.addLayer()
  #expect(!d.canClip)
}
