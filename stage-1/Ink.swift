import Cocoa
import Core
import Metal

let gpu = MTLCreateSystemDefaultDevice()!
let queue = gpu.makeCommandQueue()!
private let source = """
  #include <metal_stdlib>
  using namespace metal;
  struct Vertex {float4 pos [[position]]; float2 local; float2 radii; float alpha;};
  vertex Vertex mark(uint i [[vertex_id]],uint j [[instance_id]],device const float4 *data [[buffer(0)]],constant float2 &size [[buffer(1)]]){
   const float2 corners[6]={{-1,-1},{1,-1},{-1,1},{-1,1},{1,-1},{1,1}};
   float4 d=data[2*j],f=data[2*j+1];
   float2 a=corners[i]*(d.zw+2);
   float2 p=d.xy+float2(a.x*f.x-a.y*f.y,a.x*f.y+a.y*f.x);
   return {float4(p/size*float2(2,-2)+float2(-1,1),0,1),a/d.zw,d.zw,f.z};
  }
  fragment float coverage(Vertex in [[stage_in]]){
   float r=length(in.local);
   return saturate(.5+(1-r)/max(fwidth(r),.00001))*in.alpha;
  }
  kernel void compose(texture2d<float,access::read> paper [[texture(0)]],texture2d<float,access::read> mask [[texture(1)]],texture2d<float,access::write> out [[texture(2)]],constant float4 &ink [[buffer(0)]],uint2 q [[thread_position_in_grid]]){
   float a=mask.read(q).r;
   out.write(mix(paper.read(q),ink,a),q);
  }
  """
private let lib = try! gpu.makeLibrary(source: source, options: nil)
private let composite = try! gpu.makeComputePipelineState(
  function: lib.makeFunction(name: "compose")!)
private let marks: MTLRenderPipelineState = {
  let p = MTLRenderPipelineDescriptor()
  p.vertexFunction = lib.makeFunction(name: "mark")
  p.fragmentFunction = lib.makeFunction(name: "coverage")
  let a = p.colorAttachments[0]!
  a.pixelFormat = .r8Unorm
  a.isBlendingEnabled = true
  a.rgbBlendOperation = .max
  a.sourceRGBBlendFactor = .one
  a.destinationRGBBlendFactor = .one
  return try! gpu.makeRenderPipelineState(descriptor: p)
}()
final class Ink {
  let layer = CAMetalLayer()
  var scale = 1.0, w = 0, h = 0, history = [InkOp](), pending = [InkOp]()
  var base: MTLTexture!, image: MTLTexture!, mask: MTLTexture!
  // base owns the last committed pixels. image is the current stroke over base.
  var active = false
  var visible: MTLTexture { active ? image : base }
  var needsPresent = false
  var red = false, resetMask = true
  init() {
    layer.device = gpu
    layer.framebufferOnly = false
    layer.maximumDrawableCount = 3
    layer.displaySyncEnabled = true
    layer.presentsWithTransaction = false
  }
  func enqueue(_ op: InkOp) {
    if case .clear = op {
      history.removeAll()
      pending.removeAll()
    }
    history.append(op)
    pending.append(op)
  }
  func resize(_ size: NSSize, _ s: Double) {
    let x = max(1, Int((size.width * s).rounded()))
    let y = max(1, Int((size.height * s).rounded()))
    guard x != w || y != h || scale != s else { return }
    scale = s
    w = x
    h = y
    layer.contentsScale = s
    layer.drawableSize = CGSize(width: w, height: h)
    func make(_ format: MTLPixelFormat) -> MTLTexture {
      let d = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: format, width: w, height: h, mipmapped: false)
      d.storageMode = .shared
      d.usage = [.shaderRead, .shaderWrite, .renderTarget]
      return gpu.makeTexture(descriptor: d)!
    }
    base = make(.bgra8Unorm)
    image = make(.bgra8Unorm)
    mask = make(.r8Unorm)
    pending = [.clear] + history
  }
  // Submit accumulated bursts to a persistent image. Only the view link presents.
  func present() {
    render()
    guard needsPresent, let target = layer.nextDrawable() else { return }
    let cmd = queue.makeCommandBuffer()!
    let b = cmd.makeBlitCommandEncoder()!
    b.copy(from: visible, to: target.texture)
    b.endEncoding()
    cmd.present(target)
    cmd.commit()
    needsPresent = false
  }
  func render(test: Bool = false) {
    guard !pending.isEmpty && w > 0 else { return }
    // A lift after the last batch was submitted only changes ownership.
    if pending.count == 1, case .commit = pending[0], active {
      swap(&base, &image)
      resetMask = true
      active = false
      pending.removeAll(keepingCapacity: true)
      return
    }
    let cmd = queue.makeCommandBuffer()!
    var data = [SIMD4<Float>]()
    func pass(_ tex: MTLTexture, _ clear: Bool, _ color: Double) -> MTLRenderCommandEncoder {
      let p = MTLRenderPassDescriptor()
      let a = p.colorAttachments[0]!
      a.texture = tex
      a.loadAction = clear ? .clear : .load
      a.storeAction = .store
      a.clearColor = MTLClearColorMake(color, color, color, 1)
      return cmd.makeRenderCommandEncoder(descriptor: p)!
    }
    func flush() {
      if !resetMask && data.isEmpty { return }
      let enc = pass(mask, resetMask, 0)
      resetMask = false
      if !data.isEmpty {
        var size = SIMD2<Float>(Float(w), Float(h))
        enc.setRenderPipelineState(marks)
        enc.setVertexBuffer(
          gpu.makeBuffer(bytes: data, length: data.count * 16, options: .storageModeShared)!,
          offset: 0, index: 0)
        enc.setVertexBytes(&size, length: 8, index: 1)
        enc.drawPrimitives(
          type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: data.count / 2)
        data.removeAll(keepingCapacity: true)
      }
      enc.endEncoding()
    }
    func merge() {
      flush()
      let e = cmd.makeComputeCommandEncoder()!
      var color: SIMD4<Float> = red ? [0.91, 0.14, 0.21, 1] : [0.10, 0.08, 0.22, 1]
      e.setComputePipelineState(composite)
      e.setTexture(base, index: 0)
      e.setTexture(mask, index: 1)
      e.setTexture(image, index: 2)
      e.setBytes(&color, length: 16, index: 0)
      e.dispatchThreads(
        .init(width: w, height: h, depth: 1),
        threadsPerThreadgroup: .init(width: 16, height: 16, depth: 1))
      e.endEncoding()
    }
    for op in pending {
      switch op {
      case .clear:
        pass(base, true, 1).endEncoding()
        fallthrough
      case .cancel:
        data.removeAll()
        resetMask = true
        active = false
      case .begin(let eraser):
        red = eraser
        resetMask = true
        active = true
      case .dab(let d):
        data.append(
          .init(
            Float(d.p.x * scale), Float(d.p.y * scale), Float(d.radii.x * scale),
            Float(d.radii.y * scale)))
        data.append(.init(Float(cos(d.angle)), Float(sin(d.angle)), Float(d.alpha), 0))
      case .commit:
        if !data.isEmpty { merge() }
        swap(&base, &image)
        resetMask = true
        active = false
      }
    }
    pending.removeAll(keepingCapacity: true)
    if active { merge() }
    needsPresent = true
    cmd.commit()
    if test {
      cmd.waitUntilCompleted()
      precondition(cmd.status == .completed)
    }
  }
  func pixels() -> [UInt32] {
    var result = [UInt32](repeating: 0, count: w * h)
    result.withUnsafeMutableBytes {
      visible.getBytes(
        $0.baseAddress!, bytesPerRow: w * 4, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
    }
    return result
  }
}
