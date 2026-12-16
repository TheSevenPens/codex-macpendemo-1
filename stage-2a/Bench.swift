import Cocoa
import Core
import MacShell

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
@MainActor final class Bench {
  let studio: Studio
  var canvas: Canvas { studio.surface }
  var win: NSWindow { studio.shell.window }
  var frames = [Frame](), start = 0.0, work = 0.0, period = 0.0, blur = 0
  var revision: Int { studio.doc.revision }
  var brush: String { studio.model.brush.tip.rawValue }
  var size: P { canvas.center * 2 }
  init(_ studio: Studio) {
    self.studio = studio
    canvas.bench = self
    NotificationCenter.default.addObserver(
      forName: NSWindow.didResignKeyNotification, object: win, queue: .main
    ) { [weak self] _ in MainActor.assumeIsolated { self?.blur += 1 } }
  }
  func frame(_ t: Double, _ cost: Double) {
    if start > 0 { frames.append(Frame(start: start, ms: (t - start) * 1000, work: work * 1000)) }
    start = t
    work = cost
  }
  func measure() async {
    let args = CommandLine.arguments
    let i = args.firstIndex(of: "--measure")!
    let item = workloads.first { $0["id"] as! String == args[i + 1] }!
    let trialNumber = Int(args[i + 2])!
    win.title = "Automated replay · " + args[i + 1] + " · Trial " + String(trialNumber)
    await next(10)
    period = Double(args[i + 3])!
    if period == 0 {
      await next(90)
      period = frames.suffix(90).map { $0.ms }.sorted()[45]
    }
    let data = await trial(item, trialNumber)
    let screen = win.screen!
    let device = canvas.display.gpu
    let setup: JSON = [
      "display": screen.localizedName,
      "os": ["name": "macOS", "version": ProcessInfo.processInfo.operatingSystemVersionString],
      "framework": [
        "name": "AppKit", "version": String(describing: NSAppKitVersion.current), "headless": false,
      ]
        as JSON,
      "graphics": ["backend": "Metal", "vendor": device.name, "driver": "not reported separately"],
      "gpuKind": "integrated",
      "refresh": [
        "hz": 1000 / period, "periodMs": period, "source": "median 90 idle view link callbacks",
      ] as JSON, "displayScale": screen.backingScaleFactor,
      "window": ["width": 1240, "height": 800],
      "power": "not reported", "buildType": "Release", "inputPath": "Canvas.send, in-process",
      "presentation": "callback starts, not scanout. Metal 3 sync on transaction off",
    ]

    let report: JSON = ["setup": setup, "trial": data]
    try! JSONSerialization.data(withJSONObject: report).write(
      to: URL(fileURLWithPath: args[i + 4]), options: .atomic)
    exit(0)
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
    let cancel = canvas.cancels
    let t = now()
    let base = canvas.incoming
    let focused = win.isKeyWindow && win.isVisible
    var n = 0
    for s in samples {
      if t + s.time > now() { await waitUntil(t + s.time) }
      canvas.send(n == 0 ? .down : .move, s)
      n += 1

      if now() >= deadline { break }
    }
    let ended = revision == rev
    let active =
      canvas.cancels == cancel && canvas.incoming - base == n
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

    var hits = [JSON]()
    var hovers = [JSON]()
    var fail = [String]()
    if let switchTo {
      let t = now()
      studio.setValue("brush.current", switchTo, .end)
      studio.shell.refresh()
      work += now() - t
    }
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
      "label": label, "warmUp": warm, "brush": brush, "size": studio.model.brush.size,
      "seconds": now() - ts,
      "frames": part.count, "intervals": stats(part.map { $0.ms }),
      "late": ["count": late.count, "frames": late] as JSON, "appWork": workStats, "strokes": hits,
      "hovers": hovers, "passed": fail.isEmpty, "failures": fail,

    ]
    if switchTo != nil { j["firstIntervals"] = part.prefix(15).map { $0.ms } }
    return j
  }
  func trial(_ item: JSON, _ number: Int) async -> JSON {
    if depth { studio.buildDepthScene(studio.doc) }
    let before = memory()
    let id = item["id"] as! String
    if let z = item["zoom"] as? Double {
      studio.setValue("view.zoom", String(z), .end)
    } else {
      studio.run("view.fit")
    }
    if item["size"] as? String == "max" { studio.setValue("size", "300", .end) }
    studio.shell.refresh()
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
    } else if item["brush"] as? String == "each" {
      parts.append(await segment(id, strokes))
      for name in brushes
        ? ["Airbrush", "Pencil", "Smudge", "Blender", "Eraser"]
        : painting ? ["Airbrush", "Pencil", "Eraser"] : ["Eraser"]
      {
        studio.setValue("brush.current", name, .end)
        studio.setValue("size", "300", .end)
        studio.shell.refresh()
        await next(3)
        parts.append(await segment(id, strokes))
      }
    } else if id == "afterSwitch" {
      for name in [painting ? "Airbrush" : "Eraser", "Round"] {
        parts.append(await segment(id, strokes, switchTo: name))
      }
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
