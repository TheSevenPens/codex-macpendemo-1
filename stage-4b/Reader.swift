import Core
import Foundation

package enum ORAReader {
  package static func read(_ data: Data, free: Int = Painter.limit, ignoreExtensions: Bool = false)
    throws -> (PaintDocument, [String])
  {
    let files = try Archive.unpack(data)
    guard let xml = files["stack.xml"], xml.count < 8 * 1024 * 1024,
      let text = String(data: xml, encoding: .utf8), !text.contains("<!DOCTYPE"),
      !text.contains("<!ENTITY"), !text.utf8.contains(0)
    else { throw Archive.bad }
    let document = try XMLDocument(xmlString: text, options: [.nodeLoadExternalEntitiesNever])
    func value(_ node: XMLElement, _ name: String) -> String? {
      node.attribute(forName: name)?.stringValue
    }
    func ext(_ node: XMLElement) -> [String: String] {
      var result = [String: String]()
      if !ignoreExtensions {
        for attr in node.attributes ?? [] where attr.uri == namespace {
          if let name = attr.localName, let v = attr.stringValue { result[name] = v }
        }
      }
      return result
    }
    guard let root = document.rootElement(), root.name == "image",
      let w = Int(value(root, "w") ?? ""), let h = Int(value(root, "h") ?? ""),
      let stack = root.elements(forName: "stack").first
    else { throw Archive.bad }
    try Images.validate(w, h, free)
    var notes = [String]()
    var nodes = [PaintDocument.Layer]()
    var paper = Pixel(repeating: 255)
    var visible = false
    var used = w * h * 4
    if let v = ext(root)["version"], v != "1" { notes.append("Newer document version " + v) }
    func read(_ key: String?) throws -> Data {
      guard let key, let bytes = files[key] else {
        throw DocumentError.invalid("Missing layer file.")
      }
      return bytes
    }
    func parse(_ stack: XMLElement, _ parent: UUID?, _ depth: Int) throws {
      guard depth <= 64 else { throw Archive.bad }
      for case let element as XMLElement in (stack.children ?? []).reversed() {
        guard element.name == "stack" || element.name == "layer" else {
          notes.append("Skipped unsupported element " + (element.name ?? ""))
          continue
        }
        var extra = ext(element)
        let type = extra["type"] ?? "paint"
        let title = value(element, "name") ?? "Layer"
        let shown = value(element, "visibility") != "hidden"
        let src = value(element, "src")
        if type == "paper" {
          guard let hex = extra["color"], hex.count == 7,
            let rgb = UInt32(hex.dropFirst(), radix: 16)
          else { throw Archive.bad }
          _ = try read(src)
          paper = Pixel(UInt8(rgb >> 16), UInt8(rgb >> 8 & 255), UInt8(rgb & 255), 255)
          visible = shown
          continue
        }
        let group = element.name == "stack"
        var l = PaintDocument.node(title)
        var conflict: PaintDocument.Layer?
        if group {
          l.group = true
          l.isolated = value(element, "isolation") != "auto"
          try parse(element, l.id, depth + 1)
        } else {
          guard let x = Int(value(element, "x") ?? "0"), let y = Int(value(element, "y") ?? "0"),
            (-10_000_000...10_000_000).contains(x), (-10_000_000...10_000_000).contains(y)
          else { throw Archive.bad }
          let fallback = try read(src)
          let changed = extra["src-crc"].map { $0.lowercased() != checksum(fallback) } ?? false
          if type == "vector" && extra["engine"] == "studio-1" {
            let paths = try JSONDecoder().decode([InkPath].self, from: read(extra["data"]))
            guard let node = PaintDocument.vectorNode(title, paths, w, h) else { throw Archive.bad }
            l = node
            extra["data"] = nil
            extra["engine"] = nil
            if changed {
              let (plane, _) = try Raster(fallback).place(w, h, x, y)
              conflict = PaintDocument.node(title + " · external edit", pixels: plane, width: w)
              conflict?.visible = false
              conflict?.parent = parent
              notes.append("Kept edited vector fallback as a hidden pixel layer.")
            }
          } else if type == "adjustment" {
            guard let json = extra["adjust"],
              let obj = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
              let kind = obj["kind"] as? String, ["invert", "levels", "hsl"].contains(kind)
            else { throw Archive.bad }
            var adj = Adjustment(kind == "invert" ? .invert : kind == "levels" ? .levels : .hsl)
            if let list = obj["values"] as? [Double] {
              adj.values = list
            } else if kind == "hsl" {
              adj.values = ["hue", "saturation", "lightness"].compactMap { obj[$0] as? Double }
            }
            guard adj.values.count == Adjustment(adj.kind).values.count,
              adj.values.allSatisfy({ $0.isFinite && abs($0) <= 10000 })
            else { throw Archive.bad }
            l.adjustment = adj
          } else {
            let unknown = type != "paint"
            if changed && !unknown {
              notes.append(title + " was changed externally. Using its visible pixels.")
              for key in ["mask", "pixels", "clip", "visible", "mask-enabled"] { extra[key] = nil }
            }
            let bytes = try !unknown && extra["pixels"] != nil ? read(extra["pixels"]) : fallback
            let (plane, lost) = try Raster(bytes).place(w, h, x, y)
            if lost > 0 {
              notes.append(title + " lost " + String(lost) + " pixels outside the canvas.")
            }
            l = PaintDocument.node(title, pixels: plane, width: w)
            if unknown, let src {
              notes.append("Preserved " + type + " as a locked layer.")
              l.extensions = extra
              l.preservedSource = (src, x, y)
              l.attachments[src] = fallback
              for path in extra.values {
                if let asset = files[path] { l.attachments[path] = asset }
              }
              if let path = extra["data"], files[path] == nil { throw Archive.bad }
              l.locked = true
              if changed {
                conflict = PaintDocument.node(title + " · external edit", pixels: plane, width: w)
                conflict?.visible = false
                conflict?.parent = parent
                notes.append("Kept the external edit on a hidden layer.")
              }
            }
          }
        }
        l.reference = extra.removeValue(forKey: "reference") == "true"
        l.parent = parent
        l.visible = extra["visible"].flatMap(Bool.init) ?? shown
        guard let alpha = Double(value(element, "opacity") ?? "1"), (0...1).contains(alpha) else {
          throw Archive.bad
        }
        l.opacity = alpha
        l.locked = l.locked || extra["locked"] == "true"
        l.alphaLock = extra["alpha-lock"] == "true"
        l.clipped = extra["clip"] == "true"
        let op = value(element, "composite-op") ?? "svg:src-over"
        if let custom = extra["blend"].flatMap(Blend.init(rawValue:)) {
          l.blend = custom
        } else if let mode = modes.first(where: { "svg:" + $0.value == op })?.key {
          l.blend = mode
        } else {
          notes.append(title + " uses unsupported " + op + ". Showing Normal.")
        }
        if let path = extra["mask"] {
          let mask = try Raster(read(path))
          guard mask.w == w, mask.h == h else { throw Archive.bad }
          l.mask = CoverageMask(
            layerBytes: mask.pixels.map { $0.x }, width: w,
            enabled: extra["mask-enabled"] != "false")
        }
        for (k, v) in extra
        where ![
          "type", "blend", "alpha-lock", "locked", "mask", "mask-enabled", "pixels", "src-crc",
          "clip", "visible", "adjust",
        ].contains(k) {
          l.extensions[k] = v
          if let bytes = files[v] { l.attachments[v] = bytes }
        }
        used += l.payloadBytes + (conflict?.payloadBytes ?? 0)
        guard used <= free, nodes.count < 4096 else {
          throw DocumentError.invalid("Not enough space for all layers. Close a document first.")
        }
        nodes.append(l)
        if let conflict { nodes.append(conflict) }
      }
    }
    try parse(stack, nil, 0)
    guard !nodes.isEmpty else {
      throw DocumentError.invalid("No supported layers in this document.")
    }
    let d = PaintDocument(w, h)
    d.initialize(
      nodes, paper: paper, visible: visible,
      selected: nodes.lastIndex(where: { $0.paintable && !$0.locked }) ?? 0)
    return (d, notes)
  }
}
