import Core
import Foundation

package enum BrushPreferences {
  static func key(_ tip: PaintBrush.Tip) -> String { "painting.brush.v1." + tip.rawValue }

  package static func save(_ brush: PaintBrush, to store: UserDefaults) {
    if let data = try? JSONEncoder().encode(brush) {
      store.set(data, forKey: key(brush.tip))
    }
  }

  package static func load(_ tip: PaintBrush.Tip, from store: UserDefaults) -> PaintBrush? {
    guard let data = store.data(forKey: key(tip)),
      let b = try? JSONDecoder().decode(PaintBrush.self, from: data),
      b.tip == tip, (1...300).contains(b.size), (0...3).contains(b.antialias),
      (0...2).contains(b.smoothing), (0...1).contains(b.pressureMode),
      (1...120).contains(b.rate), (-1...1).contains(b.bend), b.low < b.high,
      [b.opacity, b.low, b.high, b.grain, b.flow, b.hardness].allSatisfy({ (0...1).contains($0) }),
      [b.amount, b.pressureAmount].allSatisfy({ (0...100).contains($0) }),
      [b.minimum, b.taper].allSatisfy({ (0...300).contains($0) })
    else { return nil }
    return b
  }
}
