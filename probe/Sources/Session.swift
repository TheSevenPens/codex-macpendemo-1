import Cocoa

private let yellow = NSColor(srgbRed: 1, green: 0.84, blue: 0.14, alpha: 1)
private let mint = NSColor(srgbRed: 0.21, green: 0.86, blue: 0.78, alpha: 1)
private let navy = NSColor(srgbRed: 0.055, green: 0.087, blue: 0.15, alpha: 1)
private let muted = NSColor(srgbRed: 0.79, green: 0.84, blue: 0.91, alpha: 1)
private func colorPanelView(_ rect: NSRect, _ color: NSColor) -> NSView {
  let v = NSView(frame: rect)
  v.wantsLayer = true
  v.layer!.backgroundColor = color.cgColor
  return v
}
private func label(_ y: CGFloat, _ size: CGFloat, _ color: NSColor, _ weight: NSFont.Weight = .bold)
  -> NSTextField
{
  let field = NSTextField(labelWithString: "")
  field.frame = NSRect(x: 15, y: y, width: 1090, height: ceil(size * 1.4))
  field.alignment = .center
  field.textColor = color
  field.font = .systemFont(ofSize: size, weight: weight)
  return field
}
private func button(_ text: String, _ rect: NSRect, _ primary: Bool) -> NSButton {
  let b = NSButton(title: text, target: nil, action: nil)
  b.frame = rect
  b.isBordered = false
  b.wantsLayer = true
  b.layer!.cornerRadius = 16
  b.layer!.backgroundColor = (primary ? yellow : muted).cgColor
  b.attributedTitle = NSAttributedString(
    string: text,
    attributes: [
      .foregroundColor: NSColor.black,
      .font: NSFont.systemFont(ofSize: rect.height * 0.40, weight: .heavy),
    ])
  return b
}
final class Session: NSObject, NSWindowDelegate {
  enum State { case welcome, calibrating, ready, holding, drawing, review, done }
  var state = State.welcome
  var listening: Bool { state != .welcome && state != .done }
  var running: Bool { state == .drawing }
  var measuring: Bool { running || state == .calibrating }
  var tool = NSEvent.PointingDeviceType.unknown
  let root = colorPanelView(NSRect(x: 0, y: 0, width: 1120, height: 724), navy)
  let heading = label(656, 39, .black, .heavy), detail = label(614, 26, .black, .semibold)
  let time = label(542, 40, .white, .heavy), feedback = label(67, 23, mint)
  let cue = label(0, 60, yellow, .heavy)
  let intro = label(440, 44, .white), descriptionLine = label(380, 26, muted, .medium),
    hint = label(110, 22, muted, .medium)
  let start = button("Start", NSRect(x: 310, y: 197, width: 500, height: 135), true)
  let skip = button("No eraser — Skip", NSRect(x: 355, y: 7, width: 410, height: 57), true)
  var skippedEraser = false
  let next = button("Next", NSRect(x: 575, y: 8, width: 260, height: 55), true)
  let again = button("Repeat", NSRect(x: 285, y: 8, width: 260, height: 55), false)
  let track = colorPanelView(NSRect(x: 40, y: 525, width: 1040, height: 13), .darkGray)
  let bar = colorPanelView(NSRect(x: 40, y: 525, width: 1040, height: 13), mint)
  // Supplied by the participant, independent of the device's proximity codes.
  let penModel = ProcessInfo.processInfo.environment["PEN_MODEL"]
  var screenName = "", round = 0, began = 0.0, count = 0, force: Float = 0, contact = false,
    attempt = 0
  var shape: Int { round == 2 ? 2 : round % 2 == 1 && round != 3 ? 1 : 0 }
  var endName: String { round == 3 ? "ERASER END" : "PEN TIP" }
  var action: String {
    shape == 2
      ? "Stay still. Vary pressure and tilt."
      : shape == 1
        ? "Trace the zigzag out and back."
        : round == 3 ? "Erase in slow circles." : "Draw slow circles."
  }
  func show() {
    guard
      let s = NSScreen.screens.first(where: {
        $0.localizedName.localizedCaseInsensitiveContains("DTH246")
          || $0.localizedName.localizedCaseInsensitiveContains("Cintiq")
      })
    else {
      NSLog("Cintiq unavailable. Session not started.")
      app.terminate(nil)
      return
    }
    screenName = s.localizedName
    w.title = (penModel ?? "Pen session") + "  •  " + screenName
    w.delegate = self
    w.isMovable = false
    w.setContentSize(NSSize(width: 1120, height: 724))
    w.contentView = root
    let area = s.visibleFrame
    w.setFrameOrigin(NSPoint(x: area.midX - w.frame.width / 2, y: area.midY - w.frame.height / 2))
    pad.frame = NSRect(x: 0, y: 105, width: 1120, height: 408)
    let ribbon = colorPanelView(NSRect(x: 0, y: 604, width: 1120, height: 120), yellow)
    for v in [
      skyBackground(), ribbon, pad, cue, heading, detail, time, track, bar, feedback, intro,
      descriptionLine, hint, start,
      next, again, skip,
    ] as [NSView] { root.addSubview(v) }
    for b in [start, next, again, skip] { b.target = self }
    skip.isHidden = true
    skip.action = #selector(skipEraser)
    start.action = #selector(begin)
    next.action = #selector(advance)
    again.action = #selector(repeatRound)
    cue.isHidden = true
    cue.wantsLayer = true
    cue.layer!.backgroundColor =
      NSColor(srgbRed: 0.06, green: 0.02, blue: 0.14, alpha: 0.92).cgColor
    cue.layer!.cornerRadius = 22
    welcome()
    w.makeKeyAndOrderFront(nil)
    m.contentsScale = s.backingScaleFactor
    m.drawableSize = CGSize(width: 1120 * s.backingScaleFactor, height: 408 * s.backingScaleFactor)
    precondition(w.screen == s)
    if !checking, let path = ProcessInfo.processInfo.environment["PEN_RESUME"] {
      resumeAtEraser(path)
    } else {
      NSLog("Ready on %@ • waiting for Start", screenName)
    }
    if checking {
      Task { @MainActor in
        selfTest()
        state = .ready
        round = 1
        prepare()
        let testContact = now()
        beginHold(testContact)
        pad.last = 0
        link.add(to: .main, forMode: .common)
        await delay(3.35)
        precondition(running && began >= testContact + 3 && cue.stringValue == "GO")
        precondition(pad.last > began && pad.metal.drawableSize.width == 1120)
        link.invalidate()
        NSLog("Verified display link and surface size")
        app.terminate(nil)
      }
    }
  }
  func windowWillClose(_ notification: Notification) { app.terminate(nil) }
  func windowDidResignKey(_ notification: Notification) {
    cancelHold()
    if running { review(interrupted: true) }
  }
  func windowDidChangeScreen(_ notification: Notification) {
    if let screen = w.screen, !screenName.isEmpty, screen.localizedName != screenName {
      app.terminate(nil)
    }
  }
  func welcome() {
    heading.stringValue = "Tap Start when you’re ready"
    detail.stringValue = "Use the pen tip on this Cintiq. You can pause between exercises."
    if let penModel { detail.stringValue = "Use the \(penModel) on this Cintiq." }
    intro.stringValue = "8 exercises  •  8 seconds each"
    descriptionLine.stringValue = "Follow the yellow target along the solid turquoise path."
    hint.stringValue =
      "Hold the target through 3 · 2 · 1. Begin on GO. Repeat any exercise if needed."
    for v in [time, track, bar, feedback, pad, next, again] as [NSView] { v.isHidden = true }
  }
  @objc func begin() {
    guard state == .welcome else { return }
    file = openLog()
    if !checking { NSLog("Saving to %@", out) }
    logRow("protocol", "Cintiq guided v2", "hold 3s", "zigzag cycle 8s")
    if let penModel { logRow("pen", penModel, "participant identified") }
    if !checking { reports() }
    for v in [intro, descriptionLine, hint, start] as [NSView] { v.isHidden = true }
    for v in [time, track, bar, feedback, pad] as [NSView] { v.isHidden = false }
    state = .calibrating
    began = now()
    pad.phase = screenName + " idle"
    pad.last = began
    heading.stringValue = "Lift the pen tip off the screen"
    detail.stringValue = "Keep the pen up while we check the display."
    feedback.stringValue = "The first exercise will wait for you."
    pad.guide = SIMD4(560, 54, 0, Float(m.contentsScale))
    if !checking { link.add(to: .main, forMode: .common) }
  }
  // Resume only at the optional eraser boundary, retaining the original file.
  func resumeAtEraser(_ path: String) {
    let data = try! Data(contentsOf: URL(fileURLWithPath: path))
    let lines = String(decoding: data, as: UTF8.self).split(separator: "\n").map {
      $0.components(separatedBy: "\t")
    }
    guard let penModel, lines.contains(where: { $0.prefix(2) == ["pen", penModel] }),
      lines.first?.prefix(2) == ["protocol", "Cintiq guided v2"],
      !lines.contains(where: { ["end", "skipRound"].contains($0[0]) }),
      data.last == 10
    else { preconditionFailure("Not a matching partial session") }
    let accepted = lines.filter { $0[0] == "accept" }.map { $0[1] }
    let measured = lines.filter { $0[0] == "start" && accepted.contains($0[7]) }
    precondition(
      accepted.count == 3
        && measured.map { $0[1] } == (0..<3).map { screenName + " #" + String($0) })
    attempt = lines.filter { $0[0] == "hold" }.compactMap { Int($0[3]) }.max()!
    file = openLog()
    file?.write(data)
    logRow("resume", screenName, now(), "before eraser")
    if !checking { reports() }
    for v in [intro, descriptionLine, hint, start] as [NSView] { v.isHidden = true }
    for v in [time, track, bar, feedback, pad] as [NSView] { v.isHidden = false }
    round = 3
    prepare()
    pad.last = now()
    if !checking { link.add(to: .main, forMode: .common) }
    NSLog("Resumed after three accepted exercises on %@ • saving to %@", screenName, out)
  }
  @objc func skipEraser() {
    guard round == 3 && state == .ready else { return }
    logRow("skipRound", screenName + " #3", now(), "No eraser", attempt)
    skippedEraser = true
    round = 4
    prepare()
  }
  func prepare() {
    state = .ready
    cue.isHidden = true
    attempt += 1
    NSEvent.isMouseCoalescingEnabled = round < 4
    m.maximumDrawableCount = 2 + round % 2
    m.displaySyncEnabled = (round % 2 + round / 4) % 2 == 0
    m.presentsWithTransaction = round % 4 >= 2
    pad.phase = screenName + " ready"
    pad.point = SIMD2(-100, -100)
    pad.samples.removeAll()
    count = 0
    force = 0
    contact = false
    next.isHidden = true
    again.isHidden = true
    heading.stringValue = "\(round+1)/8   •   \(endName)   •   Touch the yellow target"
    detail.stringValue =
      (round == 3 ? "Turn the pen over. " : round == 4 ? "Switch back to the tip. " : "") + action
    time.stringValue = "Ready  •  8 seconds"
    bar.frame.size.width = 1040
    feedback.stringValue = "Touch and hold the yellow target. Wait for 3 · 2 · 1 · GO."
    skip.isHidden = round != 3
    if round == 3 {
      heading.stringValue = "4/8   •   Does your pen have an eraser?"
      detail.stringValue = "If yes, turn it over and hold the yellow target. If no, tap Skip below."
      feedback.stringValue = "Eraser exercise   •   Trace slow circles, or skip if unavailable."
    } else if round == 4 && skippedEraser {
      detail.stringValue = "Eraser skipped. " + action
    }
    position(0)
  }
  func position(_ elapsed: Double) {
    var x = 560.0
    var y = 204.0
    if shape == 0 {
      let a = elapsed * Double.pi * 0.5
      x += 150 * sin(a)
      y -= 150 * cos(a)
    } else if shape == 1 {
      // Six segments in four seconds, then four seconds to return.
      let u = 1.5 * elapsed.truncatingRemainder(dividingBy: 8)
      let v = min(u, 12 - u)
      x = 170 + 130 * v
      y = 94 + 220 * abs(v.truncatingRemainder(dividingBy: 2) - 1)
    } else {
      x = 10 + 10 * sin(elapsed * Double.pi)
    }
    pad.guide = SIMD4(Float(x), Float(y), Float(shape), Float(m.contentsScale))
  }
  func beginHold(_ t: Double) {
    skip.isHidden = true
    state = .holding
    began = t
    contact = true
    heading.stringValue = "\(round+1)/8   •   \(endName)   •   Hold still"
    detail.stringValue = "Keep touching the target. Begin on GO."
    feedback.stringValue = action
    cue.frame = NSRect(
      x: shape == 1 ? 12 : shape == 2 ? 305 : 490, y: shape == 1 ? 254 : 267, width: 140, height: 85
    )
    cue.textColor = yellow
    cue.stringValue = "3"
    cue.isHidden = false
    time.stringValue = "Get ready   •   3"
    bar.frame.size.width = 0
    logRow("hold", pad.phase, t, attempt)
  }
  func cancelHold() {
    guard state == .holding else { return }
    skip.isHidden = round != 3
    state = .ready
    cue.isHidden = true
    contact = false
    heading.stringValue = "\(round+1)/8   •   \(endName)   •   Touch the yellow target"
    detail.stringValue = action
    feedback.stringValue = "Lift, then hold the target again for the full countdown."
    time.stringValue = "Ready  •  8 seconds"
    bar.frame.size.width = 1040
  }
  func event(_ e: NSEvent, _ p: NSPoint, _ tablet: Bool, _ t: Double) {
    if state == .holding {
      let x = shape == 2 ? 560 : Double(pad.guide.x)
      if e.type == .leftMouseUp
        || (tablet
          && (e.type == .mouseMoved || e.pressure <= 0
            || hypot(p.x - x, p.y - Double(pad.guide.y)) > 65))
      {
        cancelHold()
      }
      return
    }
    guard state == .ready || running else { return }
    if state == .ready {
      guard e.type == .leftMouseDown || (e.type == .tabletPoint && e.pressure > 0) else { return }
      guard tablet else {
        feedback.stringValue = "Waiting for tablet input. Use the Cintiq pen."
        return
      }
      if tool != .unknown && (tool == .eraser) != (round == 3) {
        feedback.stringValue =
          "Use the \(endName.lowercased()). Lift away, turn the pen over and try again."
        return
      }
      let x = shape == 2 ? 560 : Double(pad.guide.x)
      guard hypot(p.x - x, p.y - Double(pad.guide.y)) < 65 else {
        feedback.stringValue = "Lift and touch the yellow target to start."
        return
      }
      force = e.pressure
      beginHold(t)
      return
    }
    if tablet && e.type != .mouseMoved {
      count += 1
      force = e.pressure
      contact = e.type != .leftMouseUp && force > 0
    }
    if e.type == .leftMouseUp { contact = false }
  }
  func startRound(_ t: Double) {
    began = t
    state = .drawing
    pad.phase = screenName + " #\(round)"
    cue.stringValue = "GO"
    cue.textColor = mint
    time.stringValue = "GO   •   8 seconds"
    bar.frame.size.width = 1040
    heading.stringValue = "\(round+1)/8   •   \(endName)   •   Keep touching"
    detail.stringValue =
      action + (shape == 2 ? " Press harder as the yellow dot grows." : " Follow the yellow dot.")
    logRow(
      "start", pad.phase, t, NSEvent.isMouseCoalescingEnabled, m.maximumDrawableCount,
      m.displaySyncEnabled, m.presentsWithTransaction, attempt)
  }
  @discardableResult func update(_ t: Double) -> Bool {
    let elapsed = t - began
    switch state {
    case .calibrating:
      if elapsed >= 2 {
        prepare()
      } else {
        time.stringValue = "Getting ready   \(Int(ceil(2-elapsed)))"
        bar.frame.size.width = 1040 * (1 - elapsed / 2)
      }
    case .holding:
      if elapsed >= 3 {
        startRound(t)
      } else {
        let digit = String(Int(ceil(3 - elapsed)))
        if cue.stringValue != digit {
          cue.stringValue = digit
          time.stringValue = "Get ready   •   " + digit
        }
        bar.frame.size.width = 1040 * elapsed / 3
      }
    case .drawing:
      if elapsed >= 8 {
        review(interrupted: false)
        return false
      }
      position(elapsed)
      let left = Int(ceil(8 - elapsed))
      if elapsed >= 0.72 {
        cue.isHidden = true
        time.stringValue = left == 1 ? "1 second left" : "\(left) seconds left"
      }
      bar.frame.size.width = 1040 * (1 - elapsed / 8)
      feedback.stringValue =
        contact
        ? "Contact detected   •   Pressure \(Int(force*100))%   •   \(count) samples"
        : "Touch the path again with the \(endName.lowercased())."
    case .ready: break
    default: return false
    }
    return true
  }
  func review(interrupted: Bool) {
    cue.isHidden = true
    state = .review
    logRow("stop", pad.phase, now(), attempt, interrupted)
    pad.phase = screenName + " pause"
    pad.samples.removeAll()
    heading.stringValue =
      interrupted
      ? "Paused   •   Repeat this exercise" : "Lift the pen   •   \(round+1) of 8 complete"
    detail.stringValue =
      interrupted
      ? "The window lost focus. Tap Repeat when ready."
      : "Tap Repeat to try again, or \(round==7 ? "Finish to save":"Next to continue")."
    time.stringValue = "\(count) tablet samples"
    bar.frame.size.width = 0
    feedback.stringValue =
      round == 3
      ? "Switch back to the pen tip to use the buttons." : "Take your time. The timer is stopped."
    again.isHidden = false
    next.isHidden = interrupted || count == 0
    if round == 7 {
      next.attributedTitle = NSAttributedString(
        string: "Finish",
        attributes: [.foregroundColor: NSColor.black, .font: NSFont.boldSystemFont(ofSize: 23)])
    }
  }
  @objc func repeatRound() {
    guard state == .review else { return }
    logRow("discard", attempt)
    prepare()
  }
  @objc func advance() {
    guard state == .review, !next.isHidden else { return }
    logRow("accept", attempt)
    if round < 7 {
      round += 1
      prepare()
      return
    }
    state = .done
    if checking { return }
    link.invalidate()
    IOHIDManagerUnscheduleFromRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    heading.stringValue = "Session saved   •   Thank you"
    detail.stringValue = "You’re done. Return to the chat and say “done”."
    for v in [again, next, pad, feedback, time, track, bar] as [NSView] { v.isHidden = true }
    intro.stringValue = skippedEraser ? "7 complete  •  Eraser skipped" : "All 8 exercises complete"
    intro.isHidden = false
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
      logRow("end", now())
      file?.synchronizeFile()
      file?.closeFile()
      file = nil
    }
  }
  func selfTest() {
    if let rep = root.bitmapImageRepForCachingDisplay(in: root.bounds) {
      root.cacheDisplay(in: root.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: ".cache/start.png"))
    }
    precondition(out != "probe/results/session.tsv" && !FileManager.default.fileExists(atPath: out))
    precondition(root.bounds.height == 724)
    precondition(state == .welcome && file == nil && !start.isHidden)
    begin()
    update(began + 2.1)
    precondition(state == .ready)
    beginHold(now())
    cancelHold()
    precondition(state == .ready && !measuring)
    startRound(now())
    review(interrupted: true)
    precondition(next.isHidden)
    repeatRound()
    for i in 0..<8 {
      precondition(round == i && !running)
      let hold = now()
      beginHold(hold)
      for second in 0..<3 {
        update(hold + Double(second) + 0.1)
        precondition(!measuring && cue.stringValue == String(3 - second) && count == 0)
      }
      update(hold + 3)
      precondition(running && began == hold + 3 && cue.stringValue == "GO")
      if shape == 1 {
        for (sec, x) in [(0.0, 170), (2, 560), (4, 950), (6, 560), (8, 170)] {
          position(sec)
          precondition(pad.guide.x == Float(x))
        }
      }
      count = 50
      for j in 0..<80 {
        update(began + Double(j) / 10)
        precondition(
          detail.intrinsicContentSize.width < 1090 && heading.intrinsicContentSize.width < 1090)
      }
      update(began + 8.01)
      precondition(state == .review)
      advance()
    }
    precondition(state == .done)
    if let path = ProcessInfo.processInfo.environment["PEN_RESUME"] {
      resumeAtEraser(path)
      precondition(round == 3 && !skip.isHidden && attempt == 4)
      beginHold(now())
      precondition(skip.isHidden)
      cancelHold()
      precondition(!skip.isHidden)
      skipEraser()
      precondition(round == 4 && attempt == 5 && skippedEraser && skip.isHidden)
      skipEraser()
      precondition(round == 4)
      NSLog("Verified resume, cancelled hold and optional eraser skip")
    }
    NSLog("Passed all guided states")
  }
}
