import Core
import Testing

@Test func cancelPixels() {
  let d = Paper()
  let input = Input()
  let before = d.tiles
  d.dirty.removeAll()
  input.onPoint = d.draw
  input.finish = d.finish
  let samples = recording("fast", [0], P(4000, 3000))[0]
  for (i, s) in samples.prefix(45).enumerated() { input.receive(i == 0 ? .down : .move, s) }
  #expect(d.tiles != before)
  #expect(d.dirty.count < 300)
  input.receive(.cancel, samples[44])
  #expect(d.tiles == before)
  #expect(input.revision == 0)
}
