import Cocoa

@MainActor final class SelectionPanel {
  unowned let shell: Shell
  let fields = [
    Setting(
      "Shape", "sel.shape", choices: ["Rectangle", "Ellipse", "Lasso", "Polygon", "Magic wand"]),
    Setting(
      "Sample", "sel.all",
      choices: editingMode
        ? ["Current layer", "All visible", "References"] : ["Current layer", "All visible"]),
    Setting("Tolerance", "sel.tolerance", 0, 255),
    Setting("Contiguous", "sel.connected", choices: ["No", "Yes"]),
    Setting("Close gaps", "sel.gap", 0, 16, "px"),
    Setting("Expand", "sel.expand", 0, 4, "px"),
    Setting("Anti-alias", "sel.aa", choices: ["Off", "On"]),
    Setting("Feather", "sel.feather", 0, 128, "px"),
    Setting("Adjust by", "sel.radius", 1, 128, "px"),
    Setting("Move X", "tr.x", -32000, 32000, "px"),
    Setting("Move Y", "tr.y", -32000, 32000, "px"),
    Setting("Width", "tr.w", 1, 1600, "%"),
    Setting("Height", "tr.h", 1, 1600, "%"),
    Setting("Proportions", "tr.lock", choices: ["Free", "Locked"]),
    Setting("Angle", "tr.angle", -360, 360, "°"),
    Setting("Filter", "tr.filter", choices: ["Auto", "Nearest", "Bilinear", "Bicubic"]),
  ]
  let note = NSTextField(wrappingLabelWithString: "")
  var modes = [Button](), actions = [Button]()
  init(_ s: Shell) {
    shell = s
    for f in fields {
      s.left.addSubview(f)
      let key = f.path
      f.send = { [weak s] n, phase in s?.set(key, String(n), phase) }
    }
    for (i, t) in ["New", "Add", "Subtract", "Intersect"].enumerated() {
      let b = Button(t) { [weak s] in s?.set("sel.mode", String(i), .end) }
      modes.append(b)
      s.left.addSubview(b)
    }
    for (t, id) in [
      ("Flip horizontal", "flipX"), ("Flip vertical", "flipY"), ("Apply", "apply"),
      ("Cancel", "cancel"),
    ] {
      let b = Button(t) { [weak s] in s?.run("transform." + id) }
      actions.append(b)
      s.left.addSubview(b)
    }
    note.font = .systemFont(ofSize: 12)
    s.left.addSubview(note)
  }
  func layout(_ y: inout CGFloat, _ open: Bool) {
    let state = shell.current
    let tool = state.regionTool
    let w = shell.dockContent - 2 * pad
    let select = tool == "tool.select"
    let fill = tool == "tool.fill"
    let move = tool == "tool.move"
    let wand = select && state.values["sel.shape"] == 4
    func buttons(_ list: [Button], _ visible: Bool) {
      for (i, b) in list.enumerated() {
        b.isHidden = !visible || !open
        if b.isHidden { continue }
        shell.style(b, select && state.values["sel.mode"] == Double(i))
        shell.left.place(b, pad + CGFloat(i % 2) * (w + gap) / 2, y, (w - gap) / 2, 28)
        if i % 2 == 1 { y += 32 }
      }
    }
    buttons(modes, select)
    for f in fields {
      let show: Bool
      switch f.path {
      case "sel.all", "sel.tolerance": show = wand || fill
      case "sel.connected": show = wand
      case "sel.gap", "sel.expand": show = fill
      case "sel.aa": show = select || fill
      default: show = f.path.hasPrefix("tr.") ? move : select
      }
      f.isHidden = !open || !show
      if !f.isHidden {
        f.show(state.values[f.path] ?? 0)
        shell.left.place(f, pad, y, w, row)
        y += row
      }
    }
    note.isHidden = !open || tool.isEmpty
    if !note.isHidden {
      note.stringValue = state.regionNote
      note.textColor = state.regionNote.contains("clip") ? .systemRed : .secondaryLabelColor
      shell.left.place(note, pad, y, w, 44)
      y += 48
    }
    buttons(actions, move)
  }
}
