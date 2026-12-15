import Core
import Foundation
import Testing

private func sample(
  _ x: Double, _ force: Double = 0, _ bits: Int = 0, _ kind: String = "pen", _ id: Int = 1
) -> Sample {
  Sample(P(x, 10.25), 0, kind == "mouse" ? nil : force, nil, nil, bits, kind, id)
}
@Test func contactAndCapture() {
  let t = Tester()
  var dabs = [Stamp]()
  t.emit = { if case .dab(let d) = $0 { dabs.append(d) } }
  t.receive(sample(0, 0, 0, "mouse", -1), at: 0)
  #expect(t.owner == nil)
  t.receive(sample(1, 1, 1, "touch", 4), at: 0)
  #expect(dabs.isEmpty && t.received == 1 && t.status(0) == "Touch ignored")
  t.receive(sample(2, 0, 2, "mouse", -1), at: 0)
  t.receive(sample(3, 0, 2), at: 0)
  #expect(dabs.isEmpty)
  t.receive(sample(4, 0.4, 2), at: 0)
  #expect(t.owner == 1)
  let count = t.received
  for i in 1...51 {
    t.receive(sample(200, 1, 1, "pen", 3), at: 0)
    t.receive(sample(200, 1, 1, "touch", 4), at: 0)
    t.receive(sample(Double(4 + i), 0.4, i % 2 == 0 ? 3 : 1), at: 0)
  }
  #expect(t.received == count + 51 && t.revision == 0)
  t.receive(sample(100, 0, 2), at: 0)
  #expect(t.owner == nil && t.revision == 1 && dabs.last!.p.x <= 55)
  t.receive(sample(4, 0.4, 2), at: 0)
  t.receive(sample(5, 0, 2), at: 0)
  #expect(t.revision == 2)
  t.receive(sample(6, 0.2, 32, "eraser"), at: 0)
  #expect(t.last!.isEraser && t.owner == 1)
  t.cancel()
  #expect(t.revision == 2 && !t.preview && t.owner == nil)
}
@Test func clearThroughLift() {
  let t = Tester()
  var n = 0
  t.emit = { if case .dab = $0 { n += 1 } }
  t.receive(sample(1, 1), at: 0)
  #expect(n == 1)
  t.clear()
  t.clear()
  t.receive(sample(100, 1), at: 0)
  t.receive(sample(100), at: 0)
  #expect(n == 1 && t.revision == 0)
  t.receive(sample(20, 0.1), at: 0)
  t.receive(sample(200), at: 0)
  #expect(n == 2 && t.revision == 1)
}
@Test func readings() {
  let t = Tester()
  #expect(t.status(0) == "No input yet")
  for i in 0..<250 {
    let s = sample(Double(i) + 0.25, Double(i) / 250)
    t.receive(s, at: Double(i) / 250)
    #expect(t.last!.p == s.p)
  }
  #expect(t.rate(0.999) == 250 && t.rate(1) == 249)
  #expect(t.pressures.count == 240 && t.pressures.first! == 0.04)
  let graph = t.pressures
  #expect(t.status(2) == "No new samples" && t.pressures == graph)
  t.leave()
  #expect(!t.preview)
}
@Test func geometry() {
  let p = Sample(.zero, 1, 0.2, P(0, -45), 30)
  #expect(abs(p.orientation!.x - 270) < 1e-6 && abs(p.orientation!.y - 45) < 1e-6)
  #expect(abs(Stamp(p, .rotation).angle - Double.pi / 6) < 1e-6)
  #expect(abs(Stamp(p, .direction).angle - 1.5 * Double.pi) < 1e-6)
  var flat = p
  flat.tilt = P(70, 0)
  #expect(Stamp(flat, .amount).radii.x > Stamp(p, .amount).radii.x)
  #expect(Stamp(flat, .rotation).angle == Stamp(p, .rotation).angle)
  #expect(Stamp(p, .opacity).alpha == 0.2)
  #expect(Stamp(sample(1, 0.9), .width).radii.x > Stamp(p, .width).radii.x)
  #expect(Stamp(sample(1), .width).radii.x > 0)
  for brush in Brush.allCases { #expect(Stamp(sample(0, 0, 1, "mouse"), brush).radii == P(5, 5)) }
}
@Test func spacing() {
  func stroke(_ step: Int) -> [Double] {
    let t = Tester()
    var a = [Double]()
    t.emit = { if case .dab(let d) = $0 { a.append(d.p.x) } }
    for i in stride(from: 0, through: 100, by: step) {
      for _ in 0..<3 { t.receive(sample(Double(i), 0.3), at: Double(i) * 0.03) }
    }
    return a
  }
  let a = stroke(1)
  let b = stroke(100)
  #expect(a.count == b.count && a.count > 50)
  for (x, y) in zip(a, b) { #expect(abs(x - y) < 1e-6) }
}
