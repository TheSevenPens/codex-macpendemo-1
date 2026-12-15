import Cocoa
import Core

let app = NSApplication.shared
let testing = CommandLine.arguments.contains("--selftest")
class Controller: NSObject, NSWindowDelegate {
  let view = TesterView(frame: NSRect(x: 0, y: 0, width: 1280, height: 736))
  let window: NSWindow
  var link: CADisplayLink!
  var frames = [(Double, Double)]()
  init(_ screen: NSScreen) {
    let area = screen.visibleFrame
    let frame = NSRect(
      x: 0, y: 0, width: min(area.width - 40, 1280), height: min(area.height - 60, 736))
    window = NSWindow(
      contentRect: frame, styleMask: [.titled, .closable, .resizable, .miniaturizable],
      backing: .buffered, defer: false)
    super.init()
    window.title = Acceptance.angles ? "Pen tester • Angle recheck" : "Pen tester"
    window.contentMinSize = NSSize(width: 1060, height: 635)
    window.contentView = view
    window.delegate = self
    window.isReleasedWhenClosed = false
    window.setFrameOrigin(
      .init(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
    window.acceptsMouseMovedEvents = true
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(view.canvas)
    view.layoutSubtreeIfNeeded()
    view.canvas.resizeSurface()
    link = view.canvas.displayLink(target: self, selector: #selector(frameTick))
    link.add(to: .main, forMode: .common)
    NSEvent.addLocalMonitorForEvents(matching: .tabletProximity) { [weak self] e in
      self?.view.canvas.proximity(e)
      return e
    }
    NSLog("Pen tester • %@ • %.1fx", window.screen!.localizedName, window.backingScaleFactor)
  }
  @objc func frameTick() {
    let t = CACurrentMediaTime()
    view.canvas.submit()
    let begin = CACurrentMediaTime()
    view.refresh(t)
    if testing { frames.append((t, (CACurrentMediaTime() - begin + view.canvas.work) * 1000)) }
    view.canvas.work = 0
  }
  func windowDidResignKey(_ notification: Notification) { view.canvas.cancelOperation(nil) }
  func windowWillClose(_ notification: Notification) {
    link.invalidate()
    app.terminate(nil)
  }
}
var controller: Controller?
app.setActivationPolicy(.regular)
let menu = NSMenu()
let item = NSMenuItem()
let actions = NSMenu()
actions.addItem(
  withTitle: "Quit Pen tester", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
menu.addItem(item)
menu.setSubmenu(actions, for: item)
app.mainMenu = menu
NSEvent.isMouseCoalescingEnabled = false
Task { @MainActor in
  app.activate(ignoringOtherApps: true)
  let screens = NSScreen.screens
  let wacom = screens.first { $0.localizedName.contains("Wacom") }
  let c = Controller(wacom ?? NSScreen.main!)
  controller = c
  if testing {
    await checks(c)
    app.terminate(nil)
  }
}
app.run()
