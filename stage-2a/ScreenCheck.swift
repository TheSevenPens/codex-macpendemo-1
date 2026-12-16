import Cocoa
import Core
import ScreenCaptureKit

extension Studio {
  // Request only this process's test window. No desktop or other application capture.
  func screenCheck() async {
    let page = PaintDocument(300, 200)
    var pattern = [Pixel]()
    for y in 0..<200 {
      for x in 0..<300 {
        pattern.append(
          x == 0 || x == 299 || y == 0 || y == 199
            ? Pixel(255, 0, 255, 255)
            : (x + y) % 2 == 0 ? Pixel(repeating: 255) : Pixel(0, 0, 0, 255))
      }
    }
    page.loadPixels(pattern, width: 300, height: 200)
    model.add(page)
    surface.fit()
    run("view.actual")
    shell.refresh()
    surface.tick()
    try? await Task.sleep(for: .milliseconds(300))
    do {
      let own = try await SCShareableContent.currentProcess
      guard let win = own.windows.first(where: { Int($0.windowID) == shell.window.windowNumber })
      else {
        print("V9 unavailable: own window absent")
        return
      }
      let filter = SCContentFilter(desktopIndependentWindow: win)
      let config = SCStreamConfiguration()
      config.colorSpaceName = CGColorSpace.sRGB
      config.ignoreShadowsSingleWindow = true
      config.showsCursor = false
      config.width = Int(win.frame.width * surface.scale)
      config.height = Int(win.frame.height * surface.scale)
      let result = try await SCScreenshotManager.captureImage(
        contentFilter: filter, configuration: config)
      let w = result.width
      let h = result.height
      var pixels = [Pixel](repeating: .zero, count: w * h)
      pixels.withUnsafeMutableBytes { data in
        let c = CGContext(
          data: data.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
          space: CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.draw(result, in: CGRect(x: 0, y: 0, width: w, height: h))
      }
      let capture = NSBitmapImageRep(cgImage: result)
      try capture.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: ".cache/Studio-V9.png"))
      guard let p = pixels.firstIndex(where: { $0.x > 240 && $0.y < 16 && $0.z > 240 }),
        p % w + 300 <= w, p / w + 200 <= h
      else {
        NSLog("FAILED V9 marker")
        exit(1)
      }
      var errors = 0
      for i in pattern.indices where pixels[p + i / 300 * w + i % 300] != pattern[i] { errors += 1 }
      print("V9 own window 300 × 200 pixel mismatches", errors, "border", pixels[p])
      if errors > 0 { exit(1) }
    } catch { print("V9 unavailable", error) }
  }
}
