import Core
import Foundation

package struct DiskStamp: Equatable {
  let date: Date, size: Int, id: UInt64
  package init?(_ url: URL) {
    guard let a = try? FileManager.default.attributesOfItem(atPath: url.path),
      let time = a[.modificationDate] as? Date, let count = a[.size] as? Int,
      let inode = a[.systemFileNumber] as? NSNumber
    else { return nil }
    date = time
    size = count
    id = inode.uint64Value
  }
}
package enum Storage {
  package static func write(
    _ bytes: Data, to url: URL, expected: DiskStamp?, beforeCommit: () throws -> Void = {}
  ) throws -> DiskStamp {
    let temporary = url.deletingLastPathComponent().appendingPathComponent(
      ".studio-" + UUID().uuidString + ".tmp")
    defer { try? FileManager.default.removeItem(at: temporary) }
    try bytes.write(to: temporary, options: .withoutOverwriting)
    if let permissions = (try? FileManager.default.attributesOfItem(atPath: url.path))?[
      .posixPermissions]
    {
      try FileManager.default.setAttributes(
        [.posixPermissions: permissions], ofItemAtPath: temporary.path)
    }
    let file = try FileHandle(forWritingTo: temporary)
    try file.synchronize()
    try file.close()
    try beforeCommit()
    guard DiskStamp(url) == expected else {
      throw DocumentError.invalid(
        "The file changed during saving. Review the disk copy and save again.")
    }
    guard rename(temporary.path, url.path) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    guard let stamp = DiskStamp(url) else {
      throw DocumentError.invalid("Could not verify the saved file.")
    }
    return stamp
  }
  package static func thumbnail(_ url: URL) -> Data? {
    guard let bytes = try? Data(contentsOf: url, options: .mappedIfSafe),
      let files = try? Archive.unpack(bytes)
    else { return nil }
    return files["Thumbnails/thumbnail.png"]
  }
}

// Give each running instance its own directory. A held lock distinguishes active
// sessions from documents left by a crash, including when a PID is reused.
package final class Recovery {
  package let root: URL, folder: URL
  private var handle: FileHandle?
  package init(_ root: URL) throws {
    self.root = root
    folder = root.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    handle = try Self.lock(folder)
  }
  private static func lock(_ dir: URL) throws -> FileHandle {
    let path = dir.appendingPathComponent(".owner")
    if !FileManager.default.fileExists(atPath: path.path) {
      FileManager.default.createFile(atPath: path.path, contents: Data())
    }
    let f = try FileHandle(forWritingTo: path)
    guard flock(f.fileDescriptor, LOCK_EX | LOCK_NB) == 0 else {
      throw DocumentError.invalid("Another instance owns this session.")
    }
    return f
  }
  private var claims = [FileHandle]()
  package func abandoned() -> [URL] {
    var files = [URL]()
    let fm = FileManager.default
    for dir in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
    where dir != folder && UUID(uuidString: dir.lastPathComponent) != nil {
      guard let f = try? Self.lock(dir) else { continue }
      let saved =
        (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil))?.filter {
          $0.pathExtension == "ora"
        } ?? []
      if !saved.isEmpty {
        claims.append(f)
        files += saved
      }
    }
    return files
  }
  package func path(_ d: PaintDocument) -> URL {
    let clean = String(d.name.replacingOccurrences(of: "/", with: "-").prefix(40))
    return folder.appendingPathComponent(d.sessionID.uuidString + "-" + clean + ".ora")
  }
  package static func replace(_ url: URL, bytes: Data, beforeCommit: () throws -> Void = {}) throws
  {
    _ = try Storage.write(bytes, to: url, expected: DiskStamp(url), beforeCommit: beforeCommit)
  }
}
