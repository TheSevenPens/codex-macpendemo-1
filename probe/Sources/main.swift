import Cocoa
import IOKit.hid
import Metal
import ScreenCaptureKit

let app = NSApplication.shared
let gpu = MTLCreateSystemDefaultDevice()!
let queue = gpu.makeCommandQueue()!
let checking = CommandLine.arguments.contains("--guide-check")
let pen = checking || CommandLine.arguments.contains("--pen")
let out = pen ? "probe/results/session-\(UUID().uuidString).tsv" : "probe/results/machine.tsv"
func openLog() -> FileHandle {
  if checking { return .nullDevice }
  if pen {
    try! Data().write(to: URL(fileURLWithPath: out), options: .withoutOverwriting)
  } else {
    FileManager.default.createFile(atPath: out, contents: nil)
  }
  return FileHandle(forWritingAtPath: out)!
}
var file: FileHandle? = pen ? nil : openLog()
let lock = NSLock()
func logRow(_ fields: Any...) {
  let line = fields.map { String(describing: $0) }.joined(separator: "\t") + "\n"
  lock.lock()
  file?.write(Data(line.utf8))
  lock.unlock()
}
func now() -> Double { CACurrentMediaTime() }
var senders = [UInt: Int]()
let hid = IOHIDManagerCreate(nil, 0)
func reports() {
  guard IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted else {
    logRow("skip", "Input Monitoring")
    return
  }
  IOHIDManagerSetDeviceMatching(hid, ["DeviceUsagePage": 13] as CFDictionary)
  IOHIDManagerRegisterInputReportWithTimeStampCallback(
    hid,
    { _, _, sender, _, id, _, length, stamp in
      let arrival = now()
      let key = UInt(bitPattern: sender)
      if senders[key] == nil { senders[key] = senders.count }
      var info = mach_timebase_info_data_t()
      mach_timebase_info(&info)
      let seconds = Double(stamp) * Double(info.numer) / Double(info.denom) / 1e9
      logRow("hid", arrival, senders[key]!, id, length, seconds)
    }, nil)
  IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
  logRow("open", IOHIDManagerOpen(hid, 0))
}
let shader = """
  #include <metal_stdlib>
  using namespace metal;
  kernel void show(texture2d<float,access::write> dst [[texture(0)]],
      texture2d<float,access::read> sky [[texture(1)]], constant float &clock [[buffer(2)]], constant float2 &p [[buffer(0)]], constant float4 &guide [[buffer(1)]], uint2 q [[thread_position_in_grid]]){
    if(guide.z<0){dst.write(float4(float3(float((q.x^q.y)&1)),1),q);return;}
    float2 a=(float2(q)+.5)/guide.w;
    float2 rel=a-float2(560,204);
    float3 bg=sky.read(uint2(a)+uint2(0,91)).rgb;
    float shimmer=sin(a.x*.021+clock*.86+sin(a.y*.017));
    bg*=1+.11*shimmer*smoothstep(0.f,48.f,min(a.y,408-a.y));
    float3 col=bg;
    float d=abs(length(rel)-150);
    if(guide.z==1){
      float2 v=float2(clamp(rel.x,-390.f,390.f),rel.y);
      float u=fmod(v.x+390,260.f);
      float2 b=float2(min(u,260-u),v.y-110);
      float2 edge=float2(130,-220);
      d=length(b-edge*clamp(dot(b,edge)/dot(edge,edge),0.f,1.f));
      if(abs(rel.x)>390)d=length(float2(abs(rel.x)-390.f,rel.y-110));
    }
    if(guide.z==2)d=abs(length(rel)-55);
    float3 mint=float3(.21,.86,.78);
    float3 gold=float3(1,.83,.12);
    col=mix(col,mint,1-smoothstep(13.f,14.f,d));
    float radius=guide.z==2? 25+guide.x:25;
    float dist=distance(a,guide.z==2?float2(560,204):guide.xy);
    if(dist<radius+6)col=bg;
    if(dist<radius+3)col=float3(1);
    if(dist<radius)col=gold;
    float dotDist=distance(a,p);
    if(dotDist<11)col=bg;
    if(dotDist<8)col=float3(1,.28,.48);
    dst.write(float4(col,1),q);
  }
  """
let pipeline = try! gpu.makeComputePipelineState(
  function: gpu.makeLibrary(source: shader, options: nil).makeFunction(name: "show")!)
class Pad: NSView {
  override var isFlipped: Bool { true }
  let metal = CAMetalLayer()
  var samples = [Double](), point = SIMD2<Float>(-1, 0), phase = "", last = 0.0
  var guide = SIMD4<Float>(-1, -1, -1, 1)
  func record(_ e: NSEvent) {
    if pen && !session.listening { return }
    let t = now()
    let mouse: [NSEvent.EventType] = [
      .leftMouseDown, .leftMouseUp, .leftMouseDragged, .mouseMoved, .rightMouseDragged,
      .otherMouseDragged,
    ]
    guard mouse.contains(e.type) || e.type == .tabletPoint || e.type == .tabletProximity else {
      return
    }
    if e.type == .tabletProximity || (mouse.contains(e.type) && e.subtype == .tabletProximity) {
      if pen {
        session.tool = e.isEnteringProximity ? e.pointingDeviceType : .unknown
        if !e.isEnteringProximity { session.cancelHold() }
      }
      logRow("prox", phase, t, e.isEnteringProximity, e.pointingDeviceType.rawValue)
      return
    }
    let native = e.type == .tabletPoint
    let tablet = native || e.subtype == .tabletPoint
    let p = convert(e.locationInWindow, from: nil)
    if pen {
      guard bounds.contains(p) || e.type == .leftMouseUp else {
        session.cancelHold()
        return
      }
      session.event(e, p, tablet, t)
      guard session.running else { return }
    }
    if pen && tablet && e.type != .mouseMoved {
      samples.append(t)
      point = SIMD2(Float(p.x), Float(p.y))
    }
    logRow(
      native ? "native" : tablet ? "tablet" : "mouse", phase, t, e.timestamp, e.type.rawValue,
      e.locationInWindow.x, e.locationInWindow.y, e.type == .mouseMoved ? Float.nan : e.pressure,
      tablet ? e.tilt.x : 0,
      tablet ? e.tilt.y : 0, tablet ? e.rotation : 0, tablet ? e.tangentialPressure : 0,
      tablet ? e.absoluteX : 0, tablet ? e.absoluteY : 0,
      e.cgEvent?.getIntegerValueField(.eventSourceUserData) ?? 0)
  }
  @objc func tick(_ link: CADisplayLink) {
    let t = now()
    if pen && !session.update(t) { return }
    let tag = phase
    let dt = t - last
    last = t
    guard let d = metal.nextDrawable() else { return }
    let b = queue.makeCommandBuffer()!
    let c = b.makeComputeCommandEncoder()!
    c.setComputePipelineState(pipeline)
    c.setTexture(d.texture, index: 0)
    c.setTexture(skyTexture, index: 1)
    var clock = Float(t.truncatingRemainder(dividingBy: 10000))
    c.setBytes(&clock, length: 4, index: 2)
    c.setBytes(&point, length: 8, index: 0)
    c.setBytes(&guide, length: 16, index: 1)
    c.dispatchThreads(
      .init(width: d.texture.width, height: d.texture.height, depth: 1),
      threadsPerThreadgroup: .init(width: 16, height: 16, depth: 1))
    c.endEncoding()
    let ts = samples
    samples = []
    if !pen || session.measuring {
      d.addPresentedHandler { dr in
        logRow("present", tag, t, dr.presentedTime, ts.last ?? 0, ts.count)
      }
    }
    if metal.presentsWithTransaction {
      b.commit()
      b.waitUntilScheduled()
      d.present()
    } else {
      b.present(d)
      b.commit()
    }
    if !pen || session.measuring { logRow("frame", tag, t, dt, now() - t) }
  }
}
let pad = Pad(frame: NSRect(x: 0, y: 0, width: pen ? 1120 : 800, height: pen ? 408 : 560))
let w = NSWindow(
  contentRect: pad.bounds, styleMask: pen ? [.titled, .closable] : [.titled], backing: .buffered,
  defer: false)
let m = pad.metal
m.device = gpu
m.framebufferOnly = false
pad.wantsLayer = true
pad.layer = m
w.contentView = pad
w.acceptsMouseMovedEvents = true
app.setActivationPolicy(.regular)
NSEvent.addLocalMonitorForEvents(matching: .any) { e in
  if e.window === w || e.type == .tabletProximity { pad.record(e) }
  return e
}
let link = pad.displayLink(target: pad, selector: #selector(Pad.tick))
func delay(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
@MainActor func inspect(_ s: NSScreen) async throws {
  let id = (s.deviceDescription[.init("NSScreenNumber")] as! NSNumber).uint32Value
  let mode = CGDisplayCopyDisplayMode(id)!
  let modes =
    CGDisplayCopyAllDisplayModes(
      id, [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary) as! [CGDisplayMode]
  logRow(
    "display", s.localizedName, s.backingScaleFactor, mode.width, mode.height, mode.pixelWidth,
    mode.pixelHeight,
    modes.filter { $0.ioFlags & 0x0200_0000 != 0 }.map { [$0.pixelWidth, $0.pixelHeight] },
    w.screen!.localizedName)
  if AXIsProcessTrusted(), app.isActive, w.isKeyWindow,
    NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
  {
    let p = w.convertPoint(toScreen: NSPoint(x: 220, y: 220))
    let e = CGEvent(
      mouseEventSource: nil, mouseType: .leftMouseDragged,
      mouseCursorPosition: CGPoint(x: p.x, y: NSScreen.screens[0].frame.height - p.y),
      mouseButton: .left)!
    e.setIntegerValueField(.mouseEventSubtype, value: 1)
    e.setIntegerValueField(.eventSourceUserData, value: 151)
    e.setDoubleValueField(.mouseEventPressure, value: 0.625)
    e.setDoubleValueField(.tabletEventPointPressure, value: 0.625)
    e.postToPid(getpid())
    logRow("posted", now())
    await delay(0.3)
  } else {
    logRow("skip", "Accessibility or foreground", AXIsProcessTrusted(), app.isActive, w.isKeyWindow)
  }
  guard CGPreflightScreenCaptureAccess() else {
    logRow("skip", "Screen Recording")
    return
  }
  let content = try await SCShareableContent.current
  guard let win = content.windows.first(where: { $0.windowID == w.windowNumber }) else { return }
  let f = SCContentFilter(desktopIndependentWindow: win)
  let cfg = SCStreamConfiguration()
  cfg.ignoreShadowsSingleWindow = true
  cfg.showsCursor = false
  cfg.width = Int(w.frame.width * s.backingScaleFactor)
  cfg.height = Int(w.frame.height * s.backingScaleFactor)
  let img = try await SCScreenshotManager.captureImage(contentFilter: f, configuration: cfg)
  let rep = NSBitmapImageRep(cgImage: img)
  var bad = 0
  for y in 80..<img.height - 20 {
    for x in 20..<img.width - 20 {
      let a = rep.colorAt(x: x, y: y)!.usingColorSpace(.deviceRGB)!.redComponent
      if abs(a - CGFloat((x ^ y) & 1)) > 0.02 { bad += 1 }
    }
  }
  logRow("checker", img.width, img.height, bad, (img.width - 40) * (img.height - 100))
  try rep.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: "probe/results/\(id).png"))
}
let session = Session()
Task { @MainActor in
  app.activate(ignoringOtherApps: true)
  if pen {
    session.show()
    return
  }
  uploads()
  link.add(to: .main, forMode: .common)
  for s in NSScreen.screens {
    w.setFrameOrigin(.init(x: s.frame.midX - 400, y: s.frame.midY - 280))
    w.makeKeyAndOrderFront(nil)
    m.contentsScale = s.backingScaleFactor
    m.drawableSize = pad.convertToBacking(pad.bounds).size
    pad.phase = s.localizedName + " idle"
    w.title = s.localizedName + " • Get ready"
    await delay(2)
    do { try await inspect(s) } catch { logRow("error", error) }
  }
  link.invalidate()
  await delay(0.3)
  logRow("end", now())
  app.terminate(nil)
}
app.run()
