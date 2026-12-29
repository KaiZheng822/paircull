import AppKit
import ImageIO
import QuartzCore

func decode(_ url: URL) -> CGImage? {
  guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
    let meta = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
    let w = meta[kCGImagePropertyPixelWidth] as? Int,
    let h = meta[kCGImagePropertyPixelHeight] as? Int
  else { return nil }
  return CGImageSourceCreateThumbnailAtIndex(
    src, 0,
    [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: max(w, h),
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceShouldCacheImmediately: true,
    ] as CFDictionary)
}

final class Viewer: NSView {
  private let photo = CALayer()
  private var size = CGSize.zero
  private var scale: CGFloat = 1
  private var offset = CGPoint.zero
  var status: (String) -> Void = { _ in }
  var shortcut: (String) -> Bool = { _ in false }
  override var acceptsFirstResponder: Bool { true }
  private var retina: CGFloat { window?.backingScaleFactor ?? 1 }
  private var fit: CGFloat { min(bounds.width / size.width, bounds.height / size.height) }
  private var fitting = true

  override init(frame: NSRect) {
    super.init(frame: frame)
    wantsLayer = true
    layer?.backgroundColor = NSColor(calibratedWhite: 0.055, alpha: 1).cgColor
    layer?.masksToBounds = true
    layer?.addSublayer(photo)
  }
  required init?(coder: NSCoder) { fatalError() }
  func displayPhoto(_ image: CGImage?) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    photo.contents = image
    size = CGSize(width: image?.width ?? 0, height: image?.height ?? 0)
    photo.bounds = CGRect(origin: .zero, size: size)
    reset()
    CATransaction.commit()
  }
  override func layout() {
    super.layout()
    updateView()
  }
  private func updateView() {
    guard size.width > 0, bounds.width > 0, bounds.height > 0 else { return }
    if fitting { scale = fit }
    let dx = max(0, (size.width * scale - bounds.width) / 2)
    let dy = max(0, (size.height * scale - bounds.height) / 2)
    offset.x = min(dx, max(-dx, offset.x))
    offset.y = min(dy, max(-dy, offset.y))
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    photo.position = CGPoint(
      x: round((bounds.midX + offset.x) * retina) / retina,
      y: round((bounds.midY + offset.y) * retina) / retina)
    photo.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale))
    CATransaction.commit()
    status("\(Int(size.width)) × \(Int(size.height))    \(Int((scale*retina*100).rounded()))%")
  }
  func reset() {
    fitting = true
    offset = .zero
    updateView()
  }
  func zoom(_ target: CGFloat, at point: CGPoint? = nil) {
    guard size.width > 0, scale > 0 else { return }
    let next = max(fit, min(8 / retina, target))
    let p = point ?? CGPoint(x: bounds.midX, y: bounds.midY)
    let ratio = next / scale
    offset.x = offset.x * ratio + (p.x - bounds.midX) * (1 - ratio)
    offset.y = offset.y * ratio + (p.y - bounds.midY) * (1 - ratio)
    fitting = next == fit
    scale = next
    updateView()
  }
  func actual() { zoom(1 / retina) }
  func toggle(_ point: CGPoint? = nil) {
    if fitting { zoom(1 / retina, at: point) } else { reset() }
  }
  override func magnify(with e: NSEvent) {
    zoom(scale * exp(e.magnification * 0.85), at: convert(e.locationInWindow, from: nil))
  }
  override func scrollWheel(with e: NSEvent) {
    let unit: CGFloat = e.hasPreciseScrollingDeltas ? 1 : 12
    offset.x += e.scrollingDeltaX * unit
    offset.y -= e.scrollingDeltaY * unit
    updateView()
  }
  override func mouseDown(with e: NSEvent) {
    window?.makeFirstResponder(self)
    if e.clickCount == 2 { toggle(convert(e.locationInWindow, from: nil)) }
  }
  override func mouseDragged(with e: NSEvent) {
    offset.x += e.deltaX
    offset.y -= e.deltaY
    updateView()
  }
  override func keyDown(with e: NSEvent) {
    if e.modifierFlags.contains(.command) {
      super.keyDown(with: e)
      return
    }
    switch e.keyCode {
    case 123: _ = shortcut("left")
    case 124: _ = shortcut("right")
    case 53: reset()
    case 36, 76: _ = shortcut("prepare")
    default:
      let key = e.charactersIgnoringModifiers ?? ""
      switch key {
      case "z", " ": toggle()
      case "f": reset()
      case "+", "=": zoom(scale * 1.4)
      case "-": zoom(scale / 1.4)
      default: if !shortcut(key) { super.keyDown(with: e) }
      }
    }
  }
}
