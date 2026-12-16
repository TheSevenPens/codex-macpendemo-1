import Foundation

// A missing tile has the mask's default coverage, white for a new layer mask.
package struct CoverageMask: Equatable {
  var tiles = [Int: [UInt8]]()
  package var enabled = true
  package static func multiply(_ v: UInt8, _ coverage: UInt8) -> UInt8 {
    UInt8((Int(v) * Int(coverage) + 127) / 255)
  }
  func painting(_ id: Int, _ coverage: [UInt8], _ opacity: Double, _ gray: Double) -> [UInt8] {
    var tile = tiles[id] ?? Array(repeating: 255, count: coverage.count)
    for i in coverage.indices where coverage[i] > 0 {
      let t = opacity * Double(coverage[i]) / 255
      tile[i] = UInt8((Double(tile[i]) * (1 - t) + gray * 255 * t).rounded())
    }
    return tile
  }
}
