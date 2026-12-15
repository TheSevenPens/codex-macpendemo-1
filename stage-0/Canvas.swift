import Cocoa
import Core

class Canvas: NSView {
  override var isFlipped: Bool { true }
  let input = Input()
  var eraser = false
  var eventWork = 0.0
  var incoming = 0
  func send(_ phase: Phase, _ s: Sample) {
    let start = CACurrentMediaTime()
    defer { eventWork += CACurrentMediaTime() - start }
    if phase != .hover { incoming += 1 }
    input.receive(phase, s)
  }
  func cancel() { send(.cancel, Sample(.zero, 0, nil)) }
  override func cancelOperation(_ sender: Any?) { cancel() }
  override func tabletProximity(with event: NSEvent) {
    eraser = event.pointingDeviceType == .eraser
    if !event.isEnteringProximity { cancel() }
  }
  func live(_ e: NSEvent, _ phase: Phase) {
    let p = convert(e.locationInWindow, from: nil)
    let tablet = e.type == .tabletPoint || e.subtype == .tabletPoint
    let tilt = tablet ? P(e.tilt.x, e.tilt.y) * 90 : nil
    send(
      phase,
      Sample(
        P(p.x, p.y) * Double(window?.backingScaleFactor ?? 1), e.timestamp,
        tablet ? Double(e.pressure) : nil, tilt, nil,
        Int(NSEvent.pressedMouseButtons), tablet ? (eraser ? "eraser" : "pen") : "mouse", 0))
  }
  override func mouseDown(with e: NSEvent) { live(e, .down) }
  override func mouseDragged(with e: NSEvent) { live(e, .move) }
  override func mouseUp(with e: NSEvent) { live(e, .up) }
  override func tabletPoint(with e: NSEvent) { live(e, input.stroke.isEmpty ? .hover : .move) }
  override func mouseMoved(with e: NSEvent) { live(e, .hover) }
}
