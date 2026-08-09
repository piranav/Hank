import AppKit
import Foundation

@MainActor
public final class ApplicationIconCache {
  private let memoryCache = NSCache<NSString, NSImage>()
  private let directory: URL

  public init(directory: URL) {
    self.directory = directory
    memoryCache.countLimit = 256
  }

  public func icon(for bundleURL: URL, pointSize: CGFloat = 32) -> NSImage {
    let pixelSize = max(1, Int((pointSize * 2).rounded()))
    let key = cacheKey(for: bundleURL, pixelSize: pixelSize)
    if let cached = memoryCache.object(forKey: key) {
      return cached
    }

    let fileURL = cacheURL(for: bundleURL, pixelSize: pixelSize)
    if let diskImage = NSImage(contentsOf: fileURL),
      diskImage.representations.contains(where: {
        $0.pixelsWide == pixelSize && $0.pixelsHigh == pixelSize
      })
    {
      diskImage.size = NSSize(width: pointSize, height: pointSize)
      memoryCache.setObject(diskImage, forKey: key)
      return diskImage
    }

    let image = NSWorkspace.shared.icon(forFile: bundleURL.path)
    image.size = NSSize(width: pointSize, height: pointSize)
    memoryCache.setObject(image, forKey: key)
    persist(image: image, to: fileURL, pointSize: pointSize, pixelSize: pixelSize)
    return image
  }

  private func cacheKey(for bundleURL: URL, pixelSize: Int) -> NSString {
    "\(bundleURL.standardizedFileURL.path)#\(pixelSize)" as NSString
  }

  private func cacheURL(for bundleURL: URL, pixelSize: Int) -> URL {
    let key = StablePathHash.hex(bundleURL.standardizedFileURL.path)
    return directory.appending(path: "\(key)-\(pixelSize).png")
  }

  private func persist(image: NSImage, to url: URL, pointSize: CGFloat, pixelSize: Int) {
    guard
      let representation = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
      ),
      let graphicsContext = NSGraphicsContext(bitmapImageRep: representation)
    else {
      return
    }

    representation.size = NSSize(width: pointSize, height: pointSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = graphicsContext
    graphicsContext.imageInterpolation = .high
    image.draw(
      in: NSRect(x: 0, y: 0, width: pointSize, height: pointSize),
      from: .zero,
      operation: .copy,
      fraction: 1
    )
    graphicsContext.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = representation.representation(using: .png, properties: [:]) else {
      return
    }
    Task.detached(priority: .utility) {
      try? FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try? pngData.write(to: url, options: .atomic)
    }
  }
}
