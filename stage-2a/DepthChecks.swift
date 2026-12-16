import Artwork
import Cocoa
import Core
import MacShell

extension Studio {
  func depthChecks() {
    let d = PaintDocument(128, 128)
    model.add(d)
    model.choose("Round")
    d.view = ViewMap()
    shell.refresh()
    func action(_ id: String, _ value: String? = nil) { shell.depthAction(id, value) }
    func mark(_ x: Int, _ y: Int, _ color: Pixel, _ size: Double) {
      model.color = color
      model.brush.size = size
      let p = P(Double(x), Double(y))
      surface.send(.down, Sample(p, 0, 1))
      surface.drain()
      let live = pixels(128, 128, 1)
      surface.send(.up, Sample(p, 1, 0))
      surface.drain()
      let committed = pixels(128, 128, 1)
      precondition(live == committed, "Metal mismatch on " + d.layers[d.selected].name)
    }
    let red = Pixel(255, 0, 0, 255)
    let black = Pixel(0, 0, 0, 255)
    let white = Pixel(repeating: 255)
    let original = d.layers
    action("layer.name", "Ink")
    mark(63, 16, black, 12)
    action("layer.current", "0")
    action("layer.name", "Flats")
    mark(64, 64, red, 76)
    action("layer.newGroup")
    action("layer.name", "Colors")
    shell.checkGroupDrop()
    action("layer.current", "0")
    action("layer.new")
    action("layer.name", "Shadow")
    action("layer.clip")
    mark(36, 64, Pixel(128, 128, 128, 255), 48)
    let untouched = d.pixel(36, 64)
    shell.checkPreview(.multiply, end: false)
    precondition(d.pixel(36, 64) == Pixel(128, 0, 0, 255))
    shell.checkPreview(nil, end: true)
    precondition(d.pixel(36, 64) == untouched)
    action("layer.blend", "Multiply")
    precondition(d.pixel(18, 64) == white)
    action("layer.new")
    action("layer.name", "Light")
    action("layer.clip")
    action("layer.blend", "Screen")
    mark(78, 64, Pixel(0, 128, 0, 255), 18)
    precondition(d.pixel(78, 64) == Pixel(255, 128, 0, 255))
    action("layer.current", "3")
    action("layer.opacity", "60")
    action("layer.addMask")
    mark(64, 75, black, 12)
    precondition(d.pixel(64, 75) == white)
    action("layer.target", "layer")
    action("layer.adjust", Adjustment.Kind.hsl.rawValue)
    let rev = d.revision
    shell.adjustForTest()
    precondition(d.revision == rev + 1 && d.pixel(64, 50).y == 255 && d.pixel(64, 50).x < 150)
    shell.capture(".cache/depth-workflow.png")
    let png = try! Artwork.png(d, transparent: true)
    let copy = PaintDocument(128, 128)
    try! Artwork.insert(png, into: copy, name: "Exported")
    let ink = copy.flattened(transparent: true)
    precondition(
      ink[75 * 128 + 64].w == 0 && ink[16 * 128 + 63] == black && ink[50 * 128 + 64].w == 153)
    while d.canUndo { d.undo() }
    precondition(d.layers == original)
    model.removeTestDocument()
    shell.refresh()
    print(
      "Depth passed shading, group mask, clip, live Metal, preview cancellation, adjustment drag, PNG and full undo"
    )
  }
}

extension Studio {
  func buildDepthScene(_ d: PaintDocument) {
    // Twelve painted leaves plus two folders and one adjustment. Keep the
    // benchmark target at the top of the paint stack, just below Invert.
    d.select(2)
    for _ in 0..<9 { d.addLayer() }
    for i in 0..<12 {
      d.select(i)
      d.begin(PaintBrush.roundTip(300), color: Pixel(UInt8(i * 20), 91, 115, 255), erase: false)
      d.append(Sample(P(100 + Double(i) * 27, 110), 0, 1))
      d.commit()
    }
    d.select(7)
    d.wrapGroup()
    d.addMask()
    d.onMask = false
    d.select(2)
    d.wrapGroup()
    d.toggleIsolation()
    d.select(d.layers.count - 1)
    d.addAdjustment(.invert)
    d.select(d.layers.count - 2)
    precondition(d.layers.count == 15 && d.layers[d.selected].paintable)
  }
}
