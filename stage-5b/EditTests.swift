import Foundation
import Testing

@testable import Core
@testable import Documents

private let black = Pixel(0, 0, 0, 255)
private func shape(_ kind: Int, _ a: P, _ b: P) -> InkPath {
  InkPath.shape(kind, [a, b], PaintBrush(size: 6), black)!
}
@Test func shapeAndSplit() throws {
  let d = PaintDocument(120, 120)
  d.addVector()
  var oval = shape(3, P(10, 10), P(110, 110))
  #expect(oval.closed && oval.nodes.count == 5)
  let original = oval
  let fit = (0...100).allSatisfy {
    abs(length(oval.at(oval.end * Double($0) / 100).p - P(60, 60)) - 50) < 0.015
  }
  #expect(fit)
  let index = oval.insert(oval.end / 8)
  #expect(oval.nodes.count == 6)
  let same = d.repaint([original]) == d.repaint([oval])
  #expect(same)
  let sample = oval.at(oval.end * 0.7)
  oval.edit(index, 0, P(88, 88))
  #expect(oval.at(oval.end * 0.7) == sample)
  oval.edit(index, 3, P(0, 0.2))
  #expect(oval.nodes[index].pressure == 0.2)
  d.replaceInk([oval])
  let (copy, _) = try ORAReader.read(ORAWriter().encode(d))
  #expect(copy.layers == d.layers)
}
@Test func eightConnections() {
  for i in 0...1 {
    for j in 0...1 {
      for swap in [false, true] {
        var a = shape(0, P(10, 20), P(30, 20))
        var b = shape(0, P(70, 30), P(90, 30))
        a.nodes[1].pressure = 0.2
        b.nodes[0].pressure = 0.8
        if i == 0 { a.reverse() }
        if j == 1 { b.reverse() }
        let one = SIMD2(0, i)
        let two = SIMD2(1, j)
        let joined = InkPath.connect([a, b], swap ? two : one, swap ? one : two)![0]
        let expected = [P(10, 20), P(30, 20), P(70, 30), P(90, 30)]
        #expect(joined.nodes.map { $0.p } == (swap ? Array(expected.reversed()) : expected))
        #expect(abs(joined.at(joined.end / 2).pressure - 0.5) < 0.000001)
      }
    }
  }
}
@Test func shapeEraseReconnect() {
  let d = PaintDocument(120, 100)
  d.addVector()
  d.replaceInk([shape(2, P(10, 10), P(110, 90)), shape(0, P(50, 0), P(50, 99))])
  d.begin(PaintBrush(tip: .eraser, size: 10), color: black, erase: true)
  d.append(Sample(P(15, 10), 0, 1))
  d.commit()
  let lines = d.visibleInk!
  #expect(lines.count == 2 && !lines[0].closed)
  let connected = InkPath.connect(lines, SIMD2(0, 0), SIMD2(0, 1))!
  #expect(connected[0].closed)
}
@Test func pathFill() {
  let d = PaintDocument(120, 100)
  d.addVector()
  d.markReference()
  var brush = PaintBrush(size: 20)
  brush.motion = Motion()
  brush.motion!.scatter = 22
  d.shape(2, [P(20, 20), P(100, 80)], brush, black)
  d.select(1)
  for include in [true, false] {
    let region = d.pathRegion(
      P(50, 50), reference: 2, paths: true, include: include, tolerance: 0, gap: 0, expand: 0,
      aa: false)!
    #expect(region[50 * 120 + 50] == 255 && region[50 * 120 + 10] == 0)
    #expect(region[50 * 120 + 20] == (include ? 255 : 0))
  }
}
@Test func simplifyAnchorCount() {
  let points = (0...100).map { P(Double($0), 10 + 0.2 * sin(Double($0))) }
  var line = InkPath.shape(1, points, PaintBrush(), black)!
  line.simplify(1)
  #expect(line.nodes.count == 2)
}
@Test func editedFallback() throws {
  let d = PaintDocument(100, 100)
  d.addVector()
  d.shape(0, [P(10, 10), P(80, 80)], PaintBrush(), black)
  var files = try Archive.unpack(ORAWriter().encode(d))
  files["data/layer-\(d.selected).png"] = files["mergedimage.png"]
  let (copy, notes) = try ORAReader.read(Archive.pack(files))
  #expect(copy.layers.contains { $0.ink == d.visibleInk })
  #expect(copy.layers.contains { !$0.visible && $0.name.contains("external edit") })
  #expect(notes.contains { $0.contains("vector fallback") })
  files["data/vector-\(d.selected).json"] = Data("invalid".utf8)
  #expect(throws: (any Error).self) { try ORAReader.read(Archive.pack(files)) }
}
@Test func crowdedEnds() throws {
  let fan = (0..<20).map { i in shape(0, P(10, Double(i) * 5), P(60, 50 + Double(i) * 0.4)) }
  for i in fan.indices {
    let j = (i + 7) % 20
    let result = try #require(InkPath.connect(fan, SIMD2(i, 1), SIMD2(j, 1)))
    let joined = try #require(result.first { $0.nodes.count == 4 })
    #expect(
      joined.nodes.map { $0.p } == [
        fan[i].nodes[0].p, fan[i].nodes[1].p, fan[j].nodes[1].p, fan[j].nodes[0].p,
      ])
    #expect(result.count == 19)
  }
}
@Test func localAnchorEdit() throws {
  let d = PaintDocument(300, 120)
  d.addVector()
  let points = (0..<7).map { P(20 + Double($0) * 40, 60) }
  var l = try #require(InkPath.shape(1, points, PaintBrush(size: 8), black))
  d.replaceInk([l])
  let pixels = d.planeAt(d.selected)
  let before = l
  l.edit(3, 0, P(140, 90))
  for i in l.nodes.indices where i != 3 { #expect(l.nodes[i] == before.nodes[i]) }
  d.replaceInk([l])
  let after = d.planeAt(d.selected)
  let unchanged = pixels.indices.allSatisfy { i in
    (94...186).contains(i % 300) || pixels[i] == after[i]
  }
  #expect(unchanged && pixels != after)
  let exact = d.layers[d.selected].tiles == d.repaint([l])
  #expect(exact)
  d.undo()
  #expect(d.visibleInk == [before])
}
