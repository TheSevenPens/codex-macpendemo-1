import Cocoa
import Core
import Metal

let device = MTLCreateSystemDefaultDevice()!
let commands = device.makeCommandQueue()!
let code = """
  #include <metal_stdlib>
  using namespace metal;
  kernel void paint(texture2d<float,access::read> doc [[texture(0)]],
   texture2d<float,access::write> out [[texture(1)]],
   constant float2 *m [[buffer(0)]], device const uint2 *blocks [[buffer(1)]],
   uint3 tid [[thread_position_in_grid]]){
   uint2 xy=blocks[tid.z]+tid.xy;
   if(xy.x>=out.get_width()||xy.y>=out.get_height())return;
   float2 p=float2(xy)+0.5;
   float2 q=m[0]+p.x*m[1]+p.y*m[2];
   out.write(all(q>=0)&&all(q<float2(4000,3000))?doc.read(uint2(q)):float4(.23,.22,.21,1),xy);
  }
  """
let compute = try! device.makeComputePipelineState(
  function: device.makeLibrary(source: code, options: nil).makeFunction(name: "paint")!)
func texture(_ w: Int, _ h: Int, _ shared: Bool = false) -> MTLTexture {
  let d = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
  d.storageMode = shared ? .shared : .private
  d.usage = [.shaderRead, .shaderWrite]
  return device.makeTexture(descriptor: d)!
}
final class Renderer {
  let doc = texture(4000, 3000), image: MTLTexture, layer = CAMetalLayer()
  let width: Int, height: Int
  var counts = [Int]()
  init(_ w: Int, _ h: Int) {
    width = w
    height = h
    image = texture(w, h, true)
    layer.device = device
    layer.framebufferOnly = false
    layer.drawableSize = CGSize(width: w, height: h)
    layer.maximumDrawableCount = 3
    layer.displaySyncEnabled = true
    layer.presentsWithTransaction = false
  }
  // The persistent image survives drawable rotation. Only invalid blocks are shaded.
  func render(_ d: Paper, _ view: ViewMap, full: Bool = false, check: Bool = false) {
    let dirty = full ? Set(d.tiles.indices) : d.dirty
    guard !dirty.isEmpty else { return }
    let cmd = commands.makeCommandBuffer()!
    let upload = device.makeBuffer(length: dirty.count * 16384, options: .storageModeShared)!
    let blit = cmd.makeBlitCommandEncoder()!
    var blocks = Set<SIMD2<UInt32>>()
    let all = dirty.count == d.tiles.count
    for (i, id) in dirty.enumerated() {
      let x = id % 63 * 64
      let y = id / 63 * 64
      d.tiles[id].withUnsafeBytes {
        upload.contents().advanced(by: i * 16384).copyMemory(
          from: $0.baseAddress!, byteCount: 16384)
      }
      blit.copy(
        from: upload, sourceOffset: i * 16384, sourceBytesPerRow: 256, sourceBytesPerImage: 0,
        sourceSize: .init(width: min(64, 4000 - x), height: min(64, 3000 - y), depth: 1), to: doc,
        destinationSlice: 0, destinationLevel: 0, destinationOrigin: .init(x: x, y: y, z: 0))
      if all { continue }
      let center = view.screen(P(Double(x + 32), Double(y + 32)))
      let r = view.zoom * 32 * (abs(sin(view.angle)) + abs(cos(view.angle))) + 1
      let a = max(0, Int(center.x - r) / 16)
      let b = max(0, Int(center.y - r) / 16)
      let endX = min((width + 15) / 16, Int(center.x + r) / 16 + 1)
      let endY = min((height + 15) / 16, Int(center.y + r) / 16 + 1)
      if a < endX && b < endY {
        for j in b..<endY {
          for k in a..<endX { blocks.insert(.init(UInt32(k * 16), UInt32(j * 16))) }
        }
      }
    }
    blit.endEncoding()
    if all {
      for j in stride(from: 0, to: height, by: 16) {
        for k in stride(from: 0, to: width, by: 16) { blocks.insert(.init(UInt32(k), UInt32(j))) }
      }
    }
    if !blocks.isEmpty {
      let offsets = Array(blocks)
      let c = cmd.makeComputeCommandEncoder()!
      c.setComputePipelineState(compute)
      c.setTexture(doc, index: 0)
      c.setTexture(image, index: 1)
      let o = view.doc(.zero)
      let m = [o, view.doc(P(1, 0)) - o, view.doc(P(0, 1)) - o].map { SIMD2<Float>($0) }
      c.setBytes(m, length: 24, index: 0)
      c.setBuffer(
        device.makeBuffer(bytes: offsets, length: offsets.count * 8, options: .storageModeShared)!,
        offset: 0, index: 1)
      c.dispatchThreadgroups(
        .init(width: 1, height: 1, depth: blocks.count),
        threadsPerThreadgroup: .init(width: 16, height: 16, depth: 1))
      c.endEncoding()
    }
    if !check, let target = layer.nextDrawable() {
      let copy = cmd.makeBlitCommandEncoder()!
      copy.copy(from: image, to: target.texture)
      copy.endEncoding()
      cmd.present(target)
    }
    cmd.commit()
    if check {
      cmd.waitUntilCompleted()
      precondition(cmd.status == .completed)
    }
    counts.append(dirty.count)
    d.dirty.removeAll(keepingCapacity: true)
  }
  func pixels() -> Data {
    var bytes = Data(count: width * height * 4)
    bytes.withUnsafeMutableBytes {
      image.getBytes(
        $0.baseAddress!, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height),
        mipmapLevel: 0)
    }
    return bytes
  }
}
