import Cocoa
import Core

let app = NSApplication.shared
func checkPath() {
  let c = Canvas(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
  let w = NSWindow(contentRect: c.bounds, styleMask: .borderless, backing: .buffered, defer: false)
  w.contentView = c
  c.input.view = ViewMap(0.25, .pi / 2, true, P(1000, 1100))
  let e = NSEvent.mouseEvent(
    with: .leftMouseDown, location: .init(x: 100, y: 110), modifierFlags: [], timestamp: 1,
    windowNumber: w.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 0.5)!
  c.mouseDown(with: e)
  let a = c.input.stroke[0]
  c.cancel()
  let s = w.backingScaleFactor
  c.send(.down, Sample(P(100, 190) * s, 1, 0.5))
  NSLog(
    "mapped %@ %@ scale %f", String(describing: a.p), String(describing: c.input.stroke[0].p), s)
  precondition(c.input.stroke[0].p == a.p && a.twist == nil && c.incoming == 3)
  print("AppKit and replay mapped through Canvas.send")
}
if CommandLine.arguments.contains("--selftest") { checkPath() }
