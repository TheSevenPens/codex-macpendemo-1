import Core
import Documents
import Foundation

func drawing(_ byte: UInt8) throws -> Data {
  let d = PaintDocument(64, 64)
  d.loadPixels([Pixel(byte, 0, 0, 255)], width: 1, height: 1)
  return try ORAWriter().encode(d)
}
func interruptWrite(_ mode: String, _ root: URL) throws {
  let old = try drawing(15)
  let new = try drawing(200)
  let session = try Recovery(root)
  let target =
    mode == "file"
    ? root.appendingPathComponent("painting.ora")
    : session.folder.appendingPathComponent("snapshot.ora")
  try old.write(to: target, options: .withoutOverwriting)
  func staged() {
    FileHandle.standardOutput.write(Data("ready".utf8))
    Thread.sleep(forTimeInterval: 20)
  }
  try withExtendedLifetime(session) {
    if mode == "file" {
      _ = try Storage.write(new, to: target, expected: DiskStamp(target), beforeCommit: staged)
    } else {
      try Recovery.replace(target, bytes: new, beforeCommit: staged)
    }
  }
}
if CommandLine.arguments.count == 3 {
  try interruptWrite(CommandLine.arguments[1], URL(fileURLWithPath: CommandLine.arguments[2]))
} else {
  for mode in ["file", "snapshot"] {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let child = Process()
    let signal = Pipe()
    child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    child.arguments = [mode, root.path]
    child.standardOutput = signal
    try child.run()
    precondition(signal.fileHandleForReading.readData(ofLength: 5) == Data("ready".utf8))
    precondition(kill(child.processIdentifier, SIGKILL) == 0)
    child.waitUntilExit()
    let session = try Recovery(root)
    let url =
      mode == "file" ? root.appendingPathComponent("painting.ora") : session.abandoned().first!
    let (d, _) = try ORAReader.read(Data(contentsOf: url))
    precondition(d.planeAt(1)[0] == Pixel(15, 0, 0, 255))
    print(mode, "passed process death after staging and before replacement")
  }
}
