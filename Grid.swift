import AppKit
import ImageIO

func captureDates(_ shots: [Shot]) -> [String: String] {
  let format = DateFormatter()
  format.locale = Locale(identifier: "en_US_POSIX")
  format.dateFormat = "yyyy:MM:dd HH:mm:ss"
  return Dictionary(
    uniqueKeysWithValues: shots.map { shot in
      autoreleasepool { () -> (String, String) in
        let url = shot.file
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let meta = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let exif = meta[kCGImagePropertyExifDictionary] as? [CFString: Any],
          let date = exif[kCGImagePropertyExifDateTimeOriginal] as? String, !date.isEmpty
        {
          return (shot.id, date)
        }
        let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey])
          .contentModificationDate
        return (shot.id, modified.map { format.string(from: $0) } ?? "")
      }
    })
}

final class PhotoGrid: NSView {
  override var isFlipped: Bool { true }
  override var acceptsFirstResponder: Bool { true }
  weak var review: Review?
  var width: CGFloat = 226
  var columns = 1
  var cell: CGFloat = 226
  var height: CGFloat { floor(cell * 0.78) + 26 }
  private let cache = NSCache<NSURL, NSImage>()
  private let workers = OperationQueue()
  private var pending = [URL: BlockOperation]()
  private var failed = Set<URL>()
  override init(frame: NSRect) {
    super.init(frame: frame)
    cache.totalCostLimit = 150 * 1024 * 1024
    workers.maxConcurrentOperationCount = 3
    workers.qualityOfService = .userInitiated
  }
  required init?(coder: NSCoder) { fatalError() }
  func resizeGrid() {
    guard let scroll = enclosingScrollView, let review = review else { return }
    let viewport = scroll.contentSize
    columns = max(1, Int(viewport.width / width))
    cell = floor(viewport.width / CGFloat(columns))
    let rows = (review.files.count + columns - 1) / columns
    setFrameSize(
      NSSize(width: viewport.width, height: max(viewport.height, height * CGFloat(rows))))
    needsDisplay = true
  }
  func box(_ i: Int) -> NSRect {
    NSRect(
      x: CGFloat(i % columns) * cell, y: CGFloat(i / columns) * height, width: cell, height: height)
  }
  func reveal(_ i: Int) {
    resizeGrid()
    scrollToVisible(box(i))
    needsDisplay = true
  }
  func stop() {
    workers.cancelAllOperations()
    pending.removeAll()
  }
  private func fetch(_ url: URL) {
    guard pending[url] == nil, !failed.contains(url) else { return }
    let op = BlockOperation()
    op.addExecutionBlock { [weak self, weak op] in
      guard op?.isCancelled == false else { return }
      let thumb: CGImage? = autoreleasepool {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(
          src, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 640,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
          ] as CFDictionary)
      }
      DispatchQueue.main.async { [weak self, weak op] in
        guard let self = self, let op = op, self.pending[url] === op else { return }
        self.pending[url] = nil
        if let thumb = thumb {
          let image = NSImage(
            cgImage: thumb, size: NSSize(width: thumb.width, height: thumb.height))
          self.cache.setObject(image, forKey: url as NSURL, cost: thumb.bytesPerRow * thumb.height)
        } else {
          self.failed.insert(url)
        }
        self.needsDisplay = true
      }
    }
    pending[url] = op
    workers.addOperation(op)
  }
  override func draw(_ rect: NSRect) {
    NSColor(white: 0.075, alpha: 1).setFill()
    rect.fill()
    guard let r = review, !r.files.isEmpty else { return }
    let first = max(0, Int(visibleRect.minY / height) * columns)
    let last = min(r.files.count, (Int(visibleRect.maxY / height) + 1) * columns)
    guard first < last else { return }
    let visible = Set(r.files[first..<last].map { $0.file })
    for (url, op) in pending where !visible.contains(url) {
      op.cancel()
      pending[url] = nil
    }
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byTruncatingMiddle
    for i in first..<last {
      let shot = r.files[i]
      let url = shot.file
      let frame = box(i).insetBy(dx: 6, dy: 6)
      let selected = i == r.index
      let path = NSBezierPath(roundedRect: frame, xRadius: 5, yRadius: 5)
      (selected ? NSColor.systemTeal.withAlphaComponent(0.24) : NSColor(white: 0.13, alpha: 1))
        .setFill()
      path.fill()
      if let t = r.picks[shot.id] {
        r.color(t).setStroke()
        path.lineWidth = 4
        path.stroke()
      }
      if selected {
        let ring = NSBezierPath(roundedRect: frame.insetBy(dx: -4, dy: -4), xRadius: 9, yRadius: 9)
        NSColor.white.setStroke()
        ring.lineWidth = 2
        ring.stroke()
      }
      let area = NSRect(
        x: frame.minX + 7, y: frame.minY + 7, width: frame.width - 14, height: frame.height - 35)
      if let image = cache.object(forKey: url as NSURL) {
        let scale = min(area.width / image.size.width, area.height / image.size.height)
        let w = image.size.width * scale
        let h = image.size.height * scale
        image.draw(
          in: NSRect(x: area.midX - w / 2, y: area.midY - h / 2, width: w, height: h), from: .zero,
          operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
      } else if failed.contains(url) {
        ("No preview" as NSString).draw(
          at: NSPoint(x: area.minX, y: area.midY),
          withAttributes: [.foregroundColor: NSColor.lightGray])
      } else {
        fetch(url)
      }
      let tier = r.picks[shot.id]
      let color = tier.map(r.color) ?? NSColor.lightGray
      let y = frame.maxY - 21
      (url.lastPathComponent as NSString).draw(
        in: NSRect(x: frame.minX + 8, y: y, width: max(15, frame.width - 64), height: 17),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white,
          .paragraphStyle: style,
        ])
      ((tier?.rawValue ?? "—") as NSString).draw(
        at: NSPoint(x: frame.maxX - 45, y: y),
        withAttributes: [
          .font: NSFont.systemFont(ofSize: 11, weight: .semibold), .foregroundColor: color,
        ])
    }
  }
  override func mouseDown(with e: NSEvent) {
    guard let r = review, !r.busy else { return }
    let p = convert(e.locationInWindow, from: nil)
    let col = Int(p.x / cell)
    let i = Int(p.y / height) * columns + col
    guard col < columns, r.files.indices.contains(i) else { return }
    r.index = i
    if e.clickCount == 2 { r.setGrid(false) } else { r.show() }
  }
  override func keyDown(with e: NSEvent) {
    guard let r = review, !r.busy else { return }
    switch e.keyCode {
    case 125, 126:
      if !r.files.isEmpty {
        r.index = max(0, min(r.files.count - 1, r.index + (e.keyCode == 125 ? columns : -columns)))
        r.show()
      }
    case 49, 36, 76: r.setGrid(false)
    case 53: r.setGrid(false)
    default: r.viewer.keyDown(with: e)
    }
  }
}
