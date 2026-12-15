import Foundation
import Metal

func uploads() {
  let desc = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .bgra8Unorm, width: 4000, height: 3000, mipmapped: false)
  desc.storageMode = .shared
  let direct = gpu.makeTexture(descriptor: desc)!
  desc.storageMode = .private
  let copy = gpu.makeTexture(descriptor: desc)!
  let src = gpu.makeBuffer(length: 48_000_000, options: .storageModeShared)!
  let pixels = src.contents().assumingMemoryBound(to: UInt32.self)
  for name in ["fast-stroke", "figure-eight"] {
    let json =
      try! JSONSerialization.jsonObject(
        with: Data(contentsOf: URL(fileURLWithPath: "shell/spec/strokes/" + name + ".json")))
      as! [String: Any]
    let rows = (json["strokes"] as! [[String: Any]])[0]["readings"] as! [[NSNumber]]
    let xs = rows.map { $0[1].doubleValue }
    let ys = rows.map { $0[2].doubleValue }
    let z = min(3200 / (xs.max()! - xs.min()!), 2400 / (ys.max()! - ys.min()!))
    let r = name == "fast-stroke" ? 16 : 150
    var dirty = Set<Int>()
    for i in rows.indices {
      let x = 2000 + Int((xs[i] - (xs.max()! + xs.min()!) / 2) * z)
      let y = 1500 + Int((ys[i] - (ys.max()! + ys.min()!) / 2) * z)
      for j in -r...r {
        let h = Int(sqrt(Double(r * r - j * j)))
        for k in (x - h)...(x + h) { pixels[(y + j) * 4000 + k] = 0xff99_4422 }
        for a in ((x - h) / 64)...((x + h) / 64) { dirty.insert((y + j) / 64 * 63 + a) }
      }
      if i % ((r == 16) ? 3 : 4) != (r == 16 ? 2 : 3) && i != rows.count - 1 { continue }
      for shared in (i % 2 == 0 ? [true, false] : [false, true]) {
        let start = now()
        let cmd = queue.makeCommandBuffer()!
        let blit = cmd.makeBlitCommandEncoder()!
        for id in dirty {
          let a = id % 63 * 64
          let b = id / 63 * 64
          let offset = (b * 4000 + a) * 4
          let region = MTLRegionMake2D(a, b, min(64, 4000 - a), min(64, 3000 - b))
          if shared {
            direct.replace(
              region: region, mipmapLevel: 0, withBytes: src.contents() + offset, bytesPerRow: 16000
            )
          } else {
            blit.copy(
              from: src, sourceOffset: offset, sourceBytesPerRow: 16000, sourceBytesPerImage: 0,
              sourceSize: region.size, to: copy, destinationSlice: 0, destinationLevel: 0,
              destinationOrigin: region.origin)
          }
        }
        blit.endEncoding()
        cmd.commit()
        let submitted = now()
        cmd.waitUntilCompleted()
        logRow(
          "upload", name, shared, dirty.count, submitted - start, now() - start, cmd.status.rawValue
        )
      }
      dirty.removeAll()
    }
  }
}
