#!/usr/bin/env swift
import AppKit
import Foundation

let scriptDirectory = URL(filePath: #filePath).deletingLastPathComponent()

let outputDirectory: URL
if CommandLine.arguments.count > 1 {
  outputDirectory = URL(filePath: CommandLine.arguments[1], directoryHint: .isDirectory)
} else {
  outputDirectory = scriptDirectory
    .deletingLastPathComponent()
    .appending(path: "App/Resources/Assets.xcassets/AppIcon.appiconset", directoryHint: .isDirectory)
}

let sourceURL: URL
if CommandLine.arguments.count > 2 {
  sourceURL = URL(filePath: CommandLine.arguments[2])
} else {
  sourceURL = scriptDirectory.appending(path: "HankAppIconSource.png")
}

guard let sourceImage = NSImage(contentsOf: sourceURL) else {
  throw IconGenerationError.sourceMissing(sourceURL)
}

let outputs: [(String, Int)] = [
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

try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
for (name, pixels) in outputs {
  guard let image = renderIcon(sourceImage: sourceImage, pixels: pixels) else {
    throw IconGenerationError.renderFailed(pixels)
  }
  try image.write(to: outputDirectory.appending(path: name), options: .atomic)
}

func renderIcon(sourceImage: NSImage, pixels: Int) -> Data? {
  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil,
      pixelsWide: pixels,
      pixelsHigh: pixels,
      bitsPerSample: 8,
      samplesPerPixel: 4,
      hasAlpha: true,
      isPlanar: false,
      colorSpaceName: .deviceRGB,
      bytesPerRow: 0,
      bitsPerPixel: 0
    ),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else {
    return nil
  }

  bitmap.size = NSSize(width: pixels, height: pixels)
  let size = CGFloat(pixels)
  let canvas = NSRect(x: 0, y: 0, width: size, height: size)

  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = context
  context.imageInterpolation = .high

  NSColor.clear.setFill()
  canvas.fill()

  // The approved source includes its own graphite tile, border, highlights, and shadows.
  // Clip away the source's opaque black canvas so the macOS icon retains transparent corners.
  let tileInset = size * 0.055
  let tileRect = canvas.insetBy(dx: tileInset, dy: tileInset)
  let tilePath = NSBezierPath(
    roundedRect: tileRect,
    xRadius: size * 0.19,
    yRadius: size * 0.19
  )
  tilePath.addClip()

  sourceImage.draw(
    in: canvas,
    from: .zero,
    operation: .copy,
    fraction: 1,
    respectFlipped: false,
    hints: [.interpolation: NSImageInterpolation.high]
  )

  NSGraphicsContext.restoreGraphicsState()
  return bitmap.representation(using: .png, properties: [.compressionFactor: 0.92])
}

enum IconGenerationError: LocalizedError {
  case sourceMissing(URL)
  case renderFailed(Int)

  var errorDescription: String? {
    switch self {
    case .sourceMissing(let url): "Could not load the approved Hank icon at \(url.path)."
    case .renderFailed(let pixels): "Could not render the \(pixels) px Hank icon."
    }
  }
}
