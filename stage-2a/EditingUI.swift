import Cocoa
import Core
import Documents
import MacShell

@MainActor final class EditingUI {
  unowned let host: Studio
  var doc: PaintDocument { host.doc }
  var r: RegionUI { host.regionUI }
  var tool: String { r.tool }
  var active: Bool { ["tool.shape", "tool.object", "tool.controlPoint"].contains(tool) }
  let targets = CAShapeLayer()
  var snap: SIMD2<Int>?
  let overlay = CAShapeLayer(), handles = CAShapeLayer()
  var settings: [String: Double] = [
    "ed.width": 1, "ed.size": 16, "ed.opacity": 100, "ed.tolerance": 2, "ed.include": 1,
  ]
  func option(_ name: String) -> Int { Int(settings["ed." + name] ?? 0) }
  var selected = Set<Int>(), ends = [SIMD2<Int>](), clipboard = [InkPath]()
  var lastLayer: UUID?, lastVersion: UUID?
  var trace = [P](), origin = P.zero, down = false, drag = false, beginEnd: SIMD2<Int>?
  var point: Int?, handle = 0
  var inserted: [InkPath]?
  var working: [InkPath]?, hover: Int?
  let tips: [PaintBrush.Tip] = [.round, .pencil, .airbrush]
  init(_ host: Studio) {
    self.host = host
    for l in [overlay, handles, targets] {
      host.surface.layer?.addSublayer(l)
      l.fillColor = nil
      l.lineWidth = 1.5
    }
    targets.strokeColor = NSColor.systemGreen.cgColor
    targets.fillColor = NSColor.systemGreen.withAlphaComponent(0.22).cgColor
    targets.lineWidth = 3
    overlay.strokeColor = NSColor.systemBlue.cgColor
    handles.strokeColor = NSColor.systemOrange.cgColor
    handles.fillColor = NSColor.white.cgColor
  }
  func reset() {
    interrupt()
    selected = []
    ends = []
    hover = nil
  }
  func interrupt() {
    if down {
      doc.stopEdit()
      r.down = false
    }
    inserted = nil
    working = nil
    point = nil
    trace = []
    down = false
    drag = false
    snap = nil
    beginEnd = nil
  }
  func choose(_ ids: Set<Int>) {
    selected = ids
    if let i = ids.min(), let lines = doc.visibleInk, lines.indices.contains(i) {
      let b = lines[i].brush
      settings["ed.brush"] = Double(tips.firstIndex(of: b.tip) ?? 0)
      settings["ed.size"] = b.size
      settings["ed.opacity"] = (b.opacity * 100).rounded()
    }
  }
  func commit(_ lines: [InkPath], _ ids: Set<Int>) {
    guard doc.vectorTarget, doc.paintBlock == nil, !doc.active else { return }
    doc.replaceInk(lines)
    lastVersion = doc.layers[doc.selected].version
    ends = []
    snap = nil
    hover = nil
    choose(ids)
  }
  func snapshot(_ s: inout Snapshot) {
    let l = doc.layers[doc.selected]
    if lastLayer != l.id || lastVersion != l.version {
      reset()
      lastLayer = l.id
      lastVersion = l.version
    }
    if !doc.vectorTarget {
      for t in ["tool.controlPoint", "tool.object"] {
        s.disabled[t] = "Choose a vector layer first."
      }
    }
    s.values.merge(settings) { _, new in new }
    s.values["ed.count"] = Double(selected.count)
    s.values["ed.ends"] = Double(ends.count)
    s.values["ed.clip"] = clipboard.isEmpty || !doc.vectorTarget || doc.paintBlock != nil ? 0 : 1
    if !active { return }
    switch tool {
    case "tool.shape":
      s.regionNote =
        option("shape") == 1
        ? "Tap corners. Double-click or choose Finish polyline."
        : "Drag to draw. Shift constrains and Option draws from the center."
    case "tool.object":
      if let reason = doc.paintBlock {
        s.regionNote = reason
        for key in ["edit.paste", "edit.cut", "edit.clear"] { s.disabled[key] = reason }
        return
      }
      if !clipboard.isEmpty { s.disabled["edit.paste"] = nil }
      if !selected.isEmpty {
        s.disabled["edit.cut"] = nil
        s.disabled["edit.clear"] = nil
      }
      if let i = selected.min(), let paths = l.ink, paths.indices.contains(i) {
        s.regionNote =
          "\(selected.count) selected · " + hexString(paths[i].color)
          + "\nDrag to move. Transform scales or rotates."
      } else {
        s.regionNote = "Tap a center line or drag around strokes. Shift adds to the selection."
      }
    default:
      s.regionNote =
        [
          "Drag to reshape. To join strokes, choose Drag to connect or Tap two ends.",
          "Tap the point to remove.",
          "Tap an anchor to switch between a corner and a smooth curve.",
          "Drag an anchor up to thicken or down to thin.",
          "\(ends.count) of 2 ends selected. Tap each end, then choose Connect selected ends.",
          "Start on an orange dot. Drag to another end and lift when the green ring appears.",
        ][option("action")]
    }
  }
  func run(_ id: String) -> Bool {
    if doc.floating != nil { return false }
    if ["tool.shape", "tool.object", "tool.controlPoint"].contains(id) {
      reset()
      r.reset()
      r.tool = id
      host.dropper = false
      if host.model.brush.wet || host.model.erasing { host.model.choose("Round") }
      return true
    }
    if id.hasPrefix("tool.") || id == "edit.transform" { reset() }
    guard active else { return false }
    if id == "ed.finish" {
      finishShape()
      return true
    }
    guard doc.vectorTarget, let lines = doc.visibleInk else { return false }
    if doc.paintBlock != nil
      && [
        "ed.connect", "edit.cut", "edit.clear", "edit.paste", "ed.transform", "ed.color",
        "ed.simplify",
      ].contains(id)
    {
      return true
    }
    if id == "ed.connect" {
      connect()
      return true
    }
    if tool != "tool.object" { return false }
    switch id {
    case "ed.transform":
      if doc.startInkTransform(selected) {
        doc.floating?.scaleWidths = option("width") == 1
        r.reset()
        r.tool = "tool.move"
        r.loss = (0, 0)
      }
    case "edit.copy", "edit.cut", "edit.clear":
      guard !selected.isEmpty else { return true }
      if id != "edit.clear" { clipboard = selected.sorted().map { lines[$0] } }
      if id != "edit.copy" {
        commit(lines.indices.filter { !selected.contains($0) }.map { lines[$0] }, [])
      }
    case "edit.paste":
      guard !clipboard.isEmpty else { return true }
      commit(lines + clipboard, Set(lines.count..<lines.count + clipboard.count))
    case "ed.color", "ed.simplify":
      var next = lines
      for i in selected {
        if id == "ed.color" {
          next[i].color = host.model.color
        } else {
          next[i].simplify(Double(option("tolerance")))
        }
      }
      commit(next, selected)
    default: return false
    }
    return true
  }
  func set(_ key: String, _ value: Double, _ phase: MacShell.Phase) -> Bool {
    guard key.hasPrefix("ed.") else { return false }
    settings[key] = value
    if key == "ed.action" || key == "ed.shape" {
      ends = []
      snap = nil
      beginEnd = nil
      trace = []
    }
    if tool == "tool.object", phase == .end, ["ed.size", "ed.opacity", "ed.brush"].contains(key),
      !selected.isEmpty, var lines = doc.visibleInk
    {
      for i in selected {
        let old = lines[i]
        lines[i].restyle(
          key == "ed.brush" ? tips[Int(value)] : old.brush.tip,
          key == "ed.size" ? value : old.brush.size,
          key == "ed.opacity" ? value / 100 : old.brush.opacity, old.color)
      }
      commit(lines, selected)
    }
    host.surface.display.pending = true
    return true
  }
  func nearest(_ p: P, _ lines: [InkPath]) -> Int? {
    var index: Int?
    var best = 10 / doc.view.zoom
    for i in lines.indices {
      let dist = lines[i].nearest(p).distance
      if dist <= best {
        best = dist
        index = i
      }
    }
    return index
  }
  func endpoint(_ p: P, _ lines: [InkPath]) -> SIMD2<Int>? {
    var result: SIMD2<Int>?
    var best = 14 / doc.view.zoom
    for i in lines.indices where !lines[i].closed {
      for j in [0, 1] {
        let q = j == 0 ? lines[i].nodes[0].p : lines[i].nodes.last!.p
        let dist = length(p - q)
        if dist <= best {
          best = dist
          result = SIMD2(i, j)
        }
      }
    }
    return result
  }
  func position(_ e: SIMD2<Int>, _ paths: [InkPath]) -> P {
    let line = paths[e.x]
    return e.y == 0 ? line.nodes[0].p : line.nodes.last!.p
  }
  func connect() {
    if ends.count == 2, let lines = doc.visibleInk,
      let result = InkPath.connect(lines, ends[0], ends[1])
    {
      let closing = ends[0].x == ends[1].x
      commit(result, [])
      host.shell.message(closing ? "Stroke closed." : "Strokes connected.")
    }
  }
  func shapePoints(_ p: P, _ flags: NSEvent.ModifierFlags) -> [P] {
    var v = p - origin
    if flags.contains(.shift) {
      if option("shape") <= 1 {
        let theta = (atan2(v.y, v.x) * 4 / Double.pi).rounded() * Double.pi / 4
        v = P(cos(theta), sin(theta)) * length(v)
      } else {
        let side = max(abs(v.x), abs(v.y))
        v = P(v.x < 0 ? -side : side, v.y < 0 ? -side : side)
      }
    }
    return [flags.contains(.option) ? origin - v : origin, origin + v]
  }
  func finishShape() {
    if trace.count >= 2 { doc.shape(option("shape"), trace, host.model.brush, host.model.color) }
    trace = []
  }
  func input(_ screen: P, _ contact: Bool, _ flags: NSEvent.ModifierFlags, _ twice: Bool) {
    let p = doc.view.doc(screen)
    if !contact && !down {
      if tool == "tool.controlPoint" {
        if option("action") >= 4 {
          snap = endpoint(p, doc.visibleInk ?? [])
        } else {
          hover = nearest(p, doc.visibleInk ?? [])
        }
        draw()
      }
      return
    }
    if let reason = doc.paintBlock {
      if contact && !down { host.shell.message(reason) }
      interrupt()
      return
    }
    let first = contact && !down
    down = contact
    r.down = contact
    if first {
      origin = p
      drag = false
      point = nil
      handle = 0
    }
    defer {
      host.surface.display.pending = true
      if !contact { host.shell.refresh() }
    }
    if tool == "tool.shape" {
      if option("shape") == 1 {
        if first {
          if twice {
            finishShape()
          } else {
            if let last = trace.last {
              origin = last
              trace.append(shapePoints(p, flags)[1])
            } else {
              trace = [p]
            }
          }
        }
      } else {
        trace = shapePoints(p, flags)
        if !contact { finishShape() }
      }
      return
    }
    guard let paths = doc.visibleInk, doc.vectorTarget else {
      if first { host.shell.message("Choose a vector layer first.") }
      return
    }
    if tool == "tool.object" {
      if first {
        if let i = nearest(p, paths) {
          if flags.contains(.shift) {
            choose(selected.union([i]))
          } else if !selected.contains(i) {
            choose([i])
          }
          drag = true
        } else {
          trace = [p]
          if !flags.contains(.shift) { choose([]) }
        }
      }
      if drag {
        var lines = paths
        for i in selected { lines[i].translate(p - origin) }
        if contact {
          working = lines
          doc.previewEdit(lines)
        } else {
          doc.stopEdit()
          working = nil
          if length(p - origin) > 0.001 { commit(lines, selected) }
        }
      } else {
        if option("box") == 0 {
          trace = [origin, P(origin.x, p.y), p, P(p.x, origin.y), origin]
        } else {
          trace.append(p)
        }
        if !contact {
          let area = CGMutablePath()
          area.addLines(between: trace.map { CGPoint(x: $0.x, y: $0.y) })
          area.closeSubpath()
          let ids = paths.indices.filter { i in
            paths[i].flattened().allSatisfy { area.contains(CGPoint(x: $0.p.x, y: $0.p.y)) }
          }
          choose(selected.union(ids))
          trace = []
        }
      }
      return
    }
    let action = option("action")
    if action >= 4 {
      if first {
        beginEnd = endpoint(p, paths)
        snap = nil
        if beginEnd == nil { host.shell.message("Start on an orange endpoint.") }
        if action == 4, let end = beginEnd {
          if ends.contains(end) {
            ends.removeAll { $0 == end }
          } else {
            if ends.count == 2 { ends = [] }
            ends.append(end)
          }
        }
      }
      if action == 5, let beginEnd {
        let nearest = endpoint(p, paths)
        snap = nearest == beginEnd ? nil : nearest
        trace = [position(beginEnd, paths), snap.map { position($0, paths) } ?? p]
        if !contact {
          if let snap {
            ends = [beginEnd, snap]
            connect()
          } else {
            host.shell.message("No join. Lift over another endpoint when the ring turns green.")
          }
          trace = []
          self.beginEnd = nil
        }
      }
      return
    }
    if first {
      var best = 10 / doc.view.zoom
      var picked: Int?
      for i in paths.indices {
        for (j, n) in paths[i].nodes.enumerated() {
          for (k, q) in [(0, n.p), (-1, n.incoming), (1, n.outgoing)] {
            guard let q, k == 0 || (selected.contains(i) && action == 0) else { continue }
            let dist = length(p - q)
            if dist < best {
              best = dist
              picked = i
              point = j
              handle = k
            }
          }
        }
      }
      if let picked {
        choose([picked])
      } else if let i = nearest(p, paths) {
        choose([i])
        if action == 0 {
          var next = paths
          let t = paths[i].nearest(p).t
          point = next[i].insert(t)
          inserted = next
          working = next
        }
      } else {
        choose([])
      }
      return
    }
    var next = inserted ?? paths
    guard let i = selected.first, let j = point, next.indices.contains(i),
      next[i].nodes.indices.contains(j)
    else { return }
    let n = next[i].nodes[j]
    let base = (handle < 0 ? n.incoming : handle > 0 ? n.outgoing : nil) ?? n.p
    let target =
      action == 3 ? P(0, n.pressure + (origin.y - p.y) * doc.view.zoom / 80) : base + (p - origin)
    next[i].edit(j, action, target, handle)
    if contact {
      working = next
      doc.previewEdit(next)
    } else {
      doc.stopEdit()
      working = nil
      inserted = nil
      if next != paths { commit(next, [i]) }
      point = nil
    }
  }
}
extension EditingUI {
  func draw() {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    overlay.isHidden = !active
    handles.isHidden = !active
    targets.isHidden = !active
    guard active else { return }
    targets.frame = host.surface.bounds
    let rings = CGMutablePath()
    overlay.frame = host.surface.bounds
    handles.frame = host.surface.bounds
    let path = CGMutablePath()
    let dots = CGMutablePath()
    func pt(_ p: P) -> CGPoint {
      let q = doc.view.screen(p)
      return CGPoint(x: q.x, y: q.y)
    }
    func dot(_ p: P, _ radius: Double = 4) {
      let q = pt(p)
      dots.addEllipse(
        in: CGRect(x: q.x - radius, y: q.y - radius, width: 2 * radius, height: 2 * radius))
    }
    let lines = working ?? doc.visibleInk ?? []
    handles.fillColor =
      (tool == "tool.controlPoint" && option("action") >= 4 ? NSColor.systemOrange : NSColor.white)
      .cgColor
    if !trace.isEmpty {
      if tool == "tool.shape", trace.count == 2, option("shape") >= 2 {
        let a = trace[0]
        let b = trace[1]
        let rect = CGRect(
          x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        if option("shape") == 3 {
          path.addEllipse(in: rect, transform: r.matrix(doc.view.screen))
        } else {
          path.addRect(rect, transform: r.matrix(doc.view.screen))
        }
      } else {
        path.addLines(between: trace.map(pt))
      }
      dot(trace[0])
    }
    if tool == "tool.controlPoint" && option("action") >= 4 {
      for l in lines where !l.closed {
        dot(l.nodes[0].p, 6)
        dot(l.nodes.last!.p, 6)
      }
      var highlighted = Set(ends)
      if let snap { highlighted.insert(snap) }
      for e in highlighted where lines.indices.contains(e.x) {
        let q = pt(position(e, lines))
        rings.addEllipse(in: CGRect(x: q.x - 12, y: q.y - 12, width: 24, height: 24))
      }
    } else {
      var ids = selected
      if tool == "tool.controlPoint", let hover { ids.insert(hover) }
      for i in ids where lines.indices.contains(i) {
        let line = lines[i]
        path.move(to: pt(line.nodes[0].p))
        path.addLines(between: line.flattened().map { pt($0.p) })
        if tool == "tool.controlPoint" {
          for n in line.nodes {
            dot(n.p, 5)
            for h in [n.incoming, n.outgoing].compactMap({ $0 }) {
              path.move(to: pt(n.p))
              path.addLine(to: pt(h))
              dot(h, 3)
            }
          }
        }
      }
    }
    targets.path = rings
    overlay.path = path
    handles.path = dots
  }
}

extension EditingUI {
  func checks() {
    let d = PaintDocument(220, 160)
    host.model.add(d)
    host.shell.refresh()
    let command = host.shell.depthAction
    command("layer.newVector", nil)
    command("tool.shape", nil)
    command("ed.shape", "2")
    d.view = ViewMap()
    func gesture(_ a: P, _ b: P) {
      input(a, true, [], false)
      input(b, true, [], false)
      draw()
      input(b, false, [], false)
    }
    gesture(P(20, 20), P(120, 100))
    precondition(d.visibleInk?.first?.closed == true)
    command("tool.object", nil)
    gesture(P(70, 20), P(70, 20))
    precondition(selected == [0])
    command("ed.size", "8")
    precondition(d.visibleInk![0].brush.size == 8)
    command("edit.copy", nil)
    command("layer.toggleLock", nil)
    precondition(d.paintBlock != nil)
    let before = selected
    _ = run("edit.paste")
    precondition(selected == before && d.visibleInk!.count == 1)
    command("layer.toggleLock", nil)
    command("edit.paste", nil)
    precondition(d.visibleInk!.count == 2 && selected == [1])
    command("edit.clear", nil)
    gesture(P(70, 20), P(70, 20))
    command("ed.transform", nil)
    command("tr.x", "10")
    command("transform.apply", nil)
    precondition(d.visibleInk![0].nodes[0].p == P(30, 20))
    command("tool.controlPoint", nil)
    gesture(P(30, 20), P(35, 25))
    let rect = d.visibleInk![0]
    precondition(rect.nodes[0].p == P(35, 25) && rect.nodes.last!.p == rect.nodes[0].p)
    gesture(P(60, 100), P(60, 110))
    precondition(d.visibleInk![0].nodes.count == 6)
    command("edit.undo", nil)
    precondition(d.visibleInk![0] == rect)
    command("tool.shape", nil)
    command("ed.shape", "0")
    gesture(P(20, 130), P(60, 130))
    gesture(P(120, 130), P(180, 130))
    command("tool.controlPoint", nil)
    host.shell.checkJoinMode(drag: false)
    for p in [P(60, 130), P(120, 130)] { gesture(p, p) }
    command("ed.connect", nil)
    precondition(d.visibleInk!.count == 2 && d.visibleInk![1].nodes.count == 4)
    let joined = d.visibleInk!
    command("edit.undo", nil)
    host.shell.checkJoinMode(drag: true)
    gesture(P(60, 130), P(90, 130))
    precondition(d.visibleInk!.count == 3 && ends.isEmpty)
    input(P(60, 130), true, [], false)
    input(P(114, 133), true, [], false)
    draw()
    precondition(trace.last == P(120, 130) && targets.path?.isEmpty == false)
    input(P(114, 133), false, [], false)
    precondition(d.visibleInk == joined && snap == nil)
    let (copy, _) = try! ORAReader.read(ORAWriter().encode(d))
    precondition(copy.layers == d.layers)
    command("tool.brush", nil)
    host.model.removeTestDocument()
    host.shell.refresh()
    print(
      "Editing passed shape, selection, restyle, clipboard, transform, closed anchor drag, connect and reopen"
    )
  }
  func stress(_ lines: [InkPath]) {
    let d = PaintDocument()
    d.addVector()
    var group = Array(lines.prefix(500))
    d.replaceInk(group)
    let start = CACurrentMediaTime()
    for i in group.indices { group[i].restyle(.round, 14, 0.7, group[i].color) }
    d.replaceInk(group)
    print("500 strokes restyle ms", (CACurrentMediaTime() - start) * 1000)
    var points = [P]()
    for i in 0..<200 {
      let x = Double(i)
      points.append(P(50 + 18 * x, 1500 + 200 * sin(x / 10)))
    }
    let line = InkPath.shape(1, points, lines[0].brush, lines[0].color)!
    d.replaceInk([line])
    var times = [Double]()
    for i in 0..<120 {
      let t = CACurrentMediaTime()
      var next = line
      next.edit(100, 0, points[100] + P(0, Double(i)))
      d.previewEdit([next])
      times.append((CACurrentMediaTime() - t) * 1000)
    }
    d.stopEdit()
    times.sort()
    print("200 anchors CPU preview median ms", times[60], "p95 ms", times[114])
  }
}
