import Core
import Foundation

func historyChecks() {
  let strokes =
    recording("slowLight", Array(0..<12), P(580, 460))
    + recording("long", Array(0..<5), P(1200, 860))
  for mb in [512, 20] {
    let d = PaintDocument(budget: mb * 1024 * 1024)
    let a = Painter()
    a.add(d)
    a.round.opacity = 0.6
    var checkpoint = [PaintDocument.Layer]()
    var peak = 0
    var count = 0
    for round in 0..<4 {
      for n in 0..<50 {
        let src = strokes[n % strokes.count]
        let offset = P(Double((n * 863) % 2700), Double((n * 523) % 2100))
        for (j, s) in src.enumerated() {
          var sample = s
          sample.p += offset
          if j == 0 { a.begin(sample) } else { d.append(sample) }
        }
        d.commit()
        peak = max(peak, d.historyBytes)
        count += 1
      }
      if round < 3 {
        d.setOpacity(0.9 - Double(round) / 10)
        count += 1
      }
      if count == 153 { checkpoint = d.layers }
    }
    let end = d.layers
    let depth = d.historyCount
    NSLog("History \(mb) MiB peak \(peak) retained \(depth) dropped \(203-depth)")
    guard depth >= 50 && peak <= d.budget && (mb == 512 ? depth == 203 : depth < 203) else {
      NSLog("FAILED depth")
      exit(1)
    }
    for _ in 0..<50 { d.undo() }
    if d.layers != checkpoint {
      NSLog("FAILED undo")
      exit(1)
    }
    for _ in 0..<50 { d.redo() }
    if d.layers != end {
      NSLog("FAILED redo")
      exit(1)
    }
  }
}
