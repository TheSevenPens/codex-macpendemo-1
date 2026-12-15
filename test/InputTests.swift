import Testing

@testable import Core

struct InputTests {
  @Test func testFast() {
    let samples = recording("fast", [0], P(800, 600))[0]
    let map = ViewMap(0.25, .pi / 2, true, P(1000, 1100))
    #expect(samples.count == 90)
    let raw = (read("strokes/fast-stroke.json")["strokes"] as! [JSON])[0]["readings"] as! [[Double]]
    #expect(abs(map.doc(P(900, 450)).x - 2600) < 1e-6)
    #expect(abs(map.doc(P(900, 450)).y - 400) < 1e-6)
    for v in [ViewMap(), map] {
      let input = Input()
      input.view = v
      for (i, s) in samples.enumerated() {
        var e = s
        e.p = v.screen(s.p)
        input.receive(i == 0 ? .down : .move, e)
      }
      #expect(input.stroke.count == 90)
      for (i, s) in input.stroke.enumerated() {
        #expect(abs(s.p.x - samples[i].p.x) + abs(s.p.y - samples[i].p.y) < 1e-6)
        #expect(abs(s.pressure! - raw[i][3]) < 0.0001)
        #expect(s.time == raw[i][0] / 1e6)
      }
      input.receive(.cancel, samples[0])
      #expect(input.revision == 0)
      input.receive(.down, Sample(.zero, 0, 0.2))
      #expect(input.stroke.first!.twist == nil)
    }
  }
}
