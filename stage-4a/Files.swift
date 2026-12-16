import Artwork
import Core
import Foundation
import Testing

@testable import Documents

@Test func editableRoundTrip() throws {
  let d = PaintDocument(48, 32)
  let pixels = (0..<1536).map { i in Pixel(UInt8(i % 128), 0, 0, UInt8(i % 128 + 128)) }
  d.loadPixels(pixels, width: 48, height: 32)
  d.wrapGroup()
  d.addMask()
  d.toggleMask()
  d.select(1)
  d.addMask()
  d.fill([UInt8](repeating: 125, count: 1536), color: Pixel(0, 0, 0, 255))
  d.onMask = false
  d.addLayer()
  d.toggleClip()
  d.setBlend(.multiply)
  d.fill([UInt8](repeating: 255, count: 1536), color: Pixel(255, 180, 15, 255))
  d.lock(alpha: true)
  d.lock(alpha: false)
  for kind in Adjustment.Kind.allCases {
    d.addAdjustment(kind)
    d.addMask()
    d.onMask = false
  }
  for mode in Blend.allCases {
    d.addLayer()
    d.setBlend(mode)
  }
  d.toggleVisibility()
  d.setPaper(Pixel(127, 23, 115, 255), visible: false)
  let writer = ORAWriter()
  let first = try writer.encode(d)
  let entries = try Archive.unpack(first)
  #expect(first[38..<54] == Archive.mime)
  let (copy, warnings) = try ORAReader.read(first)
  #expect(warnings.isEmpty)
  #expect(copy.layers.count == d.layers.count)
  for i in d.layers.indices {
    var l = copy.layers[i]
    l.parent = d.layers[i].parent
    #expect(l == d.layers[i], "Layer \(i)")
    #expect(d.ancestors(i) == copy.ancestors(i))
  }
  let same = copy.flattened(transparent: true) == d.flattened(transparent: true)
  #expect(same)
  let merged = try Raster(entries["mergedimage.png"]!).pixels == d.flattened(transparent: true)
  #expect(merged)
  let second = try ORAWriter().encode(copy)
  #expect(first == second)
  _ = try writer.encode(d)
  #expect(writer.encoded == 0)
  if let path = ProcessInfo.processInfo.environment["STUDIO_TEST_ORA"] {
    try first.write(to: URL(fileURLWithPath: path))
  }
}
@Test func damagedArchive() throws {
  let d = PaintDocument(10, 10)
  var bytes = try ORAWriter().encode(d)
  bytes[38] ^= 1
  #expect(throws: DocumentError.self) { try ORAReader.read(bytes) }
  #expect(throws: DocumentError.self) { try ORAReader.read(bytes.prefix(45)) }
}

@Test func unknownAndForeignLayers() throws {
  let asset = Data([0, 255, 33, 7])
  let png = try Raster([Pixel(23, 20, 12, 255), Pixel(122, 3, 0, 255)], 2).png()
  let xml = """
    <image w="5" h="4" xmlns:ext="https://docs.sevenpens.com/ns/pen-web-app/1" ext:version="2">
    <stack><stack name="Folder" isolation="auto"><layer name="Later" x="-1" y="1" src="pic.png" ext:data="custom.bin" ext:type="vector" ext:src-crc="00000000" ext:other="custom.bin"/></stack>
    <layer name="Bottom" src="pic.png" x="-1" y="2" composite-op="svg:dst-out" ext:custom="keep"/></stack></image>
    """
  let bytes = try Archive.pack([
    "mimetype": Archive.mime, "stack.xml": Data(xml.utf8), "pic.png": png, "custom.bin": asset,
  ])
  let (d, warnings) = try ORAReader.read(bytes)
  #expect(d.layers.count == 4 && d.layers[0].name == "Bottom")
  #expect(d.planeAt(0)[10] == Pixel(122, 3, 0, 255))
  #expect(d.layers[1].locked && !d.layers[2].visible && !d.layers[3].isolated)
  #expect(warnings.count >= 5)
  let saved = try ORAWriter().encode(d)
  let members = try Archive.unpack(saved)
  #expect(members["custom.bin"] == asset && members["pic.png"] == png)
  let (again, _) = try ORAReader.read(saved)
  #expect(again.planeAt(1) == d.planeAt(1))
  #expect(again.layers.count == 4 && again.layers[0].extensions["custom"] == "keep")
}
@Test func fileConflictAndRecovery() throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: root) }
  var session: Recovery? = try Recovery(root)
  let d = PaintDocument(16, 16)
  d.addLayer()
  let u = session!.path(d)
  let original = try ORAWriter().encode(d)
  let stamp = try Storage.write(original, to: u, expected: nil)
  let second = try Recovery(root)
  #expect(second.abandoned().isEmpty)
  #expect(throws: POSIXError.self) {
    try Recovery.replace(u, bytes: Data([255])) { throw POSIXError(.ENOSPC) }
  }
  #expect(try Data(contentsOf: u) == original)
  try Recovery.replace(u, bytes: original)
  #expect(throws: DocumentError.self) { try Storage.write(Data(), to: u, expected: stamp) }
  #expect(try Data(contentsOf: u) == original)
  session = nil
  #expect(
    second.abandoned().map { $0.resolvingSymlinksInPath().path } == [
      u.resolvingSymlinksInPath().path
    ])
  let (recovered, _) = try ORAReader.read(Data(contentsOf: u))
  #expect(recovered.layers == d.layers && d.dirty)
}
@Test func oneChangedLayer() throws {
  let d = PaintDocument(30, 24)
  for _ in 0..<7 { d.addLayer() }
  let writer = ORAWriter()
  let snapshot = d.snapshotCopy()
  let saved = d.position
  d.fill([UInt8](repeating: 255, count: 720), color: Pixel(12, 80, 3, 255))
  let bytes = try writer.encode(snapshot)
  #expect(writer.encoded == 10)
  let (copy, _) = try ORAReader.read(bytes)
  #expect(copy.layers == snapshot.layers && copy.layers != d.layers)
  d.savedPosition = saved
  #expect(d.dirty)
  _ = try writer.encode(d)
  #expect(writer.encoded == 1)
  d.undo()
  #expect(!d.dirty)
}
@Test func maskedFallback() throws {
  let d = PaintDocument(10, 10)
  d.loadPixels([Pixel(100, 60, 10, 190)], width: 1, height: 1)
  d.addMask()
  d.fill([UInt8](repeating: 128, count: 100), color: Pixel(0, 0, 0, 255))
  d.onMask = false
  d.addLayer()
  d.toggleClip()
  d.fill([UInt8](repeating: 255, count: 100), color: Pixel(100, 120, 150, 255))
  let bytes = try ORAWriter().encode(d)
  let (flat, _) = try ORAReader.read(bytes, ignoreExtensions: true)
  let expected = d.flattened(transparent: false)
  let actual = flat.flattened(transparent: true)
  let match = actual.indices.allSatisfy { i in
    (0..<4).allSatisfy { abs(Int(expected[i][$0]) - Int(actual[i][$0])) <= 1 }
  }
  #expect(match)
}
