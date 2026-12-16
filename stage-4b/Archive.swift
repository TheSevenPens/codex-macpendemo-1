import Foundation
import zlib

// Keep archive members in memory. Names never become filesystem paths.
extension Data {
  fileprivate mutating func u16(_ n: Int) {
    append(UInt8(truncatingIfNeeded: n))
    append(UInt8(truncatingIfNeeded: n >> 8))
  }
  fileprivate mutating func u32(_ n: Int) {
    u16(n)
    u16(n >> 16)
  }
  fileprivate func short(_ i: Int) -> Int { Int(self[i]) | Int(self[i + 1]) << 8 }
  fileprivate func word(_ i: Int) -> Int { short(i) | short(i + 2) << 16 }
}
enum Archive {
  static let bad = DocumentError.invalid("Damaged or unsupported OpenRaster archive.")
  static let mime = Data("image/openraster".utf8)
  static func crc(_ data: Data) -> Int {
    data.withUnsafeBytes {
      Int(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, UInt32(data.count)))
    }
  }
  static func pack(_ files: [String: Data]) throws -> Data {
    var out = Data()
    var directory = Data()
    guard files.count < 65535, files["mimetype"] == mime else { throw bad }
    for name in ["mimetype"] + files.keys.filter({ $0 != "mimetype" }).sorted() {
      let n = Data(name.utf8)
      let bytes = files[name]!
      let offset = out.count
      guard n.count < 65536, bytes.count + offset < 1_073_741_824 else { throw bad }
      var fields = Data()
      for v in [20, 2048, 0, 0, 33] { fields.u16(v) }
      fields.u32(crc(bytes))
      fields.u32(bytes.count)
      fields.u32(bytes.count)
      fields.u16(n.count)
      fields.u16(0)
      out.u32(0x0403_4b50)
      out.append(fields)
      out.append(n)
      out.append(bytes)
      directory.u32(0x0201_4b50)
      directory.u16(20)
      directory.append(fields)
      for _ in 0..<5 { directory.u16(0) }
      directory.u32(offset)
      directory.append(n)
    }
    let start = out.count
    out.append(directory)
    out.u32(0x0605_4b50)
    out.u32(0)
    out.u16(files.count)
    out.u16(files.count)
    out.u32(directory.count)
    out.u32(start)
    out.u16(0)
    return out
  }
  static func unpack(_ data: Data) throws -> [String: Data] {
    guard data.count >= 22, data.count < 1_073_741_824,
      let end = stride(from: data.count - 22, through: max(0, data.count - 65557), by: -1).first(
        where: { data.word($0) == 0x0605_4b50 && $0 + 22 + data.short($0 + 20) == data.count }),
      data.word(end + 4) == 0
    else { throw bad }
    var i = data.word(end + 16)
    var total = 0
    var files = [String: Data]()
    let start = i
    guard start + data.word(end + 12) == end, data.short(end + 10) <= 8192 else { throw bad }
    for _ in 0..<data.short(end + 10) {
      guard i + 46 <= end, data.word(i) == 0x0201_4b50, data.short(i + 8) & 1 == 0 else {
        throw bad
      }
      let method = data.short(i + 10)
      let size = data.word(i + 24)
      let compressed = data.word(i + 20)
      let length = data.short(i + 28)
      let header = data.word(i + 42)
      total += size
      guard total <= 1_073_741_824, i + 46 + length <= end, header + 30 <= start,
        data.word(header) == 0x0403_4b50, data.short(header + 8) == method,
        data.short(header + 26) == length
      else { throw bad }
      let pos = header + 30 + length + data.short(header + 28)
      guard pos + compressed <= start,
        data[(header + 30)..<(header + 30 + length)] == data[(i + 46)..<(i + 46 + length)],
        let name = String(data: data[(i + 46)..<(i + 46 + length)], encoding: .utf8), !name.isEmpty,
        files[name] == nil
      else { throw bad }
      let raw = data.subdata(in: pos..<pos + compressed)
      let bytes: Data
      if method == 0 {
        bytes = raw
      } else if method == 8 {
        var expanded = Data(count: max(1, size))
        var stream = z_stream()
        guard inflateInit2_(&stream, -15, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK
        else { throw bad }
        defer { inflateEnd(&stream) }
        let result = raw.withUnsafeBytes { source in
          expanded.withUnsafeMutableBytes { target in
            stream.next_in = UnsafeMutablePointer(
              mutating: source.bindMemory(to: UInt8.self).baseAddress)
            stream.avail_in = UInt32(compressed)
            stream.next_out = target.bindMemory(to: UInt8.self).baseAddress
            stream.avail_out = UInt32(target.count)
            return inflate(&stream, Z_FINISH)
          }
        }
        guard result == Z_STREAM_END, stream.total_out == size, stream.total_in == compressed else {
          throw bad
        }
        bytes = expanded.prefix(size)
      } else {
        throw bad
      }
      guard bytes.count == size, crc(bytes) == data.word(i + 16) else { throw bad }
      files[name] = bytes
      i += 46 + length + data.short(i + 30) + data.short(i + 32)
    }
    guard i == end, files["mimetype"] == mime else { throw bad }
    return files
  }
}
