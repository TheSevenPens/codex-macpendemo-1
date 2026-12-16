import Cocoa

@MainActor final class EditingPanel {
  let fields = [
    Setting("Select", "ed.box", choices: ["Rectangle", "Lasso"]),
    Setting("Brush", "ed.brush", choices: ["Round", "Pencil", "Airbrush"]),
    Setting("Size", "ed.size", 1, 300, "px"),
    Setting("Opacity", "ed.opacity", 1, 100, "%"),
    Setting("Tolerance", "ed.tolerance", 1, 30, "px"),
    Setting("Scale width", "ed.width", choices: ["No", "Yes"]),
    Setting(
      "Action", "ed.action",
      choices: ["Edit", "Delete point", "Switch corner", "Line width", "Select ends", "Connect"]),
    Setting("To paths", "ed.barrier", choices: ["Off", "On"]),
    Setting("Include path", "ed.include", choices: ["No", "Yes"]),
  ]
  var shapes = [Button]()
  let modes = [Button("Drag to connect") {}, Button("Tap two ends") {}]
  let note = NSTextField(wrappingLabelWithString: "")
  var buttons = [Button]()
  unowned let shell: Shell
  init(_ s: Shell) {
    shell = s
    s.left.addSubview(note)
    for (i, button) in modes.enumerated() {
      s.left.addSubview(button)
      button.click = { [weak s] in s?.set("ed.action", i == 0 ? "5" : "4", .end) }
    }
    for (i, name) in ["Line", "Polyline", "Rectangle", "Ellipse"].enumerated() {
      let button = Button("") { [weak s] in s?.set("ed.shape", String(i), .end) }
      button.toolTip = name
      button.setAccessibilityLabel(name)
      s.left.addSubview(button)
      shapes.append(button)
    }
    for field in fields {
      s.left.addSubview(field)
      let key = field.path
      field.send = { [weak s] v, phase in s?.set(key, String(v), phase) }
    }
    for (name, id) in [
      ("Finish polyline", "ed.finish"), ("Transform", "ed.transform"),
      ("Use foreground", "ed.color"), ("Simplify", "ed.simplify"), ("Delete", "edit.clear"),
      ("Copy", "edit.copy"), ("Paste", "edit.paste"), ("Connect selected ends", "ed.connect"),
    ] {
      let b = Button(name) { [weak s] in s?.run(id) }
      s.left.addSubview(b)
      buttons.append(b)
    }
  }
  func layout(_ y: inout CGFloat, _ open: Bool) {
    let state = shell.current
    let t = state.regionTool
    let w = shell.dockContent - 2 * pad
    let shape = t == "tool.shape"
    let object = t == "tool.object"
    let control = t == "tool.controlPoint"
    let fill = t == "tool.fill"
    let custom = shape || object || control
    for (i, button) in shapes.enumerated() {
      button.isHidden = !open || !shape
      guard !button.isHidden else { continue }
      let width = floor((w - 3 * gap) / 4)
      button.image = shell.icon("shape" + button.toolTip!)
      shell.style(button, Int(state.values["ed.shape"] ?? 0) == i)
      shell.left.place(button, pad + CGFloat(i) * (width + gap), y, width, 32)
    }
    if open && shape { y += 36 }
    for (i, f) in fields.enumerated() {
      let show = i < 6 ? object : i == 6 ? control : fill
      f.isHidden = !open || !show
      if f.isHidden { continue }
      f.show(state.values[f.path] ?? 0)
      shell.left.place(f, pad, y, w, row)
      y += row
    }
    let action = Int(state.values["ed.action"] ?? 0)
    for (i, button) in modes.enumerated() {
      button.isHidden = !open || !control
      if button.isHidden { continue }
      shell.style(button, action == (i == 0 ? 5 : 4))
      shell.left.place(button, pad, y, w, 28)
      y += 32
    }
    var x = 0
    for (i, b) in buttons.enumerated() {
      let show =
        i == 0 ? (shape && state.values["ed.shape"] == 1) : i == 7 ? control && action == 4 : object
      b.isHidden = !open || !show
      if b.isHidden { continue }
      b.isEnabled =
        i == 7
        ? state.values["ed.ends"] == 2
        : i == 6 ? state.values["ed.clip"] == 1 : i == 0 || (state.values["ed.count"] ?? 0) > 0
      shell.style(b, i == 1 || (i == 7 && b.isEnabled))
      let full = i == 0 || i == 7
      shell.left.place(b, pad + CGFloat(x) * (w + gap) / 2, y, full ? w : (w - gap) / 2, 28)
      if x == 1 || full {
        y += 32
        x = 0
      } else {
        x = 1
      }
    }
    note.isHidden = !open || !custom
    if !note.isHidden {
      note.stringValue = state.regionNote
      note.font = .systemFont(ofSize: 12)
      note.textColor = .secondaryLabelColor
      shell.left.place(note, pad, y, w, 62)
      y += 66
    }
  }
}
