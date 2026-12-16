import Cocoa
import Core

@MainActor final class DepthPanel: NSObject, NSMenuDelegate {
  unowned let shell: Shell
  let box = Box(), blend = NSMenu(), clip = Button("Clip") {}, group = Button("") {}
  let adjust = NSPopUpButton(), target = Button("") {}, sample = Button("") {}
  let settingsBox = Box()
  var sliders = [Setting](), kind: Adjustment.Kind?
  var badges = [Button](), percentages = [Button]()
  var masks = [Button](), collapsed = Set<UUID>()
  var hovering = false
  init(_ shell: Shell) { self.shell = shell }
  func install() {
    shell.right.addSubview(box)
    for (i, m) in Blend.allCases.enumerated() {
      if [1, 4, 8, 11, 13].contains(i) { blend.addItem(.separator()) }
      let item = blend.addItem(
        withTitle: m.rawValue, action: #selector(pick(_:)), keyEquivalent: "")
      item.target = self
    }
    blend.delegate = self
    let menu = NSMenu()
    menu.autoenablesItems = false
    for k in Adjustment.Kind.allCases {
      let item = menu.addItem(
        withTitle: k.rawValue, action: #selector(newAdjustment(_:)), keyEquivalent: "")
      item.target = self
    }
    shell.items["layer.newAdjustment"]?.submenu = menu
    adjust.pullsDown = true
    adjust.addItem(withTitle: "Adjustment…")
    for item in menu.items { adjust.menu?.addItem(item.copy() as! NSMenuItem) }
    clip.click = { [weak shell] in shell?.run("layer.clip") }
    group.click = { [weak shell] in shell?.run("layer.isolated") }
    sample.click = { [weak shell] in
      guard let shell else { return }
      shell.set("pick.layer", shell.current.layerOnly ? "0" : "1", .end)
    }
    target.click = { [weak shell] in
      guard let shell else { return }
      shell.set("layer.target", shell.current.onMask ? "layer" : "mask", .end)
    }
    target.toolTip = "Switch painting between the layer and its mask. Erasing a mask hides paint."
    sample.toolTip = "Switch the eyedropper between the composite and this layer."
    box.place(clip, 172, 0, 57, 24)
    box.place(adjust, 8, 0, 140, 26)
    box.place(group, 139, 0, 94, 24)
    box.place(target, 10, 28, 99, 24)
    box.place(sample, 111, 28, 120, 24)
    box.addSubview(settingsBox)
  }
  @objc func newAdjustment(_ sender: NSMenuItem) { shell.set("layer.adjust", sender.title, .end) }
  @objc func pick(_ item: NSMenuItem) {
    hovering = false
    shell.set("layer.blend", item.title, .end)
  }
  func openBlend(_ i: Int) {
    shell.set("layer.current", String(i), .end)
    guard shell.current.selected == i else { return }
    let n = shell.current.nodes[i]
    if n.group && !n.isolated {
      shell.message("Isolate the group to choose a blend mode.")
      return
    }
    guard n.adjustment == nil else { return }
    for item in blend.items { item.state = item.title == n.blend.rawValue ? .on : .off }
    if !shell.testing {
      blend.popUp(
        positioning: blend.item(withTitle: n.blend.rawValue),
        at: NSPoint(x: 0, y: badges[i].bounds.height), in: badges[i])
    }
  }
  func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
    guard menu === blend else { return }
    hovering = true
    shell.client.setValue("layer.blend", item?.title ?? "", .change)
  }
  func menuDidClose(_ menu: NSMenu) {
    if hovering {
      hovering = false
      shell.client.setValue("layer.blend", "", .end)
    }
  }
  func layout(_ open: Bool) -> CGFloat {
    box.isHidden = !open
    guard !shell.current.nodes.isEmpty, open else { return 0 }
    let n = shell.current.nodes[shell.current.selected]
    let base: CGFloat = n.group ? 84 : 56
    let height = base + row * CGFloat(n.adjustment?.values.count ?? 0)
    shell.right.place(box, 0, header + row, shell.rightWidth, height)
    box.place(settingsBox, 0, base, shell.rightWidth, height - base)
    let w = shell.rightWidth
    box.place(adjust, pad, 0, w - 2 * pad - 100, 26)
    box.place(clip, w - pad - 90, 0, 90, 24)
    box.place(group, pad, 56, w - 2 * pad, 24)
    box.place(sample, w - pad - 120, 28, 120, 24)
    for (i, v) in sliders.enumerated() {
      settingsBox.place(v, pad, Double(i) * row, w - 2 * pad, row)
    }
    return height
  }
  func refresh() {
    let s = shell
    let state = s.current
    let n = state.nodes[state.selected]
    clip.isEnabled = state.disabled["layer.clip"] == nil
    clip.toolTip = state.disabled["layer.clip"] ?? "Clip to layer below"
    group.isHidden = !n.group
    group.title = n.isolated ? "Isolated" : "Pass-through"
    sample.title = state.layerOnly ? "Pick layer" : "Pick composite"
    target.title = state.onMask ? "On mask" : "On layer"
    target.isEnabled = n.mask != nil
    for (button, on) in [
      (clip, n.clipped), (group, n.isolated), (sample, state.layerOnly), (target, state.onMask),
    ] {
      s.style(button, on)
      button.setAccessibilityLabel(button.title)
    }
    if kind != n.adjustment?.kind {
      for slider in sliders { slider.removeFromSuperview() }
      sliders = []
      kind = n.adjustment?.kind
      let ranges: [(String, Double, Double)] =
        kind == .hsl
        ? [("Hue", -180, 180), ("Saturation", -100, 100), ("Lightness", -100, 100)]
        : kind == .levels
          ? [
            ("In black", 0, 99), ("In white", 1, 100), ("Gamma ×100", 10, 400),
            ("Out black", 0, 100), ("Out white", 0, 100),
          ] : []
      for (i, desc) in ranges.enumerated() {
        let v = Setting(desc.0, "adj.\(i)", desc.1, desc.2)
        v.send = { [weak self] value, phase in self?.change(i, value, phase) }
        settingsBox.place(v, pad, Double(i) * row, shell.rightWidth - pad * 2, row)
        sliders.append(v)
      }
    }
    if let adj = n.adjustment {
      for (i, v) in sliders.enumerated() {
        v.name.textColor = s.color("textMuted")
        v.show((adj.kind == .hsl && i == 0 ? 1 : 100) * adj.values[i])
      }
    }
  }
  func change(_ i: Int, _ value: Double, _ phase: Phase) {
    guard phase != .begin, var a = shell.current.nodes[shell.current.selected].adjustment else {
      return
    }
    a.values[i] = value / (a.kind == .hsl && i == 0 ? 1 : 100)
    if a.kind == .levels {
      if i == 0 { a.values[0] = min(a.values[0], a.values[1] - 0.01) }
      if i == 1 { a.values[1] = max(a.values[1], a.values[0] + 0.01) }
    }
    shell.set("layer.settings", a.values.map { String($0) }.joined(separator: ","), phase)
  }
  func visibleRows() -> [Int] {
    var hidden = Set<UUID>()
    var indices = [Int]()
    for (i, node) in shell.current.nodes.enumerated().reversed() {
      if let p = node.parent, hidden.contains(p) {
        hidden.insert(node.id)
        continue
      }
      indices.append(i)
      if collapsed.contains(node.id) { hidden.insert(node.id) }
    }
    return indices
  }
  func rowDetails(_ i: Int, _ y: Double, _ alpha: Button, _ thumb: Button) {
    let s = shell
    let n = s.current.nodes[i]
    if masks.count == i {
      let badge = Button("") { [weak self] in self?.openBlend(i) }
      let percentage = Button("") { [weak s] in
        guard let s else { return }
        s.set("layer.current", String(i), .end)
        if s.current.selected == i { s.opacity.field.selectText(nil) }
      }
      badges.append(badge)
      percentages.append(percentage)
      percentage.toolTip = "Edit layer opacity"
      percentage.setAccessibilityLabel(percentage.toolTip)

      let m = Button("") { [weak s] in
        guard let s else { return }
        s.set("layer.current", String(i), .end)
        if NSEvent.modifierFlags.contains(.shift) {
          s.run("layer.toggleMask")
        } else {
          s.set("layer.target", "mask", .end)
        }
      }
      m.context = { [weak s] in s?.layerMenu(i) }
      masks.append(m)
    }
    let badge = badges[i]
    let percentage = percentages[i]
    let visible = !s.layers[i].isHidden
    badge.isHidden = !visible || n.adjustment != nil
    percentage.isHidden = !visible
    let pass = n.group && !n.isolated
    badge.toolTip = pass ? "Pass-through" : n.blend.rawValue
    badge.setAccessibilityLabel("Blend mode · " + badge.toolTip!)
    let x = s.layerInset(i)
    let wide = s.rows.frame.width - x >= 164
    let width: CGFloat = wide ? 105 : min(32, s.rows.frame.width - x - 45)
    badge.title = wide ? badge.toolTip! : pass ? "Pass" : shortName(n.blend)
    percentage.title = "\(s.current.layers[i].opacity)%"
    for b in [badge, percentage] {
      b.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
      s.style(b, false)
      b.rest = s.color("panelRaised")
      b.layer?.backgroundColor = b.rest?.cgColor
    }
    badge.contentTintColor = s.color("accent")
    s.rows.place(badge, x, y + 20, width, 19)
    s.rows.place(percentage, x + (n.adjustment == nil ? width + 3 : 0), y + 20, 41, 19)
    let mask = masks[i]
    mask.isHidden = n.mask == nil
    if let m = n.mask {
      s.rows.place(mask, 79 + s.thumbWidth(i) + s.layerIndent(i), y + 6, 30, 28)
      mask.image = s.client.maskImage(i)
      mask.imageScaling = .scaleProportionallyUpOrDown
      mask.toolTip =
        m.enabled
        ? "Paint on mask · Shift-click to disable" : "Mask disabled · Shift-click to enable"
      mask.setAccessibilityLabel(mask.toolTip)
      s.style(mask, s.current.selected == i && s.current.onMask)
      if !m.enabled { mask.alphaValue = 0.4 } else { mask.alphaValue = 1 }
    }
    thumb.click = { [weak s] in
      s?.set("layer.current", String(i), .end)
      s?.set("layer.target", "layer", .end)
    }
    alpha.isHidden = n.adjustment != nil
    if n.group {
      alpha.image = s.icon(collapsed.contains(n.id) ? "chevronRight" : "chevronDown")
      alpha.toolTip = "Fold group"
      alpha.click = { [weak self] in
        guard let self else { return }
        if !self.collapsed.insert(n.id).inserted { self.collapsed.remove(n.id) }
        self.shell.refresh()
      }
      thumb.image = s.icon("folder")
    } else {
      alpha.click = { [weak s] in
        s?.set("layer.current", String(i), .end)
        s?.run("layer.alphaLock")
      }
      if n.adjustment != nil {
        thumb.image = NSImage(
          systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: "Adjustment")
      }
    }
    alpha.setAccessibilityLabel(alpha.toolTip)
    thumb.layer?.borderColor = s.color("accent").cgColor
    thumb.layer?.borderWidth = s.current.selected == i && !s.current.onMask ? 1 : 0
  }
  func shortName(_ mode: Blend) -> String {
    switch mode {
    case .normal: return "N"
    case .multiply: return "M"
    case .darken: return "Dk"
    case .burn: return "CB"
    case .screen: return "S"
    case .lighten: return "Lt"
    case .dodge: return "CD"
    case .add: return "A"
    case .overlay: return "O"
    case .soft: return "SL"
    case .hard: return "HL"
    case .difference: return "Dif"
    case .exclusion: return "Ex"
    case .hue: return "H"
    case .saturation: return "Sat"
    case .color: return "C"
    case .luminosity: return "L"
    }
  }
  func addContext(_ menu: NSMenu, _ i: Int) {
    let n = shell.current.nodes[i]
    var ids = ["layer.mergeDown", "layer.clip", "layer.wrapInGroup"]
    if vectorMode { ids += ["layer.reference", "layer.rasterize"] }
    if n.group { ids.append("layer.isolated") }
    if n.parent != nil { ids.append("layer.moveOut") }
    ids += ["layer.addMask"]
    if n.mask != nil { ids += ["layer.toggleMask", "layer.applyMask", "layer.deleteMask"] }
    menu.addItem(.separator())
    for id in ids {
      let a =
        (shell.items[id]?.copy() as? NSMenuItem)
        ?? NSMenuItem(
          title: id == "layer.moveOut" ? "Move out of group" : "Delete mask",
          action: #selector(Shell.performCommand(_:)), keyEquivalent: "")
      a.target = shell
      a.representedObject = id
      if id == "layer.addMask" && n.mask != nil { a.title = "Edit mask" }
      if id == "layer.toggleMask" {
        a.title = n.mask?.enabled == true ? "Disable mask" : "Enable mask"
      }
      menu.addItem(a)
    }
  }
}

extension Shell {
  package func depthAction(_ id: String, _ value: String? = nil) {
    precondition(testing && depth)
    if let value { set(id, value, .end) } else { run(id) }
  }
  package func checkPreview(_ mode: Blend?, end: Bool) {
    let menu = depthPanel.blend
    if end {
      depthPanel.menuDidClose(menu)
    } else {
      depthPanel.menu(menu, willHighlight: menu.item(withTitle: mode!.rawValue))
    }
  }
  package func adjustForTest() {
    depthPanel.change(0, 60, .change)
    depthPanel.change(0, 120, .change)
    depthPanel.change(0, 120, .end)
  }
}
