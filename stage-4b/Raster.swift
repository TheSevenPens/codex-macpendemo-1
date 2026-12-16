import Artwork
import Core
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct Raster {
  var pixels: [Pixel], w: Int, h: Int
  init(_ data: Data) throws {
    guard data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]),
      let src = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      let width = props[kCGImagePropertyPixelWidth] as? Int,
      let height = props[kCGImagePropertyPixelHeight] as? Int,
      (1...16384).contains(width), (1...16384).contains(height), width * height <= 134_217_728,
      let image = CGImageSourceCreateImageAtIndex(src, 0, nil),
      CGImageSourceGetStatusAtIndex(src, 0) == .statusComplete
    else { throw Archive.bad }
    w = width
    h = height
    var p = [Pixel](repeating: .zero, count: w * h)
    try p.withUnsafeMutableBytes { buf in
      guard
        let ctx = CGContext(
          data: buf.baseAddress, width: width, height: height, bitsPerComponent: 8,
          bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { throw Archive.bad }
      ctx.setBlendMode(.copy)
      ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
    }
    pixels = p
  }
  init(_ p: [Pixel], _ width: Int) {
    pixels = p
    w = width
    h = p.count / width
  }
  func place(_ width: Int, _ height: Int, _ x: Int, _ y: Int) -> ([Pixel], Int) {
    var out = [Pixel](repeating: .zero, count: width * height)
    var lost = 0
    for j in 0..<h {
      for i in 0..<w {
        let value = pixels[j * w + i]
        if x + i >= 0 && x + i < width && y + j >= 0 && y + j < height {
          out[(j + y) * width + i + x] = value
        } else if value.w > 0 {
          lost += 1
        }
      }
    }
    return (out, lost)
  }
  func png(_ thumbnail: Bool = false) throws -> Data {
    let dest = NSMutableData()
    guard
      let encoder = CGImageDestinationCreateWithData(
        dest, UTType.png.identifier as CFString, 1, nil)
    else { throw Archive.bad }
    if thumbnail && max(w, h) > 256 {
      let factor = Double(max(w, h)) / 256
      let width = max(1, Int(Double(w) / factor))
      let height = max(1, Int(Double(h) / factor))
      var small = [Pixel](repeating: .zero, count: width * height)
      for i in small.indices {
        small[i] = pixels[(i / width * h / height) * w + (i % width * w / width)]
      }
      return try Raster(small, width).png()
    }
    CGImageDestinationAddImage(encoder, Artwork.image(pixels, w, h), nil)
    guard CGImageDestinationFinalize(encoder) else { throw Archive.bad }
    return dest as Data
  }
}
