import Cocoa
import Core

let limits = spec["limits"] as! JSON
let options = spec["replay"] as! JSON
let workloads = spec["workloads"] as! [JSON]
func now() -> Double { CACurrentMediaTime() }
func waitUntil(_ end: Double) async {
  let dt = end - now()
  if dt > 0 { try? await Task.sleep(for: .seconds(dt)) }
}
func stats(_ a: [Double]) -> JSON {
  guard !a.isEmpty else { return [:] }
  let b = a.sorted()
  func percentile(_ x: Double) -> Double { b[Int(ceil(x * Double(b.count))) - 1] }
  var j: JSON = ["median": percentile(0.5), "p95": percentile(0.95), "max": b.last!]
  if b.count >= 600 { j["p99"] = percentile(0.99) }
  return j
}
func memory() -> UInt64 {
  var r = rusage()
  getrusage(RUSAGE_SELF, &r)
  return UInt64(r.ru_maxrss)
}
struct Frame { let start: Double, ms: Double, work: Double }
@MainActor final class Bench: NSObject, NSWindowDelegate {
  let canvas = Canvas(frame: NSRect(x: 0, y: 0, width: 1000, height: 720))
  let win: NSWindow, renderer: Renderer, paper = Paper(), size: P
  var link: CADisplayLink!, frames = [Frame](), start = 0.0, work = 0.0, period = 0.0
  var fault = "", revision = 0, blur = 0, brush = "blue", busy = false
  var input: Input { canvas.input }
  init(_ screen: NSScreen) {
    let scale = screen.backingScaleFactor
    size = P(1000, 720) * Double(scale)
    renderer = Renderer(Int(size.x), Int(size.y))
    win = NSWindow(
      contentRect: canvas.bounds, styleMask: [.titled, .closable], backing: .buffered, defer: false)
    super.init()
    win.isReleasedWhenClosed = false
    win.delegate = self
    win.contentView = canvas
    win.acceptsMouseMovedEvents = true
    win.setFrameOrigin(.init(x: screen.visibleFrame.midX - 500, y: screen.visibleFrame.midY - 360))
    canvas.wantsLayer = true
    canvas.layer = renderer.layer
    NSApp.activate(ignoringOtherApps: true)
    win.makeKeyAndOrderFront(nil)
    win.makeFirstResponder(canvas)
    renderer.layer.contentsScale = scale
    renderer.layer.drawableSize = CGSize(width: size.x, height: size.y)
    input.onPoint = paper.draw
    input.finish = { [weak self] commit in
      guard let self else { return }
      self.paper.finish(commit)
      if commit { self.revision += self.fault == "none" ? 0 : self.fault == "twice" ? 2 : 1 }
    }
    fit()
    link = canvas.displayLink(target: self, selector: #selector(tick))
    link.add(to: .main, forMode: .common)
  }
  func windowDidResignKey(_ notification: Notification) {
    blur += 1
    canvas.cancel()
  }
  func windowWillClose(_ notification: Notification) {
    link.invalidate()
    if interactive { app.terminate(nil) }
  }
  func close() {
    link.invalidate()
    win.orderOut(nil)
    win.close()
  }
  func snapshot() -> JSON {
    [
      "revision": revision, "currentBrushId": brush, "brushes": ["blue", "red"],
      "settings": [["path": "brush.size", "max": 300]],
    ]
  }
  func setValue(_ path: String, _ value: Any) {
    switch path {
    case "brush.current":
      brush = value as! String
      paper.ink = brush == "blue" ? 0xff21_5992 : 0xffb0_4032
    case "brush.size": paper.diameter = value as! Int
    case "view.zoom":
      let z = value as! Double
      input.view = ViewMap(z, 0, false, size / 2 - P(2000, 1500) * z)
      paper.dirty = Set(paper.tiles.indices)
    default: preconditionFailure()
    }
  }
  func fit() { setValue("view.zoom", min(size.x / 4000, size.y / 3000)) }
  @objc func tick() {
    let t = now()
    if start > 0 {
      frames.append(
        Frame(start: start, ms: (t - start) * 1000, work: (work + canvas.eventWork) * 1000))
    }
    start = t
    canvas.eventWork = 0
    renderer.render(paper, input.view)
    if fault == "inside" && frames.count % 20 == 0 { Thread.sleep(forTimeInterval: 0.04) }
    work = now() - t
    if fault == "outside" && frames.count % 20 == 0 { Thread.sleep(forTimeInterval: 0.04) }
  }
  func next(_ count: Int) async {
    let end = frames.count + count
    while frames.count < end { await waitUntil(now() + 0.003) }
  }
  func play(_ samples: [Sample], _ index: Int, _ deadline: Double) async -> JSON {
    var hover = samples[0]
    hover.buttons = 0
    hover.pressure = 0
    let when = now() + ((options["hoverBeforeMs"] as! Double) / 1000)
    var h = now()
    while h < when {
      canvas.send(.hover, hover)
      h += 1 / 120
      await waitUntil(min(when, h))
    }
    let rev = revision
    let lost = blur
    let cancel = input.cancels
    let t = now()
    let base = canvas.incoming
    let focused = win.isKeyWindow && win.isVisible
    var n = 0
    for s in samples {
      if t + s.time > now() { await waitUntil(t + s.time) }
      canvas.send(n == 0 ? .down : .move, s)
      n += 1
      if fault == "focus" && n == samples.count / 2 { win.resignKey() }
      if now() >= deadline { break }
    }
    let ended = revision == rev
    let active =
      input.cancels == cancel && input.stroke.count == n && canvas.incoming - base == n
      && (n == samples.count || now() >= deadline)
    let kept = focused && lost == blur && win.isKeyWindow && win.isVisible
    var up = samples[n - 1]
    up.buttons = 0
    up.pressure = 0
    let lift = now()
    canvas.send(.up, up)
    let timeout = lift + (limits["commitWaitMs"] as! Double) / 1000
    while revision == rev && now() < timeout { await waitUntil(now() + 0.005) }
    let timely = revision != rev
    await next(6)
    let step = revision - rev
    let cost = frames.first { $0.start >= lift }!.work
    var problems = [String]()
    if !active { problems.append("inactive") }
    if !kept { problems.append("lost focus, not a timing result") }
    if !ended { problems.append("early commit") }
    if !timely || step != 1 { problems.append("added \(step) history steps") }
    if cost >= limits["penUpMs"] as! Double { problems.append("pen up") }
    await waitUntil(lift + (options["gapMs"] as! Double) / 1000)
    return [
      "stroke": index, "readingsSent": n, "penUpMs": cost,
      "proof": ["active": active, "endedOnPenUp": ended, "revisionStep": step, "keptFocus": kept]
        as JSON, "problems": problems,
    ]
  }
  func segment(
    _ label: String, _ strokes: [[Sample]], warm: Bool = false, duration: Double = 0,
    hover: Bool = false, switchTo: String? = nil
  ) async -> JSON {
    let begin = frames.count
    let ts = now()
    let end = duration > 0 ? ts + duration : Double.infinity
    let countStart = renderer.counts.count
    var hits = [JSON]()
    var hovers = [JSON]()
    var fail = [String]()
    if let switchTo { setValue("brush.current", switchTo) }
    if hover {
      let before = revision
      while now() < end {
        let t = now()
        for var s in strokes[0] {
          await waitUntil(min(end, t + s.time))
          if now() >= end { break }
          s.pressure = 0
          s.buttons = 0
          canvas.send(.hover, s)
        }
      }
      hovers.append(["seconds": now() - ts, "revisionStep": revision - before])
      if before != revision { fail.append("hover committed") }
    } else {
      repeat {
        for stroke in strokes {
          let hit = await play(stroke, hits.count, end)
          hits.append(hit)
          fail += hit["problems"] as! [String]
        }
      } while duration > 0 && now() < end
    }
    let part = Array(frames.dropFirst(begin))
    var late = [JSON]()
    for f in part where f.ms > period * (limits["lateFrameFactor"] as! Double) {
      late.append([
        "at": (f.start - ts) * 1000, "ms": f.ms, "appWorkMs": f.work,
        "cause": f.work > period ? "app" : "below the app",
      ])
    }
    if !late.isEmpty { fail.append("late frames") }
    if part.isEmpty { fail.append("no frames") }
    let groups = Dictionary(grouping: part) { max(0, Int($0.start - ts)) }
    let means = groups.keys.sorted().map { k in
      groups[k]!.reduce(0) { $0 + $1.work } / Double(groups[k]!.count)
    }
    if means.contains(where: { $0 > period }) { fail.append("second over budget") }
    var workStats = stats(part.map { $0.work })
    workStats["secondMeans"] = means
    workStats["reported"] = true
    var j: JSON = [
      "label": label, "warmUp": warm, "brush": brush, "size": paper.diameter, "seconds": now() - ts,
      "frames": part.count, "intervals": stats(part.map { $0.ms }),
      "late": ["count": late.count, "frames": late] as JSON, "appWork": workStats, "strokes": hits,
      "hovers": hovers, "passed": fail.isEmpty, "failures": fail,
      "tilesCopied": Array(renderer.counts.dropFirst(countStart)),
    ]
    if switchTo != nil { j["firstIntervals"] = part.prefix(15).map { $0.ms } }
    return j
  }
  func trial(_ item: JSON, _ number: Int) async -> JSON {
    let before = memory()
    let id = item["id"] as! String
    win.title = "Stage 0 • \(win.screen!.localizedName) • \(id) • \(number)"
    if let z = item["zoom"] as? Double { setValue("view.zoom", z) } else { fit() }
    let settings = snapshot()["settings"] as! [JSON]
    setValue("brush.size", item["size"] as? String == "max" ? settings[0]["max"] as! Int : 32)
    let strokes = recording(item["recording"] as! String, item["strokes"] as! [Int], size)
    let fast = recording("fast", [0], size)
    await next(4)
    if !win.isKeyWindow {
      NSApp.activate(ignoringOtherApps: true)
      win.makeKeyAndOrderFront(nil)
      await next(10)
    }
    var parts = [await segment("warm-up", fast, warm: true)]
    if let schedule = item["sustained"] as? [String: Int] {
      for i in 1...schedule["cycles"]! {
        parts.append(
          await segment("draw \(i)", strokes, duration: Double(schedule["drawSeconds"]!)))
        parts.append(
          await segment(
            "hover \(i)", strokes, duration: Double(schedule["hoverSeconds"]!), hover: true))
      }
    } else if id == "afterSwitch" {
      for color in ["red", "blue"] { parts.append(await segment(id, strokes, switchTo: color)) }
    } else {
      parts.append(
        await segment(id, Array(repeating: strokes, count: item["repeat"] as! Int).flatMap { $0 }))
    }
    let errors = parts.dropFirst().flatMap { $0["failures"] as! [String] }
    return [
      "trial": number, "passed": errors.isEmpty, "failures": errors, "revisionReported": true,
      "appWorkReported": true,
      "heap": ["before": before, "after": memory(), "scope": "process peak RSS bytes"] as JSON,
      "segments": parts,
    ]
  }
}
