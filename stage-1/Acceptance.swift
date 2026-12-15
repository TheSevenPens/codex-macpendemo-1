import Cocoa
import Core

// Optional human acceptance harness. The regular tester has no walkthrough controls.
final class Acceptance: Flipped {
  struct Step {
    let brush: Brush
    let instruction: String
    let expected: String
    let optional: Bool
    init(_ brush: Brush, _ instruction: String, _ expected: String, optional: Bool = false) {
      self.brush = brush
      self.instruction = instruction
      self.expected = expected
      self.optional = optional
    }
  }
  static let angles = CommandLine.arguments.contains("--angles")
  let steps =
    Acceptance.angles
    ? [
      Step(
        .direction, "Hover the tip • Lean northwest, then northeast",
        "The long axis should run NW–SE, then NE–SW. Tap each time to compare the ink."),
      Step(
        .amount, "Pen tip • Lean diagonally and tap at different tilts",
        "The oval should lengthen as you lean farther and stay aligned with the pen."),
      Step(
        .rotation, "Art Pen • Hover and roll right, then left",
        "The oval should turn with your hand. Tap to compare the ink. Skip if unsupported.",
        optional: true),
    ]
    : [
      Step(
        .width, "Pen tip • Draw lightly, then press harder",
        "Check that the pen takes over from the mouse, width grows and the pressure graph rises."),
      Step(
        .width, "Pen tip • Draw slow curves, then quick flicks",
        "Ink should follow the tip without gaps or tails. Go off the edge and back during a stroke."
      ),
      Step(
        .opacity, "Pen tip • Draw a light figure eight",
        "Keep pressure steady. The crossing should stay evenly faint. A second stroke should darken it."
      ),
      Step(
        .direction, "Hover • Lean the pen in different directions",
        "The large outline should turn without drawing. Move off the canvas and check it disappears."
      ),
      Step(
        .direction, "Pen tip • Draw while changing tilt direction",
        "Try northwest and northeast. The ink and outline should align with the pen on both diagonals."
      ),
      Step(
        .amount, "Pen tip • Draw upright, then lean further",
        "The ellipse should grow longer with more tilt. The outline should stay out of the ink."),
      Step(
        .rotation, "Pen tip • Roll the barrel while drawing",
        "Roll an Art Pen right and left. The oval should turn the same way. Skip if unsupported.",
        optional: true),
      Step(
        .width, "Hover • Hold a barrel button, then touch twice",
        "Hover should leave no ink. Keep the button held for two separate strokes. Check for stray menus.",
        optional: true),
      Step(
        .width, "Pen tip • Press and release the side button as you draw",
        "Look for one continuous stroke and changing button values. No context menu should open.",
        optional: true),
      Step(
        .width, "Eraser end • Turn the pen over and draw",
        "Look for red ink and Eraser Yes. Switch back to the tip for the buttons. Skip if there’s no eraser.",
        optional: true),
      Step(
        .width, "Pen tip • Draw with your palm on the display",
        "Your hand should leave no marks or interrupt the stroke. Skip if touch is unavailable.",
        optional: true),
      Step(
        .width, "Pen tip • Clear the drawing, then tap once",
        "Clear should remove all ink. A tap should leave a single dot. Check the idle status after a second."
      ),
    ]
  var index = -1, results = [String]()
  weak var host: TesterView?
  let go = NSButton(), problem = NSButton(), skip = NSButton()
  override init(frame: NSRect) {
    super.init(frame: frame)
    for (i, b) in [go, problem, skip].enumerated() {
      b.target = self
      b.action = #selector(act(_:))
      b.bezelStyle = .rounded
      b.controlSize = .large
      b.isBordered = false
      b.wantsLayer = true
      b.layer!.cornerRadius = 12
      b.layer!.backgroundColor = (i == 0 ? dark : NSColor.white.withAlphaComponent(0.85)).cgColor
      addSubview(b)
    }
    problem.title = "Issue"
    skip.title = "Skip"
    update()
  }
  required init?(coder: NSCoder) { fatalError() }
  override func layout() {
    super.layout()
    let first = index < 0 || index == steps.count
    go.frame = NSRect(
      x: bounds.width - (first ? 208 : 290), y: first ? 11 : 17, width: first ? 185 : 86,
      height: first ? 55 : 44)
    problem.frame = NSRect(x: bounds.width - 201, y: 17, width: 90, height: 44)
    skip.frame = NSRect(x: bounds.width - 108, y: 17, width: 85, height: 44)
  }
  func update() {
    let active = steps.indices.contains(index)
    go.title = index < 0 ? "Start" : active ? "Pass" : "Free draw"
    go.attributedTitle = NSAttributedString(
      string: go.title,
      attributes: [
        .foregroundColor: NSColor.white,
        .font: NSFont.systemFont(ofSize: active ? 16 : 24, weight: .bold),
      ])
    problem.isHidden = !active
    skip.isHidden = !active || !steps[index].optional
    if active, let host {
      host.picker.selectItem(withTitle: steps[index].brush.rawValue)
      host.selectBrush()
    }
    needsLayout = true
    needsDisplay = true
  }
  override func draw(_ rect: NSRect) {
    fill(bounds, NSColor(srgbRed: 1, green: 0.85, blue: 0.17, alpha: 1))
    let a: String
    let b: String
    if index < 0 {
      a =
        Self.angles
        ? "Recheck tilt and rotation in three steps" : "Try the five brushes at your own pace"
      b =
        "Use your pen on this display. Mark each check as Pass or Issue. Skip unavailable features."
    } else if index == steps.count {
      a =
        "Checks finished  •  \(results.filter{$0=="Pass"}.count) passed  •  \(results.filter{$0=="Issue"}.count) issues  •  \(results.filter{$0=="Skip"}.count) skipped"
      b = "You can keep drawing. Return to the chat when you’re ready."
    } else {
      a = "\(index+1)/\(steps.count)   " + steps[index].instruction
      b = steps[index].expected
    }
    text(a, 22, 11, 21, .black, .bold)
    text(b, 22, 43, 14, .black, .medium)
  }
  @objc func act(_ sender: NSButton) {
    if index == steps.count {
      isHidden = true
      host?.needsLayout = true
      return
    }
    if index >= 0 {
      if sender === skip && !steps[index].optional { return }
      results.append(sender === go ? "Pass" : sender.title)
    }
    index += 1
    update()
    if index == steps.count && !testing {
      let report = zip(steps, results).map { [$0.brush.rawValue, $0.instruction, $1] }
      let path =
        (Self.angles ? ".cache/stage-1-angles-" : ".cache/stage-1-acceptance-") + UUID().uuidString
        + ".json"
      do {
        try JSONSerialization.data(withJSONObject: report, options: .prettyPrinted).write(
          to: URL(fileURLWithPath: path), options: .atomic)
        NSLog("Acceptance report %@", path)
      } catch { NSLog("Could not save report %@", String(describing: error)) }
    }
  }
}
