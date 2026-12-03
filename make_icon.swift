import AppKit
import Foundation

func renderIcon(size: Int) -> NSImage {
  let s = CGFloat(size)
  let img = NSImage(size: NSSize(width: s, height: s))
  img.lockFocus()
  defer { img.unlockFocus() }

  let ctx = NSGraphicsContext.current!.cgContext
  ctx.setAllowsAntialiasing(true)
  ctx.interpolationQuality = .high

  // 1. macOS Big Sur / Sequoia squircle margin (~10% padding)
  let inset = s * 0.08
  let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
  let radius = rect.width * 0.225
  let bgPath = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

  ctx.saveGState()
  ctx.addPath(bgPath)
  ctx.clip()

  // Deep obsidian-to-indigo gradient background
  let colorSpace = CGColorSpaceCreateDeviceRGB()
  let colors = [
    CGColor(red: 0.09, green: 0.11, blue: 0.18, alpha: 1.0),
    CGColor(red: 0.15, green: 0.22, blue: 0.38, alpha: 1.0),
    CGColor(red: 0.08, green: 0.42, blue: 0.68, alpha: 1.0),
  ] as CFArray
  let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.55, 1.0])!
  ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: rect.minX, y: rect.minY),
    end: CGPoint(x: rect.maxX, y: rect.maxY),
    options: []
  )

  // Subtle top specular highlight
  let glowColors = [
    CGColor(red: 0.45, green: 0.80, blue: 1.0, alpha: 0.28),
    CGColor(red: 0.45, green: 0.80, blue: 1.0, alpha: 0.0),
  ] as CFArray
  let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0])!
  ctx.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: s * 0.5, y: s * 0.78),
    startRadius: 0,
    endCenter: CGPoint(x: s * 0.5, y: s * 0.78),
    endRadius: s * 0.52,
    options: []
  )
  ctx.restoreGState()

  // Subtle rim border
  ctx.saveGState()
  ctx.addPath(bgPath)
  ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
  ctx.setLineWidth(max(1, s * 0.012))
  ctx.strokePath()
  ctx.restoreGState()

  // 2. Display bezel
  let monW = s * 0.60
  let monH = s * 0.40
  let monX = (s - monW) / 2
  let monY = s * 0.36
  let monRect = CGRect(x: monX, y: monY, width: monW, height: monH)
  let monPath = CGPath(roundedRect: monRect, cornerWidth: s * 0.045, cornerHeight: s * 0.045, transform: nil)

  ctx.saveGState()
  ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.05, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
  ctx.addPath(monPath)
  ctx.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.96))
  ctx.fillPath()
  ctx.restoreGState()

  // Inner dark screen
  let screenInset = s * 0.028
  let screenRect = monRect.insetBy(dx: screenInset, dy: screenInset)
  let screenPath = CGPath(roundedRect: screenRect, cornerWidth: s * 0.024, cornerHeight: s * 0.024, transform: nil)
  ctx.saveGState()
  ctx.addPath(screenPath)
  ctx.clip()
  let scrColors = [
    CGColor(red: 0.07, green: 0.10, blue: 0.17, alpha: 1.0),
    CGColor(red: 0.12, green: 0.28, blue: 0.48, alpha: 1.0),
  ] as CFArray
  let scrGrad = CGGradient(colorsSpace: colorSpace, colors: scrColors, locations: [0.0, 1.0])!
  ctx.drawLinearGradient(
    scrGrad,
    start: CGPoint(x: screenRect.minX, y: screenRect.minY),
    end: CGPoint(x: screenRect.maxX, y: screenRect.maxY),
    options: []
  )

  // Control Center brightness pill inside screen
  let pillW = screenRect.width * 0.72
  let pillH = screenRect.height * 0.26
  let pillX = screenRect.midX - pillW / 2
  let pillY = screenRect.midY - pillH / 2
  let pillRect = CGRect(x: pillX, y: pillY, width: pillW, height: pillH)
  let pillBg = CGPath(roundedRect: pillRect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)
  ctx.addPath(pillBg)
  ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.22))
  ctx.fillPath()

  let fillRect = CGRect(x: pillX, y: pillY, width: pillW * 0.68, height: pillH)
  let fillPath = CGPath(roundedRect: fillRect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)
  ctx.addPath(fillPath)
  ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.96))
  ctx.fillPath()
  ctx.restoreGState()

  // 3. Monitor stand neck + base
  let neckW = s * 0.12
  let neckH = s * 0.10
  let neckRect = CGRect(x: (s - neckW) / 2, y: monY - neckH + s * 0.01, width: neckW, height: neckH)
  ctx.setFillColor(CGColor(red: 0.85, green: 0.90, blue: 0.96, alpha: 0.92))
  ctx.fill(neckRect)

  let baseW = s * 0.30
  let baseH = s * 0.036
  let baseRect = CGRect(x: (s - baseW) / 2, y: monY - neckH - baseH * 0.3, width: baseW, height: baseH)
  let basePath = CGPath(roundedRect: baseRect, cornerWidth: baseH / 2, cornerHeight: baseH / 2, transform: nil)
  ctx.addPath(basePath)
  ctx.setFillColor(CGColor(red: 0.92, green: 0.95, blue: 1.0, alpha: 0.96))
  ctx.fillPath()

  return img
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.removeItem(at: iconsetURL)
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
  ("icon_16x16.png", 16),
  ("icon_16x16@2x.png", 32),
  ("icon_32x32.png", 32),
  ("icon_32x32@2x.png", 64),
  ("icon_128x128.png", 128),
  ("icon_128x128@2x.png", 256),
  ("icon_256x256.png", 256),
  ("icon_256x256@2x.png", 512),
  ("icon_512x512.png", 512),
  ("icon_512x512@2x.png", 1024),
]

for (name, px) in specs {
  let image = renderIcon(size: px)
  guard let tiff = image.tiffRepresentation,
        let rep = NSBitmapImageRep(data: tiff),
        let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode \(name)")
  }
  try png.write(to: iconsetURL.appendingPathComponent(name))
}
print("Generated iconset at \(iconsetURL.path)")
