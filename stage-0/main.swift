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
let interactive = CommandLine.arguments.count == 1
@MainActor func checkPixels() {
  let r = Renderer(512, 384)
  for view in [
    ViewMap(0.128), ViewMap(1, 0, false, P(-1744, -1308)), ViewMap(0.11, 0.53, true, P(350, 140)),
  ] {
    let d = Paper()
    let c = Canvas()
    c.input.onPoint = d.draw
    c.input.finish = d.finish
    c.input.view = view
    r.render(d, view, check: true)
    var comparisons = 0
    var maxTiles = 0
    for item in workloads {
      d.diameter = item["size"] as? String == "max" ? 300 : 32
      for stroke in recording(item["recording"] as! String, item["strokes"] as! [Int], P(512, 384))
      {
        d.ink = d.ink == 0xff21_5992 ? 0xffbb_4433 : 0xff21_5992
        for (i, s) in stroke.enumerated() {
          c.send(i == 0 ? .down : .move, s)
          if i % 32 == 31 || i == stroke.count - 1 {
            let count = d.dirty.count
            if count > 0 {
              r.render(d, view, check: true)
              precondition(r.counts.last == count)
              maxTiles = max(count, maxTiles)
            }
          }
        }
        c.send(.up, stroke.last!)
        let actual = r.pixels()
        r.render(d, view, full: true, check: true)
        precondition(
          actual == r.pixels() && actual.contains(0x92)
            || actual == r.pixels() && actual.contains(0x33))
        comparisons += 1
      }
    }
    precondition(maxTiles > 0 && maxTiles < 2961)
    print("pixel matches", comparisons, "max tiles", maxTiles)
  }
}
@MainActor func calibrate(_ screen: NSScreen) async -> Double {
  let b = Bench(screen)
  await b.next(6)
  await b.next(90)
  let period = stats(b.frames.suffix(90).map { $0.ms })["median"] as! Double
  b.close()
  return period
}
@MainActor func faults(_ screen: NSScreen) async {
  let period = await calibrate(screen)
  for fault in ["none", "twice", "inside", "outside", "focus"] {
    let b = Bench(screen)
    b.period = period
    await b.next(10)
    NSLog(
      "before fault active %d key %d visible %d", app.isActive, b.win.isKeyWindow, b.win.isVisible)
    precondition(b.win.isKeyWindow)
    let fast = recording("fast", [0], b.size)
    b.fault = fault
    let j = await b.segment(fault, fast)
    let late = (j["late"] as! JSON)["frames"] as! [JSON]
    let reasons = j["failures"] as! [String]
    let causes = late.map { $0["cause"] as! String }
    NSLog("fault %@ %@ %@", fault, reasons, causes)
    precondition(j["passed"] as! Bool == false)
    switch fault {
    case "none", "twice":
      precondition(reasons.contains("added \(fault=="none" ? 0:2) history steps"))
    case "focus": precondition(reasons.contains("lost focus, not a timing result"))
    default: precondition(causes.contains(fault == "inside" ? "app" : "below the app"))
    }
    b.close()
  }
}
func iso() -> String { ISO8601DateFormatter().string(from: Date()) }
@MainActor func gate(_ screen: NSScreen) async {
  let started = iso()
  let period = await calibrate(screen)
  let n = (spec["trials"] as! [String: Int])["gate"]!
  let path =
    "bench-results/0-" + screen.localizedName + "-"
    + started.replacingOccurrences(of: ":", with: "-") + ".json"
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
    ] as JSON, "displayScale": screen.backingScaleFactor, "window": ["width": 1000, "height": 720],
    "power": "not reported", "buildType": "Release", "inputPath": "Canvas.send, in-process",
    "presentation": "callback starts, not scanout. Metal 3 sync on transaction off",
  ]
  var results = [JSON]()
  for item in workloads {
    var trials = [JSON]()
    for i in 1...n {
      while NSWorkspace.shared.runningApplications.contains(where: {
        $0.executableURL?.lastPathComponent == "Probe"
      }) { await waitUntil(now() + 1) }
      let b = Bench(screen)
      b.period = period
      precondition(b.win.screen == screen)
      let t = await b.trial(item, i)
      trials.append(t)
      NSLog(
        "%@ %@ %d %@", screen.localizedName, item["id"] as! String, i, t["failures"] as! [String])
      b.close()
      var row = item.filter { ["id", "label", "recording"].contains($0.key) }
      row["trials"] = trials
      row["passed"] = trials.allSatisfy { $0["passed"] as! Bool }
      let rows = results + [row]
      let report: JSON = [
        "schema": "pen-bench-result/1", "tool": ["name": "Stage", "version": "1"],
        "benchmarkVersion": spec["version"]!, "recordingsVersion": spec["recordingsVersion"]!,
        "startedAt": started, "endedAt": iso(),
        "app": ["project": "codex-macpendemo-1", "stage": "0"], "trialsAsked": n, "setup": setup,
        "workloads": rows,
        "passed": rows.count == workloads.count && i == n
          && rows.allSatisfy { $0["passed"] as! Bool },
      ]
      try! JSONSerialization.data(withJSONObject: report, options: [.prettyPrinted, .sortedKeys])
        .write(to: URL(fileURLWithPath: path), options: .atomic)
      if i == n { results.append(row) }
    }
  }
}
@MainActor class Menu: NSObject {
  let b: Bench
  init(_ b: Bench) {
    self.b = b
    super.init()
    let popup = NSPopUpButton(frame: NSRect(x: 12, y: 12, width: 210, height: 30), pullsDown: true)
    popup.addItem(withTitle: "Replay recording")
    for w in workloads { popup.addItem(withTitle: w["id"] as! String) }
    popup.target = self
    popup.action = #selector(run(_:))
    b.canvas.addSubview(popup)
    title("Ready")
  }
  func title(_ msg: String) {
    let v = b.input.view
    b.win.title = "Zoom \(v.zoom) • angle 0 • mirror 0 • pan \(v.pan.x), \(v.pan.y) • " + msg
  }
  @objc func run(_ sender: NSPopUpButton) {
    let i = sender.indexOfSelectedItem - 1
    guard i >= 0, !b.busy else { return }
    b.busy = true
    Task {
      let t = await b.trial(workloads[i], 1)
      let last = (t["segments"] as! [JSON]).last!
      title(
        String(
          format: "p95 frame %.2f ms • work %.2f ms",
          (last["intervals"] as! JSON)["p95"] as! Double,
          (last["appWork"] as! JSON)["p95"] as! Double))
      b.busy = false
    }
  }
}
var menu: Menu?
app.setActivationPolicy(.regular)
Task { @MainActor in
  app.activate(ignoringOtherApps: true)
  NSEvent.isMouseCoalescingEnabled = false
  if interactive {
    let b = Bench(NSScreen.main!)
    menu = Menu(b)
    await b.next(95)
    b.period = stats(b.frames.suffix(90).map { $0.ms })["median"] as! Double
    return
  }
  if CommandLine.arguments.contains("--selftest") {
    checkPath()
    checkPixels()
    await faults(NSScreen.main!)
  } else if CommandLine.arguments.contains("--gate") {
    for s in NSScreen.screens { await gate(s) }
  }
  app.terminate(nil)
}
app.run()
