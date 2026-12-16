import Cocoa
import Core
import Documents
import ImageIO
import MacShell
import UniformTypeIdentifiers

@MainActor final class Files {
  unowned let host: Studio
  let queue = DispatchQueue(label: "Studio.document.encoding", qos: .utility)
  let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("SevenPens/Studio/Recovery")
  var recovery: Recovery?, timer: Timer?
  final class State {
    var url: URL?, stamp: DiskStamp?, source: URL?, snapshot: URL?, saving = false, auto = false,
      warned = false
    var observed: UUID?, backedUp: UUID?, changed = Date(), last = Date()
    let writer = ORAWriter()
  }
  var states = [UUID: State]()
  var recent = [URL](), icons = [URL: NSImage]()
  var savingTo = Set<URL>()
  init(_ host: Studio) { self.host = host }
  // The worker receives only a copy-on-write snapshot. Every writer access
  // runs on this serial queue, and live document state is main-thread only.
  private func enqueue(_ work: @escaping () -> Void) {
    queue.async(execute: DispatchWorkItem(block: work))
  }
  func state(_ d: PaintDocument) -> State {
    if let s = states[d.sessionID] { return s }
    let s = State()
    states[d.sessionID] = s
    return s
  }
  func start() {
    guard !testing && !measuring else { return }
    recent = (UserDefaults.standard.stringArray(forKey: "Studio.recent") ?? []).prefix(10).map {
      URL(fileURLWithPath: $0)
    }
    updateRecents()
    do {
      recovery = try Recovery(root)
      offerRecovery()
    } catch { report(error.localizedDescription) }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      DispatchQueue.main.async { self?.autosave() }
    }
  }
  func report(_ message: String) {
    let a = NSAlert()
    a.messageText = message
    a.runModal()
  }
  func updateRecents() {
    host.shell.recents(recent, icons)
    for url in recent where icons[url] == nil {
      enqueue { [weak self] in
        let data: Data?
        if url.pathExtension.lowercased() == "ora" {
          data = Storage.thumbnail(url)
        } else if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateThumbnailAtIndex(
            source, 0,
            [
              kCGImageSourceCreateThumbnailFromImageAlways: true,
              kCGImageSourceThumbnailMaxPixelSize: 48,
            ] as CFDictionary)
        {
          data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        } else {
          data = nil
        }
        DispatchQueue.main.async { [weak self] in
          guard let self, let data, let icon = NSImage(data: data), self.recent.contains(url) else {
            return
          }
          icon.size = NSSize(width: 28, height: 28)
          self.icons[url] = icon
          self.host.shell.recents(self.recent, self.icons)
        }
      }
    }
  }
  func remember(_ url: URL) {
    guard !testing else { return }
    recent.removeAll { $0 == url }
    recent.insert(url, at: 0)
    recent = Array(recent.prefix(10))
    UserDefaults.standard.set(recent.map { $0.path }, forKey: "Studio.recent")
    icons[url] = nil
    updateRecents()
  }
  func open(_ input: URL) {
    let url = input.standardizedFileURL.resolvingSymlinksInPath()
    guard host.model.canChange, !host.regionUI.down, host.surface.owner == nil,
      !savingTo.contains(url)
    else {
      host.shell.message("Finish the current operation first.")
      return
    }
    if let i = host.model.documents.firstIndex(where: { state($0).source == url }) {
      host.model.focus(i)
      host.changedTab()
      return
    }
    do {
      let stamp = DiskStamp(url)
      let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
      let ora = url.pathExtension.lowercased() == "ora"
      let d: PaintDocument
      var notes = [String]()
      if ora {
        (d, notes) = try ORAReader.read(bytes, free: host.model.available)
      } else {
        d = try Images.open(bytes, name: url.lastPathComponent, free: host.model.available)
      }
      guard stamp == DiskStamp(url), d.memory <= host.model.available else {
        throw DocumentError.invalid("File changed or exceeds available memory.")
      }
      d.name = url.lastPathComponent
      let s = state(d)
      s.source = url
      if ora {
        s.url = url
        s.stamp = stamp
      }
      host.present(d)
      remember(url)
      if !notes.isEmpty { report(notes.joined(separator: "\n")) }
    } catch {
      report("Could not open " + url.lastPathComponent + ". " + error.localizedDescription)
    }
  }
  func command(_ id: String) -> Bool {
    if id.hasPrefix("recent."), let i = Int(id.dropFirst(7)), recent.indices.contains(i) {
      open(recent[i])
      return true
    }
    switch id {
    case "file.open":
      let p = NSOpenPanel()
      p.allowedContentTypes = [.png, .jpeg, .webP, UTType(filenameExtension: "ora") ?? .data]
      if p.runModal() == .OK, let url = p.url { open(url) }
    case "file.save", "file.saveAs":
      if !host.model.documents.isEmpty { save(host.doc, asNew: id == "file.saveAs") }
    case "help.storage":
      let urls = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: [.fileSizeKey])
      var used = 0
      while let url = urls?.nextObject() as? URL {
        used += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
      }
      let free =
        (try? root.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
        ?? 0
      report(
        "Local recovery uses \(used/1_048_576) MiB. \(free/1_048_576) MiB available.\n\n"
          + root.path)
    default: return false
    }
    return true
  }
  func save(_ d: PaintDocument, asNew: Bool = false, close: Bool = false, quit: Bool = false) {
    let s = state(d)
    guard !s.saving, !d.active, d.floating == nil else {
      host.shell.message("Finish the current operation first.")
      return
    }
    var target = s.url
    if asNew || target == nil {
      let panel = NSSavePanel()
      panel.nameFieldStringValue = (d.name as NSString).deletingPathExtension + ".ora"
      if let type = UTType(filenameExtension: "ora") { panel.allowedContentTypes = [type] }
      guard panel.runModal() == .OK, let url = panel.url else { return }
      target = url.pathExtension.lowercased() == "ora" ? url : url.appendingPathExtension("ora")
    }
    guard let url = target?.standardizedFileURL.resolvingSymlinksInPath(), !savingTo.contains(url),
      !host.model.documents.contains(where: { $0 !== d && state($0).source == url })
    else {
      report("This file is already open or being saved.")
      return
    }
    let stamp = DiskStamp(url)
    if url == s.url && stamp != s.stamp {
      let a = NSAlert()
      a.messageText = "This file changed on disk. Replace it?"
      a.informativeText = url.path
      a.addButton(withTitle: "Cancel")
      a.addButton(withTitle: "Replace")
      if a.runModal() != .alertSecondButtonReturn { return }
    }
    write(d, to: url, expected: stamp, close: close, quit: quit)
  }
  func write(
    _ d: PaintDocument, to url: URL, expected: DiskStamp?, close: Bool = false, quit: Bool = false
  ) {
    let s = state(d)
    let copy = d.snapshotCopy()
    let token = d.position
    let writer = state(d).writer
    s.saving = true
    savingTo.insert(url)
    enqueue { [weak self] in
      let result = Result {
        let bytes = try writer.encode(copy) { pct in
          DispatchQueue.main.async { [weak self] in
            self?.host.shell.progress("Saving " + url.lastPathComponent + " · " + String(pct) + "%")
          }
        }
        return try Storage.write(bytes, to: url, expected: expected)
      }
      DispatchQueue.main.async { [weak self] in
        guard let self else { return }
        s.saving = false
        self.savingTo.remove(url)
        self.host.surface.drain()
        switch result {
        case .success(let stamp):
          s.source = url
          s.url = url
          s.stamp = stamp
          d.name = url.lastPathComponent
          d.savedPosition = token
          self.remember(url)
          if !d.dirty { self.removeSnapshot(s) }
          if close && !d.dirty && d.floating == nil,
            let i = self.host.model.documents.firstIndex(where: { $0 === d }),
            self.host.closePage(i), quit
          {
            self.host.shell.window.performClose(nil)
          }
        case .failure(let error): self.report("Save failed. " + error.localizedDescription)
        }
        self.host.shell.refresh()
      }
    }
  }
  func removeSnapshot(_ s: State) {
    if let path = s.snapshot { queue.async { try? FileManager.default.removeItem(at: path) } }
    s.snapshot = nil
    s.backedUp = nil
  }
  func closed(_ d: PaintDocument) {
    if let s = states.removeValue(forKey: d.sessionID) { removeSnapshot(s) }
  }
  func autosave(_ now: Date = Date()) {
    guard let recovery else { return }
    for d in host.model.documents {
      let s = state(d)
      guard !s.saving, !s.auto, !d.active, d.floating == nil else { continue }
      if !d.dirty {
        removeSnapshot(s)
        continue
      }
      if s.observed != d.position {
        s.observed = d.position
        s.changed = now
      }
      if s.backedUp == d.position
        || (now.timeIntervalSince(s.changed) < 3 && now.timeIntervalSince(s.last) < 60)
      {
        continue
      }
      s.auto = true
      let token = d.position
      let copy = d.snapshotCopy()
      let url = recovery.path(d)
      let writer = s.writer
      enqueue { [weak self] in
        let result = Result { try Recovery.replace(url, bytes: writer.encode(copy)) }
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          s.auto = false
          s.last = Date()
          guard self.states[d.sessionID] === s else {
            try? FileManager.default.removeItem(at: url)
            return
          }
          switch result {
          case .success:
            if let old = s.snapshot, old != url { try? FileManager.default.removeItem(at: old) }
            s.snapshot = url
            s.backedUp = token
            s.warned = false
            if !d.dirty { self.removeSnapshot(s) }
          case .failure(let error):
            if !s.warned {
              s.warned = true
              self.report("Recovery snapshot failed. " + error.localizedDescription)
            }
            s.changed = Date()
          }
        }
      }
    }
  }
  func offerRecovery() {
    guard let recovery else { return }
    let paths = recovery.abandoned()
    guard !paths.isEmpty else { return }
    let a = NSAlert()
    a.messageText = "Recover unsaved drawings?"
    a.addButton(withTitle: "Recover selected")
    a.addButton(withTitle: "Later")
    a.addButton(withTitle: "Discard all")
    let scroll = NSScrollView(
      frame: NSRect(x: 0, y: 0, width: 420, height: min(320, paths.count * 54)))
    let list = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: paths.count * 54))
    var choices = [NSButton]()
    for (i, url) in paths.enumerated() {
      let time =
        (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)?
        .formatted() ?? ""
      let title = String(url.deletingPathExtension().lastPathComponent.dropFirst(37))
      let b = NSButton(checkboxWithTitle: title + " · " + time, target: nil, action: nil)
      b.frame = NSRect(x: 52, y: i * 54, width: 348, height: 52)
      b.state = .on
      let preview = NSImageView(frame: NSRect(x: 0, y: i * 54, width: 48, height: 48))
      if let data = Storage.thumbnail(url) { preview.image = NSImage(data: data) }
      list.addSubview(b)
      list.addSubview(preview)
      choices.append(b)
    }
    scroll.documentView = list
    scroll.hasVerticalScroller = true
    a.accessoryView = scroll
    let answer = a.runModal()
    if answer == .alertThirdButtonReturn {
      let confirm = NSAlert()
      confirm.messageText = "Permanently discard all listed snapshots?"
      confirm.addButton(withTitle: "Keep")
      confirm.addButton(withTitle: "Discard")
      if confirm.runModal() == .alertSecondButtonReturn {
        for url in paths { try? FileManager.default.removeItem(at: url) }
      }
    } else if answer == .alertFirstButtonReturn {
      for (i, url) in paths.enumerated() where choices[i].state == .on {
        do {
          let (d, _) = try ORAReader.read(Data(contentsOf: url), free: host.model.available)
          d.name = String(url.deletingPathExtension().lastPathComponent.dropFirst(37))
          d.savedPosition = UUID()
          let s = state(d)
          s.snapshot = url
          host.present(d)
        } catch { report("Recovery failed. " + error.localizedDescription) }
      }
    }
  }
}

extension Studio {
  func fileChecks() async throws {
    let fm = FileManager.default
    let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: folder) }
    let url = folder.appendingPathComponent("Brush study.ora")
    files.recovery = try Recovery(folder)
    let d = PaintDocument(192, 144)
    present(d)
    d.addLayer()
    let prior = d.layers
    let gate = DispatchSemaphore(value: 0)
    files.queue.async { gate.wait() }
    files.write(d, to: url, expected: nil)
    d.view = ViewMap()
    model.choose("Round")
    surface.send(.down, Sample(P(20, 20), 0, 1))
    surface.send(.move, Sample(P(45, 40), 0.01, 1))
    surface.send(.up, Sample(P(45, 40), 0.02, 0))
    surface.drain()
    gate.signal()
    let state = files.state(d)
    for _ in 0..<500 where state.saving { try await Task.sleep(for: .milliseconds(10)) }
    precondition(!state.saving && d.dirty)
    let (saved, _) = try ORAReader.read(Data(contentsOf: url))
    precondition(saved.layers == prior)
    d.undo()
    precondition(!d.dirty)
    d.redo()
    precondition(d.dirty)
    files.autosave()
    files.autosave(Date().addingTimeInterval(5))
    for _ in 0..<500 where state.auto { try await Task.sleep(for: .milliseconds(10)) }
    guard let snapshot = state.snapshot else { preconditionFailure("No autosave") }
    let (recovered, _) = try ORAReader.read(Data(contentsOf: snapshot))
    precondition(recovered.layers == d.layers && d.dirty)
    files.write(d, to: url, expected: state.stamp)
    for _ in 0..<500 where state.saving { try await Task.sleep(for: .milliseconds(10)) }
    files.queue.sync {}
    precondition(!d.dirty && !fm.fileExists(atPath: snapshot.path))
    let count = model.documents.count
    files.open(url)
    precondition(model.documents.count == count)
    shell.depthAction("file.close")
    files.open(url)
    precondition(doc.layers == d.layers && !doc.dirty)
    shell.depthAction("file.close")
    print(
      "Documents passed painting during save, history tokens, autosave, snapshot cleanup, duplicate open and disk reload"
    )
  }
  func saveStress() async throws {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let url = folder.appendingPathComponent("Timing.ora")
    let d = PaintDocument()
    for _ in 0..<7 { d.addLayer() }
    present(d)
    model.choose("Round")
    model.brush.size = 36
    for i in d.layers.indices {
      d.select(i)
      let p = d.view.screen(P(200 + Double(i) * 330, 300))
      model.begin(Sample(p, 0, 1))
      d.append(Sample(p + P(180, 160), 0.3, 1))
      d.commit()
    }
    surface.tick()
    let state = files.state(d)
    for trial in 1...2 {
      let start = CACurrentMediaTime()
      files.write(d, to: url, expected: state.stamp)
      var work = [Double]()
      if trial == 1 {
        let p = d.view.screen(P(900, 900))
        surface.send(.down, Sample(p, 0, 1))
        for i in 1...60 {
          let t = CACurrentMediaTime()
          surface.send(
            .move, Sample(p + P(Double(i) * 3, 40 * sin(Double(i) / 6)), Double(i) / 120, 1))
          surface.tick()
          work.append((CACurrentMediaTime() - t) * 1000)
          try await Task.sleep(for: .milliseconds(8))
        }
        surface.send(.up, Sample(p + P(180, 0), 0.51, 0))
        surface.drain()
        print("During-save scripted tick p95 ms", work.sorted()[56])
      }
      for _ in 0..<2000 where state.saving { try await Task.sleep(for: .milliseconds(10)) }
      precondition(!state.saving && d.dirty == (trial == 1))
      print(
        "Save", trial, "elapsed ms", (CACurrentMediaTime() - start) * 1000, "paint layers encoded",
        state.writer.encoded)
      precondition(state.writer.encoded == (trial == 1 ? 10 : 1))
    }
  }
}
