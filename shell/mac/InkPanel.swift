import Cocoa

@MainActor final class InkPanel {
  unowned let s: Shell
  let fields = [
    Setting("Erase", "ink.erase", choices: ["Whole line", "To intersection", "Touched part"]),
    Setting("Scope", "ink.scope", choices: ["This layer", "With references", "All visible"]),
    Setting("Paths", "ink.paths", choices: ["Current", "All visible"]),
    Setting("Path color", "ink.color", choices: ["Cyan", "Magenta", "Orange", "Green"]),
  ]
  init(_ s: Shell) {
    self.s = s
    for field in fields {
      s.left.addSubview(field)
      let key = field.path
      field.send = { [weak s] value, phase in s?.set(key, String(value), phase) }
    }
  }
  func layout(_ y: inout CGFloat, _ open: Bool) {
    let state = s.current
    for (i, field) in fields.enumerated() {
      let show =
        i < 2
        ? state.values["ink.target"] == 1 && (i == 0 || state.values["ink.erase"] == 1)
        : state.values["ink.target"] == 1 && state.checked.contains("view.showVectorPaths")
      field.isHidden = !open || !show || !state.regionTool.isEmpty
      if field.isHidden { continue }
      field.show(state.values[field.path] ?? 0)
      s.left.place(field, pad, y, s.dockContent - 2 * pad, row)
      y += row
    }
  }
}
