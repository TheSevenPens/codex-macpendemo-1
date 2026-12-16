import Artwork
import Core
import Foundation
import ImageIO

package enum DocumentError: LocalizedError {
  case invalid(String)
  package var errorDescription: String? {
    switch self {
    case .invalid(let message): return message
    }
  }
}
package enum Images {
  package static func validate(_ w: Int, _ h: Int, _ free: Int) throws {
    guard (1...16384).contains(w), (1...16384).contains(h) else {
      throw DocumentError.invalid("Use whole pixel dimensions from 1 to 16384.")
    }
    guard w * h * 8 <= free else {
      throw DocumentError.invalid(
        "Needs \((w*h*8+1_048_575)/1_048_576) MiB. \(free/1_048_576) MiB available. Close a document."
      )
    }
  }
  package static func open(_ data: Data, name: String, free: Int) throws -> PaintDocument {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      var w = props[kCGImagePropertyPixelWidth] as? Int,
      var h = props[kCGImagePropertyPixelHeight] as? Int
    else { throw DocumentError.invalid("Cannot read this image.") }
    if (props[kCGImagePropertyOrientation] as? Int ?? 1) > 4 { swap(&w, &h) }
    try validate(w, h, free)
    let temp = PaintDocument(w, h)
    try Artwork.insert(data, into: temp, name: name)
    let d = PaintDocument(w, h)
    d.name = name
    d.initialize([temp.layers[temp.selected]], paper: Pixel(repeating: 255), visible: false)
    return d
  }
}
