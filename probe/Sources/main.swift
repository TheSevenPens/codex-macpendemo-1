import Cocoa
import IOKit.hid
import Metal
import ScreenCaptureKit

let app = NSApplication.shared
let gpu = MTLCreateSystemDefaultDevice()!
let queue = gpu.makeCommandQueue()!
let pen = CommandLine.arguments.contains("--pen")
let out = "probe/results/" + (pen ? "session" : "machine") + ".tsv"
FileManager.default.createFile(atPath: out, contents: nil)
let file = FileHandle(forWritingAtPath: out)!
let lock = NSLock()
func logRow(_ fields: Any...) {
  let line = fields.map { String(describing: $0) }.joined(separator: "\t") + "\n"
  lock.lock()
  file.write(Data(line.utf8))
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
  kernel void show(texture2d<float,access::write> dst [[texture(0)]],constant float2 &p [[buffer(0)]],uint2 q [[thread_position_in_grid]]){
  float c=p.x<0?float((q.x^q.y)&1):float(distance(float2(q),p)>14)*0.85;
  dst.write(float4(c,c,c,1),q);}
  """
let pipeline = try! gpu.makeComputePipelineState(
  function: gpu.makeLibrary(source: shader, options: nil).makeFunction(name: "show")!)
class Pad: NSView {
  override var isFlipped: Bool { true }
  let metal = CAMetalLayer()
  var samples = [Double](), point = SIMD2<Float>(-1, 0), phase = "", last = 0.0
  func record(_ e: NSEvent) {
    let t = now()
    let mouse: [NSEvent.EventType] = [
      .leftMouseDown, .leftMouseUp, .leftMouseDragged, .mouseMoved, .rightMouseDragged,
      .otherMouseDragged,
    ]
    guard mouse.contains(e.type) || e.type == .tabletPoint || e.type == .tabletProximity else {
      return
    }
    if e.type == .tabletProximity || (mouse.contains(e.type) && e.subtype == .tabletProximity) {
      logRow("prox", phase, t, e.isEnteringProximity, e.pointingDeviceType.rawValue)
      return
    }
    let native = e.type == .tabletPoint
    let tablet = native || e.subtype == .tabletPoint
    let p = convert(e.locationInWindow, from: nil)
    if pen && e.type != .mouseMoved {
      samples.append(t)
      point = SIMD2(Float(p.x), Float(p.y)) * Float(metal.contentsScale)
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
    let tag = phase
    let dt = t - last
    last = t
    guard let d = metal.nextDrawable() else { return }
    let b = queue.makeCommandBuffer()!
    let c = b.makeComputeCommandEncoder()!
    c.setComputePipelineState(pipeline)
    c.setTexture(d.texture, index: 0)
    c.setBytes(&point, length: 8, index: 0)
    c.dispatchThreads(
      .init(width: d.texture.width, height: d.texture.height, depth: 1),
      threadsPerThreadgroup: .init(width: 16, height: 16, depth: 1))
    c.endEncoding()
    let ts = samples
    samples = []
    d.addPresentedHandler { dr in
      logRow("present", tag, t, dr.presentedTime, ts.last ?? 0, ts.count)
    }
    if metal.presentsWithTransaction {
      b.commit()
      b.waitUntilScheduled()
      d.present()
    } else {
      b.present(d)
      b.commit()
    }
    logRow("frame", tag, t, dt, now() - t)
  }
}
let pad = Pad(frame: NSRect(x: 0, y: 0, width: 800, height: 560))
let w = NSWindow(contentRect: pad.bounds, styleMask: [.titled], backing: .buffered, defer: false)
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
Task { @MainActor in
  app.activate(ignoringOtherApps: true)
  if pen { reports() } else { uploads() }
  link.add(to: .main, forMode: .common)
  for s in NSScreen.screens.sorted(by: {
    $0.localizedName.lowercased().contains("wacom")
      && !$1.localizedName.lowercased().contains("wacom")
  }) {
    let name = s.localizedName
    w.setFrameOrigin(.init(x: s.frame.midX - 400, y: s.frame.midY - 280))
    w.makeKeyAndOrderFront(nil)
    m.contentsScale = s.backingScaleFactor
    m.drawableSize = pad.convertToBacking(pad.bounds).size
    pad.phase = name + " idle"
    w.title = name + " • Get ready"
    await delay(pen ? 6 : 2)
    if !pen {
      do { try await inspect(s) } catch { logRow("error", error) }
      continue
    }
    for i in 0..<8 {
      NSEvent.isMouseCoalescingEnabled = i < 4
      m.maximumDrawableCount = 2 + i % 2
      m.displaySyncEnabled = (i % 2 + i / 4) % 2 == 0
      m.presentsWithTransaction = i % 4 >= 2
      pad.phase = "\(name) #\(i)"
      let action = [
        "Slow circles", "Fast zigzags", "Vary pressure and tilt in place", "Erase with reverse end",
        "Slow circles", "Fast zigzags", "Slow circles", "Fast zigzags",
      ][i]
      w.title = "\(name) • \(i+1)/8 • \(action) • 8 seconds"
      logRow(
        "start", pad.phase, now(), NSEvent.isMouseCoalescingEnabled, m.maximumDrawableCount,
        m.displaySyncEnabled, m.presentsWithTransaction)
      await delay(8)
    }
  }
  link.invalidate()
  await delay(0.3)
  logRow("end", now())
  app.terminate(nil)
}
app.run()
