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

@Test func smoothSimplification() throws {
  let points = (0...180).map { i in P(Double(i) * 2, 65 + 30 * sin(Double(i) / 12)) }
  var wave = try #require(InkPath.shape(1, points, PaintBrush(size: 9), black))
  let original = wave
  wave.simplify(10)
  #expect(wave.nodes.count < original.nodes.count && wave.nodes.count > 2)
  #expect(wave.nodes.first?.p == points.first && wave.nodes.last?.p == points.last)
  for n in wave.nodes.dropFirst().dropLast() {
    let a = n.p - (try #require(n.incoming))
    let b = (try #require(n.outgoing)) - n.p
    #expect(!n.corner && dot2(a, b) > 0 && abs(cross2(a, b)) < 1e-8)
  }
  let maxError = original.nodes.map { length(wave.at($0.t).p - $0.p) }.max()!
  #expect(maxError <= 10)
  var corner = try #require(
    InkPath.shape(1, [P(0, 0), P(25, 0), P(50, 0), P(50, 25), P(50, 50)], PaintBrush(), black))
  corner.simplify(10)
  #expect(corner.nodes.count == 3 && corner.nodes[1].corner && corner.nodes[1].p == P(50, 0))
  var rect = shape(2, P(20, 20), P(80, 80))
  let before = rect
  rect.simplify(30)
  #expect(rect == before)
}

@Test func simplifyCapturedStroke() throws {
  let d = PaintDocument(450, 170)
  d.addVector()
  d.begin(PaintBrush(size: 14), color: black, erase: false)
  for i in 0...400 {
    let x = Double(i)
    d.append(Sample(P(x + 20, 80 + 39 * sin(x / 27)), x / 240, 0.55 + 0.25 * sin(x / 40)))
  }
  d.commit()
  let original = try #require(d.visibleInk?.first)
  var line = original
  line.simplify(10)
  #expect(line.nodes.count < original.nodes.count)
  let smooth = line.nodes.dropFirst().dropLast().allSatisfy {
    !$0.corner && $0.incoming != nil && $0.outgoing != nil
  }
  #expect(smooth)
  let match = (0...800).allSatisfy { i in
    let t = original.end * Double(i) / 800
    let a = original.at(t)
    let b = line.at(t)
    return length(a.p - b.p) <= 10 && abs(a.pressure - b.pressure) <= 0.051
  }
  #expect(match)
  d.replaceInk([line])
  let (copy, _) = try ORAReader.read(ORAWriter().encode(d))
  #expect(copy.layers == d.layers)
  d.undo()
  #expect(d.visibleInk == [original])
}

@Test func stretchedBezier() throws {
  var line = shape(0, P(30, 200), P(38, 200))
  let start = line.marks.count
  line.edit(1, 0, P(570, 200))
  #expect(line.marks.count > 50 * start)
  line.edit(0, 0, P(35, 5), 1)
  line.edit(1, 0, P(565, 5), -1)
  let bent = line.marks.count
  let gaps = zip(line.marks, line.marks.dropFirst()).map { length($1.p - $0.p) }
  #expect(gaps.max()! < 0.38)
  let d = PaintDocument(600, 230)
  d.addVector()
  d.replaceInk([line])
  let plane = d.planeAt(d.selected)
  let covered = (0...2000).allSatisfy { i in
    let p = line.at(line.end * Double(i) / 2000).p
    return plane[Int(p.y) * 600 + Int(p.x)].w == 255
  }
  #expect(covered)
  let (copy, _) = try ORAReader.read(ORAWriter().encode(d))
  #expect(copy.layers == d.layers)
  line.edit(0, 0, P(35, 198), 1)
  line.edit(1, 0, P(565, 198), -1)
  #expect(line.marks.count < bent)
}

@Test func retainedDabs() {
  var line = InkPath.shape(
    1, [P(0, 0), P(20, 0), P(40, 20), P(60, 20), P(80, 0)], PaintBrush(size: 9), black)!
  let before = line
  line.edit(2, 0, P(40, 140))
  let left = before.nodes[1].t
  let right = before.nodes[3].t
  let untouched =
    line.marks.filter { $0.t < left || $0.t >= right }
    == before.marks.filter { $0.t < left || $0.t >= right }
  #expect(untouched)
  let edited = line.marks
  line.insert(10)
  #expect(line.marks == edited)
}

@Test func inkDensityAndSpacing() {
  var b = PaintBrush(size: 100)
  b.motion = Motion()
  #expect(b.dabInterval(100) < 5)
  #expect(b.dabInterval(10) < 1)
  b.motion!.spacing = 0.7
  #expect(b.dabInterval(100) == 70)
  var pattern = InkPath.shape(0, [P(30, 50), P(100, 50)], b, black)!
  pattern.edit(1, 0, P(380, 50))
  #expect(pattern.marks.count == 5)
  b.motion!.spacing = 0.15
  b.motion!.scatter = 15
  #expect(b.dabInterval(100) == 15)
  b.motion!.scatter = 0
  b.tip = .airbrush
  #expect(b.dabInterval(100) == 15)
}

@Test func solidRoundCoverage() {
  for aa in 0...3 {
    let d = PaintDocument(300, 180)
    let line = shape(0, P(13.25, 77.125), P(287.75, 104.2))
    var big = line
    big.restyle(.round, 82, 0.76, black)
    big.brush.antialias = aa
    let fast = d.repaint([big])
    big.startClip = P(0, 0)
    let normal = d.repaint([big])
    let same = fast == normal
    #expect(same)
  }
}
@Test func shrinkAndTransform() throws {
  var line = shape(0, P(100, 90), P(130, 90))
  line.edit(1, 0, P(100, 90))
  #expect(line.marks.count == 1)
  line.edit(1, 0, P(130, 90))
  let d = PaintDocument(600, 220)
  d.addVector()
  d.replaceInk([line])
  let count = line.marks.count
  #expect(d.startInkTransform([0]))
  let floating = try #require(d.floating)
  floating.scale = P(8, 1)
  floating.scaleWidths = false
  d.renderTransform(apply: true)
  var longer = try #require(d.visibleInk?.first)
  #expect(longer.marks.count > count * 7)
  longer.restyle(.round, 100, 0.5, black)
  let thickCount = longer.marks.count
  longer.restyle(.round, 5, 0.5, black)
  #expect(longer.marks.count > thickCount * 8)
  d.undo()
  #expect(d.visibleInk == [line])
}

@Test func twistDrivenSizeOnRoundBrush() {
  for vector in [false, true] {
    for (driver, angle, invisible) in [
      (4, Double?.none, true), (4, 0, true), (4, 120, false), (1, nil, false),
    ] {
      let d = PaintDocument(120, 120)
      if vector { d.addVector() }
      let original = d.layers
      var brush = PaintBrush(size: 95)
      brush.motion = Motion()
      brush.motion!.drivers[0] = Driver(driver)
      d.begin(brush, color: Pixel(255, 0, 0, 255), erase: false)
      for i in 0...20 {
        d.append(Sample(P(40 + Double(i) * 2, 60), Double(i) / 120, 0.9, P(5, 20), angle))
      }
      d.commit()
      #expect(d.zeroTwistSize == invisible)
      if invisible {
        #expect(d.layers == original)
      } else {
        #expect(d.planeAt(d.selected)[60 * 120 + 60].x > 0)
      }
    }
  }
}
