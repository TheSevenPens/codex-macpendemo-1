import Cocoa
import Core
import ImageIO
import UniformTypeIdentifiers

package enum Artwork {
  static let space = CGColorSpace(name: CGColorSpace.sRGB)!
  static let alpha = CGImageAlphaInfo.premultipliedLast.rawValue
  enum Failure: Error { case decode, encode }
  package static func image(_ pixels: [Pixel], _ w: Int, _ h: Int) -> CGImage {
    let data = pixels.withUnsafeBytes { Data($0) }
    return CGImage(
      width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 4 * w, space: space,
      bitmapInfo: CGBitmapInfo(rawValue: alpha), provider: CGDataProvider(data: data as CFData)!,
      decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
  }
  package static func png(_ doc: PaintDocument, transparent: Bool) throws -> Data {
    let data = NSMutableData()
    guard
      let out = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    else { throw Failure.encode }
    CGImageDestinationAddImage(
      out, image(doc.flattened(transparent: transparent), doc.width, doc.height), nil)
    guard CGImageDestinationFinalize(out) else { throw Failure.encode }
    return data as Data
  }
  @discardableResult package static func insert(_ data: Data, into doc: PaintDocument, name: String)
    throws -> Bool
  {
    guard let src = CGImageSourceCreateWithData(data as CFData, nil),
      let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
      let w = props[kCGImagePropertyPixelWidth] as? Int,
      let h = props[kCGImagePropertyPixelHeight] as? Int, w > 0, h > 0
    else { throw Failure.decode }
    let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
    let factor = min(
      1, Double(doc.width) / Double(orientation > 4 ? h : w),
      Double(doc.height) / Double(orientation > 4 ? w : h))
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: max(1, Int(Double(max(w, h)) * factor)),
    ]
    guard let bitmap = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
      throw Failure.decode
    }
    var pixels = [Pixel](repeating: .zero, count: doc.width * doc.height)
    try pixels.withUnsafeMutableBytes { buf in
      guard
        let c = CGContext(
          data: buf.baseAddress, width: doc.width, height: doc.height, bitsPerComponent: 8,
          bytesPerRow: 4 * doc.width, space: space, bitmapInfo: alpha)
      else { throw Failure.decode }
      c.draw(
        bitmap,
        in: CGRect(
          x: (doc.width - bitmap.width) / 2, y: (doc.height - bitmap.height) / 2,
          width: bitmap.width, height: bitmap.height))
    }
    doc.importLayer(pixels, named: name)
    return factor < 1
  }
  @MainActor package static func file(
    _ id: String, doc: PaintDocument, window: NSWindow, update: @escaping (String?) -> Void
  ) {
    if id == "file.import" {
      let panel = NSOpenPanel()
      panel.allowedContentTypes = [.png, .jpeg]
      panel.beginSheetModal(for: window) { response in
        guard response == .OK, let url = panel.url else { return }
        do {
          let scaled = try insert(
            Data(contentsOf: url), into: doc, name: url.deletingPathExtension().lastPathComponent)
          update(scaled ? "Image scaled to fit the document." : nil)
        } catch { update("Couldn’t read this image.") }
      }
    } else {
      let panel = NSSavePanel()
      panel.allowedContentTypes = [.png]
      panel.nameFieldStringValue = "Untitled.png"
      panel.message = "PNG flattens your layers and omits undo history."
      panel.beginSheetModal(for: window) { response in
        guard response == .OK, let url = panel.url else { return }
        do {
          try png(doc, transparent: id == "file.exportTransparent").write(to: url, options: .atomic)
        } catch { update("Couldn’t export this PNG.") }
      }
    }
  }
}
