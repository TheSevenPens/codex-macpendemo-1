import Cocoa
import Metal

// Bake the layered light curtains once. Each timed frame only samples this texture.
let skySource = """
  #include <metal_stdlib>
  using namespace metal;
  float hash21(float2 p){
    float3 q=fract(p.xyx*float3(.1031,.1030,.0973));
    q+=dot(q,q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
  }
  kernel void sky(texture2d<float,access::write> dst [[texture(0)]],uint2 q [[thread_position_in_grid]]){
    float2 p=(float2(q)+.5)/float2(1120,604);
    float x=p.x, y=p.y;
    float edge=pow(abs(x-.5)*2,1.6);
    float3 c=float3(.034,.019,.084)+float3(.085,.025,.16)*edge;
    float3 light=0;
    for(int i=0;i<3;i++){
      float u=i==1?1-x:x;
      float f=5*u+1.6*i;
      float ridge=.63+.21*sin(f-.52)+.095*sin(2.45*f+.3)+.025*sin(6*f+2.5*sin(f));
      float d=y-ridge;
      float wave=.63+.21*sin(104*u+5*sin(36*u))+.11*sin(340*u)+.05*sin(900*u);
      float glow=exp(-abs(d)*5)*.32+exp(-abs(d)*25)*.29;
      float ribbon=exp(-abs(d)*95)*.35+exp(-abs(d)*360)*.18;
      float rays=wave*exp(-abs(d)*9)*smoothstep(-.34,0.f,d)*(1-smoothstep(-.02,.018,d));
      float3 tint=i==0?float3(.49,.15,1):i==1?float3(.91,.085,.63):float3(.21,.19,.94);
      light+=tint*(glow+ribbon+rays*.6)*(.17+.86*edge)*(.35+.65*(1-u));
    }
    c+=light*(.5+.5*smoothstep(.0,.18,y));
    for(int k=0;k<2;k++){
      float2 grid=float2(q)/(k==0?19.f:58.f);
      float2 id=floor(grid);
      float seed=hash21(id+12.3);
      float2 delta=(fract(grid)-(.15+.7*float2(hash21(id),hash21(id+2.7))))*(k==0?19.f:58.f);
      float r=length(delta);
      float star=exp(-r*r*(k==0?2.6:.92));
      if(k==1)star+=.25*exp(-r*.53)+.37*exp(-min(abs(delta.x),abs(delta.y))*4-r*.36);
      c+=float3(.87,.8,1)*star*smoothstep(.52,1.f,seed)*(.4+.6*edge);
    }
    c+=(hash21(float2(q))-.5)/135;
    dst.write(float4(c,1),q);
  }
  """
let skyTexture: MTLTexture = {
  let descriptor = MTLTextureDescriptor.texture2DDescriptor(
    pixelFormat: .rgba8Unorm, width: 1120, height: 604, mipmapped: false)
  descriptor.storageMode = .shared
  descriptor.usage = [.shaderRead, .shaderWrite]
  let texture = gpu.makeTexture(descriptor: descriptor)!
  let fn = try! gpu.makeLibrary(source: skySource, options: nil).makeFunction(name: "sky")!
  let cmd = queue.makeCommandBuffer()!
  let encoder = cmd.makeComputeCommandEncoder()!
  encoder.setComputePipelineState(try! gpu.makeComputePipelineState(function: fn))
  encoder.setTexture(texture, index: 0)
  encoder.dispatchThreads(
    .init(width: 1120, height: 604, depth: 1),
    threadsPerThreadgroup: .init(width: 16, height: 16, depth: 1))
  encoder.endEncoding()
  cmd.commit()
  cmd.waitUntilCompleted()
  precondition(cmd.status == .completed)
  return texture
}()
func skyBackground() -> NSImageView {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1120, pixelsHigh: 604, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 4480, bitsPerPixel: 32
  )!
  skyTexture.getBytes(
    bitmap.bitmapData!, bytesPerRow: 4480, from: MTLRegionMake2D(0, 0, 1120, 604), mipmapLevel: 0)
  let image = NSImage(size: bitmap.size)
  image.addRepresentation(bitmap)
  let view = NSImageView(frame: NSRect(origin: .zero, size: image.size))
  view.image = image
  return view
}
