import Core
import Foundation

let namespace = "https://docs.sevenpens.com/ns/pen-web-app/1"
let modes: [Blend: String] = [
  .normal: "src-over", .multiply: "multiply", .darken: "darken", .burn: "color-burn",
  .screen: "screen", .lighten: "lighten", .dodge: "color-dodge", .add: "plus", .overlay: "overlay",
  .soft: "soft-light", .hard: "hard-light", .difference: "difference", .hue: "hue",
  .saturation: "saturation", .color: "color", .luminosity: "luminosity",
]
func checksum(_ data: Data) -> String { String(format: "%08x", Archive.crc(data)) }
private func attrs(_ a: [String: String]) -> String {
  a.keys.sorted().map { key in
    let value = a[key]!.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(
      of: "<", with: "&lt;"
    ).replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
      .replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\r", with: "&#13;")
      .replacingOccurrences(of: "\t", with: "&#9;")
    return " " + key + "=\"" + value + "\""
  }.joined()
}

// The encoding queue owns one cache per document. A snapshot shares immutable
// tile storage with its live document until the next edit.
package final class ORAWriter {
  struct Cache {
    let version: UUID, mask: CoverageMask?, x: Int, y: Int, original: Data, maskPNG: Data?
  }
  var cache = [UUID: Cache]()
  package private(set) var encoded = 0
  package init() {}
  package func encode(_ d: PaintDocument, progress: (Int) -> Void = { _ in }) throws -> Data {
    let w = d.width
    let h = d.height
    let layers = d.layers
    var files = ["mimetype": Archive.mime]
    for l in layers { for (key, value) in l.attachments { files[key] = value } }
    func put(_ name: String, _ data: Data) -> String {
      var path = "data/" + name + ".png"
      while files[path] != nil { path = "data/_" + path.dropFirst(5) }
      files[path] = data
      return path
    }
    encoded = 0
    var done = 0
    cache = cache.filter { key, _ in layers.contains { $0.id == key } }
    func children(_ parent: UUID?) throws -> String {
      var text = ""
      let siblings = layers.indices.filter { layers[$0].parent == parent }
      for i in siblings.reversed() {
        let l = layers[i]
        let id = String(i)
        var a = [
          "name": l.name, "opacity": String(l.opacity),
          "visibility": l.visible ? "visible" : "hidden",
          "composite-op": "svg:" + (modes[l.blend] ?? "difference"),
        ]
        for (k, v) in l.extensions { a["pw:" + k] = v }
        if l.reference { a["pw:reference"] = "true" }
        if l.locked { a["pw:locked"] = "true" }
        if l.alphaLock { a["pw:alpha-lock"] = "true" }
        if l.clipped { a["pw:clip"] = "true" }
        if l.blend == .exclusion || l.blend == .add { a["pw:blend"] = l.blend.rawValue }
        var mask: [UInt8]?
        let cached: Cache
        if let old = cache[l.id], old.version == l.version, old.mask == l.mask {
          cached = old
        } else {
          var maskPNG: Data?
          if let bytes = d.maskBytes(i) {
            mask = bytes
            maskPNG = try Raster(bytes.map { Pixel($0, $0, $0, 255) }, w).png()
          }
          var x = 0
          var y = 0
          var original = Data()
          if !l.group {
            encoded += 1
            if l.adjustment != nil {
              original = try Raster([.zero], 1).png()
            } else {
              let plane = d.planeAt(i)
              var right = 0
              var bottom = 0
              x = w
              y = h
              for k in plane.indices where plane[k].w > 0 {
                x = min(x, k % w)
                y = min(y, k / w)
                right = max(right, k % w + 1)
                bottom = max(bottom, k / w + 1)
              }
              if right == 0 {
                x = 0
                y = 0
                right = 1
                bottom = 1
              }
              var cropped = [Pixel]()
              for r in y..<bottom { cropped.append(contentsOf: plane[r * w + x..<r * w + right]) }
              original = try Raster(cropped, right - x).png()
            }
          }
          cached = Cache(
            version: l.version, mask: l.mask, x: x, y: y, original: original, maskPNG: maskPNG)
          cache[l.id] = cached
        }
        if let bytes = cached.maskPNG {
          a["pw:mask"] = put("mask-" + id, bytes)
          if l.mask?.enabled == false { a["pw:mask-enabled"] = "false" }
        }
        if l.group {
          a["isolation"] = l.isolated ? "isolate" : "auto"
          text += "<stack" + attrs(a) + ">" + (try children(l.id)) + "</stack>"
        } else {
          a["x"] = String(cached.x)
          a["y"] = String(cached.y)
          var fallback = cached.original
          if let adj = l.adjustment {
            a["pw:type"] = "adjustment"
            var config: [String: Any] = [
              "kind": adj.kind == .invert ? "invert" : adj.kind == .hsl ? "hsl" : "levels",
              "values": adj.values,
            ]
            if adj.kind == .hsl {
              config["hue"] = adj.values[0]
              config["saturation"] = adj.values[1]
              config["lightness"] = adj.values[2]
            }
            a["pw:adjust"] = String(
              decoding: try JSONSerialization.data(withJSONObject: config, options: .sortedKeys),
              as: UTF8.self)
          } else if let source = l.preservedSource, let saved = l.attachments[source.file] {
            a["x"] = String(source.x)
            a["y"] = String(source.y)
            a["src"] = source.file
            a["pw:src-crc"] = checksum(saved)
          } else if l.mask != nil || l.clipped {
            a["pw:pixels"] = put("pixels-" + id, cached.original)
            var image = try Raster(cached.original)
            let own = l.mask?.enabled == true ? (mask ?? d.maskBytes(i)) : nil
            var clip: [Pixel]?
            var clipMask: [UInt8]?
            if l.clipped, let b = siblings.last(where: { $0 < i && !layers[$0].clipped }) {
              let base = layers[b]
              a["pw:visible"] = String(l.visible)
              if !base.visible { a["visibility"] = "hidden" }
              if base.group {
                let isolated = d.snapshotCopy()
                var nodes = layers
                for j in nodes.indices where nodes[j].parent == base.parent {
                  nodes[j].visible = j == b
                }
                nodes[b].opacity = 1
                isolated.initialize(nodes, paper: d.paper, visible: false)
                clip = isolated.flattened(transparent: true)
              } else {
                clip = d.planeAt(b)
                if base.mask?.enabled == true { clipMask = d.maskBytes(b) }
              }
            }
            for k in image.pixels.indices {
              let j = (k / image.w + cached.y) * w + cached.x + k % image.w
              let weight = Int(own?[j] ?? 255) * Int(clip?[j].w ?? 255) * Int(clipMask?[j] ?? 255)
              for c in 0..<4 {
                image.pixels[k][c] = UInt8(
                  (Int(image.pixels[k][c]) * weight + 8_290_687) / 16_581_375)
              }
            }
            fallback = try image.png()
            a["pw:src-crc"] = checksum(fallback)
          }
          if let ink = l.ink {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            var path = "data/vector-" + id + ".json"
            while files[path] != nil { path = "data/_" + path.dropFirst(5) }
            files[path] = try encoder.encode(ink)
            a["pw:type"] = "vector"
            a["pw:engine"] = "studio-1"
            a["pw:data"] = path
            a["pw:src-crc"] = checksum(fallback)
          }
          if a["src"] == nil { a["src"] = put("layer-" + id, fallback) }
          text += "<layer" + attrs(a) + "/>"
        }
        done += 1
        progress(done * 75 / layers.count)
      }
      return text
    }
    var stack = try children(nil)
    let paper = d.paper
    let color = String(format: "#%02x%02x%02x", Int(paper.x), Int(paper.y), Int(paper.z))
    let paperPath = put("paper", try Raster(Array(repeating: paper, count: w * h), w).png())
    stack +=
      "<layer"
      + attrs([
        "name": "Paper", "pw:type": "paper", "pw:color": color,
        "visibility": d.showPaper ? "visible" : "hidden", "src": paperPath,
      ]) + "/>"
    let xml =
      "<image"
      + attrs([
        "w": String(w), "h": String(h), "version": "0.0.6", "xmlns:pw": namespace,
        "pw:version": "1",
      ]) + "><stack>" + stack + "</stack></image>"
    files["stack.xml"] = Data(xml.utf8)
    let merged = Raster(d.flattened(transparent: !d.showPaper), w)
    files["mergedimage.png"] = try merged.png()
    files["Thumbnails/thumbnail.png"] = try merged.png(true)
    progress(95)
    return try Archive.pack(files)
  }
}
