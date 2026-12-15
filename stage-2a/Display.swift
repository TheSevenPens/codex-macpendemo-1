import Cocoa
import Core
import Metal

// The texture is a presentation cache only. The document owns pixels and history.
private let source = """
  #include <metal_stdlib>
  using namespace metal;
  vertex float4 fullscreen(uint i [[vertex_id]]){
   return float4(i==1?3.0:-1.0,i==2?3.0:-1.0,0,1);
  }
  fragment float4 image(float4 pos [[position]],texture2d<float> page [[texture(0)]],
   constant float4 *u [[buffer(0)]]){
   float2 delta=pos.xy-u[0].xy;
   float2 p=float2(dot(delta,u[1].xy),dot(delta,u[1].zw));
   float2 size=float2(page.get_width(),page.get_height());
   if(any(p<0.0)||any(p>=size)) return u[2];
   constexpr sampler nearest(coord::normalized,address::clamp_to_edge,filter::nearest);
   constexpr sampler linearSample(coord::normalized,address::clamp_to_edge,filter::linear);
   if(u[0].z>=1) return page.sample(nearest,p/size);
   float2 d=0.25/(size*u[0].z);
   float2 q=p/size;
   return 0.25*(page.sample(linearSample,q+d)+page.sample(linearSample,q-d)+
   page.sample(linearSample,q+float2(d.x,-d.y))+page.sample(linearSample,q+float2(-d.x,d.y)));
  }
  """
final class Display {
  let layer = CAMetalLayer()
  let gpu = MTLCreateSystemDefaultDevice()!
  let queue: MTLCommandQueue, pipeline: MTLRenderPipelineState
  var cache: MTLTexture?, paper: Pixel?, visible = true
  var background = SIMD4<Float>(0, 0, 0, 1)
  var pending = true
  weak var document: PaintDocument?
  init() {
    layer.device = gpu
    layer.pixelFormat = .bgra8Unorm
    layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
    queue = gpu.makeCommandQueue()!
    let lib = try! gpu.makeLibrary(source: source, options: nil)
    let p = MTLRenderPipelineDescriptor()
    p.vertexFunction = lib.makeFunction(name: "fullscreen")
    p.fragmentFunction = lib.makeFunction(name: "image")
    p.colorAttachments[0].pixelFormat = layer.pixelFormat
    pipeline = try! gpu.makeRenderPipelineState(descriptor: p)
  }
  func render(_ d: PaintDocument, _ scale: Double, into target: MTLTexture? = nil) {
    guard pending || target != nil else { return }
    let drawable = target == nil ? layer.nextDrawable() : nil
    guard let out = target ?? drawable?.texture else { return }
    let cmd = queue.makeCommandBuffer()!
    if cache == nil || document !== d || paper != d.paper || visible != d.showPaper {
      paper = d.paper
      visible = d.showPaper
      document = d
      let desc = MTLTextureDescriptor.texture2DDescriptor(
        pixelFormat: .rgba8Unorm, width: d.width, height: d.height, mipmapped: false)
      desc.usage = [.shaderRead, .renderTarget]
      let page = gpu.makeTexture(descriptor: desc)!
      var stripe = [Pixel](repeating: d.paper, count: d.width * 24)
      if !d.showPaper {
        for y in 0..<24 {
          for x in 0..<d.width {
            stripe[y * d.width + x] = Pixel(repeating: ((x / 12 + y / 12) % 2 == 0 ? 212 : 242))
            stripe[y * d.width + x].w = 255
          }
        }
      }
      stripe.withUnsafeBytes { buf in
        for y in stride(from: 0, to: d.height, by: 24) {
          page.replace(
            region: MTLRegionMake2D(0, y, d.width, min(24, d.height - y)), mipmapLevel: 0,
            withBytes: buf.baseAddress!, bytesPerRow: d.width * 4)
        }
      }
      cache = page
      d.invalidateAll()
    }
    let page = cache!
    let blit = cmd.makeBlitCommandEncoder()!
    var staging: MTLBuffer?
    var offset = 0
    let bytes = 64 * 64 * 4
    d.flush { x, y, w, h, buffer in
      if staging == nil || offset == staging!.length {
        staging = gpu.makeBuffer(length: bytes * 32, options: .storageModeShared)
        offset = 0
      }
      buffer.withUnsafeBytes {
        staging!.contents().advanced(by: offset).copyMemory(from: $0.baseAddress!, byteCount: bytes)
      }
      blit.copy(
        from: staging!, sourceOffset: offset, sourceBytesPerRow: 64 * 4, sourceBytesPerImage: bytes,
        sourceSize: MTLSize(width: w, height: h, depth: 1), to: page, destinationSlice: 0,
        destinationLevel: 0, destinationOrigin: MTLOrigin(x: x, y: y, z: 0))
      offset += bytes
    }
    blit.endEncoding()
    let pass = MTLRenderPassDescriptor()
    pass.colorAttachments[0].texture = out
    pass.colorAttachments[0].loadAction = .dontCare
    pass.colorAttachments[0].storeAction = .store
    let encoder = cmd.makeRenderCommandEncoder(descriptor: pass)!
    encoder.setRenderPipelineState(pipeline)
    encoder.setFragmentTexture(page, index: 0)
    let v = d.view
    let z = v.zoom * scale
    let s = v.scale * scale
    let u = [
      SIMD4<Float>(Float(v.pan.x * scale), Float(v.pan.y * scale), Float(z), 0),
      SIMD4<Float>(
        Float(cos(v.angle) / s.x), Float(sin(v.angle) / s.x), Float(-sin(v.angle) / s.y),
        Float(cos(v.angle) / s.y)), background,
    ]
    u.withUnsafeBytes { encoder.setFragmentBytes($0.baseAddress!, length: $0.count, index: 0) }
    encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    encoder.endEncoding()
    if let drawable { cmd.present(drawable) }
    cmd.commit()
    if target != nil {
      cmd.waitUntilCompleted()
      precondition(cmd.status == .completed)
    }
    pending = false
  }
}
