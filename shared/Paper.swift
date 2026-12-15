import Foundation

public final class Paper {
  public var tiles = Array(repeating: Array(repeating: UInt32.max, count: 4096), count: 63 * 47)
  public var dirty = Set(0..<63 * 47), diameter = 32, ink: UInt32 = 0xff21_5992
  var saved = [Int: [UInt32]]()
  var last: P?
  public init() {}
  public func finish(_ commit: Bool) {
    if !commit {
      for (id, row) in saved {
        tiles[id] = row
        dirty.insert(id)
      }
    }
    saved.removeAll(keepingCapacity: true)
    last = nil
  }
  public func draw(_ sample: Sample) {
    let p = sample.p
    let q = last ?? p
    let v = p - q
    let steps = max(1, Int(ceil(hypot(v.x, v.y) / Double(diameter) * 4)))
    for i in 1...steps { stamp(q + v * (Double(i) / Double(steps))) }
    last = p
  }
  func stamp(_ p: P) {
    let x = Int(p.x.rounded())
    let y = Int(p.y.rounded())
    let r = diameter / 2
    guard x + r >= 0, y + r >= 0, x - r < 4000, y - r < 3000 else { return }
    for b in max(0, y - r)...min(2999, y + r) {
      let h = Int(sqrt(Double(r * r - (b - y) * (b - y))))
      var a = max(0, x - h)
      while a <= min(3999, x + h) {
        let id = b / 64 * 63 + a / 64
        let n = min(64 - a % 64, min(4000, x + h + 1) - a)
        if saved[id] == nil { saved[id] = tiles[id] }
        dirty.insert(id)
        tiles[id].withUnsafeMutableBufferPointer { ptr in
          (ptr.baseAddress! + (b % 64) * 64 + a % 64).update(repeating: ink, count: n)
        }
        a += n
      }
    }
  }
}
