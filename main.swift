import AppKit

func alert(_ title: String, _ message: String, confirm: Bool = false) -> Bool {
  let dialog = NSAlert()
  dialog.messageText = title
  dialog.informativeText = message
  dialog.addButton(withTitle: confirm ? "Continue" : "OK")
  if confirm { dialog.addButton(withTitle: "Cancel") }
  return dialog.runModal() == .alertFirstButtonReturn
}

func choose(_ title: String) -> URL? {
  let panel = NSOpenPanel()
  panel.canChooseDirectories = true
  panel.canChooseFiles = false
  panel.prompt = title
  guard panel.runModal() == .OK, let folder = panel.url else { return nil }
  return folder
}

// Use the same visible bezel and text metrics for both states.
final class AccentButton: NSButton {
  var fillColor: NSColor? { didSet { needsDisplay = true } }

  override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
  override var intrinsicContentSize: NSSize {
    NSSize(width: ceil(attributedTitle.size().width) + 22, height: 20)
  }

  override func draw(_ dirtyRect: NSRect) {
    let bezel = bounds
    let shape = NSBezierPath(roundedRect: bezel, xRadius: 5, yRadius: 5)
    let caption = NSMutableAttributedString(attributedString: attributedTitle)
    let range = NSRange(location: 0, length: caption.length)
    if let fill = fillColor {
      fill.setFill()
      let rgb = fill.usingColorSpace(.sRGB) ?? .black
      func linear(_ x: CGFloat) -> CGFloat {
        x <= 0.04045 ? x / 12.92 : pow((x + 0.055) / 1.055, 2.4)
      }
      let brightness =
        0.2126 * linear(rgb.redComponent)
        + 0.7152 * linear(rgb.greenComponent) + 0.0722 * linear(rgb.blueComponent)
      caption.addAttribute(
        .foregroundColor, value: brightness > 0.179 ? NSColor.black : NSColor.white, range: range)
    } else {
      NSColor(white: isEnabled ? 0.23 : 0.18, alpha: 1).setFill()
      if !isEnabled {
        caption.addAttribute(
          .foregroundColor, value: NSColor.disabledControlTextColor, range: range)
      }
    }
    shape.fill()
    if isHighlighted {
      NSColor.black.withAlphaComponent(0.14).setFill()
      shape.fill()
    }
    let size = caption.size()
    caption.draw(at: NSPoint(x: bezel.midX - size.width / 2, y: bezel.midY - size.height / 2))
  }
}

final class Review: NSObject, NSWindowDelegate {
  let window = NSWindow(
    contentRect: NSRect(x: 0, y: 0, width: 1150, height: 760),
    styleMask: [.titled, .resizable, .closable, .miniaturizable], backing: .buffered, defer: false)
  let viewer = Viewer(frame: .zero)
  let title = NSTextField(labelWithString: "")
  let detail = NSTextField(labelWithString: "")
  let badge = NSTextField(labelWithString: "")
  var photoControls = [NSView]()

  let filter = NSPopUpButton()
  let sort = NSPopUpButton()
  let mode = NSSegmentedControl(
    labels: ["Grid", "Photo"], trackingMode: .selectOne, target: nil, action: nil)
  let slider = NSSlider(value: 226, minValue: 146, maxValue: 420, target: nil, action: nil)
  let direction = NSButton()
  let grid = PhotoGrid(frame: .zero)
  let scroll = NSScrollView()
  let empty = NSTextField(labelWithString: "")
  var actualNext = false
  var isGrid = true
  var selection: PhotoFilter = .all
  var pairing: PhotoFilter = .all
  let clearPairing = NSButton()
  var ordering: PhotoSort = .name
  var reverse = false
  var dates: [String: String]?
  var loadingDates = false
  var colors: [NSColor] = [.systemRed, .systemOrange, .systemBlue, .systemGreen]
  func color(_ tier: Tier) -> NSColor { colors[Tier.allCases.firstIndex(of: tier)!] }
  let catalog: Catalog
  var all: [Shot] { catalog.shots }
  let folder: URL
  let archive: URL
  let stateKey: String
  var prefs = Preferences()

  let output = fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/PairCull")
  var picks: [String: Tier]
  var files: [Shot]
  var pendingPick: String?
  var index = 0
  var reviewing: Bool { selection == .share }
  var busy = false
  var token = 0
  let queue = OperationQueue()
  var buttons = [NSButton]()
  var current: String { files.isEmpty ? "" : files[index].id }

  init(_ src: URL, _ other: URL, _ result: Catalog) throws {
    folder = src
    archive = other
    catalog = result
    files = result.shots
    let state = src.appendingPathComponent(".paircull.json")
    stateKey = "picks:" + src.resolvingSymlinksInPath().path
    let data =
      try UserDefaults.standard.data(forKey: stateKey)
      ?? (fm.fileExists(atPath: state.path) ? Data(contentsOf: state) : Data("{}".utf8))
    picks = try JSONDecoder().decode([String: Tier].self, from: data)
    if let data = UserDefaults.standard.data(forKey: "tiers"),
      let value = try? JSONDecoder().decode(Preferences.self, from: data),
      (try? value.validate()) != nil
    {
      prefs = value
    }
    super.init()
    if let stored = UserDefaults.standard.array(forKey: "outlineRGB") as? [[Double]],
      stored.count == 4, stored.allSatisfy({ $0.count == 3 })
    {
      colors = stored.map { NSColor(srgbRed: $0[0], green: $0[1], blue: $0[2], alpha: 1) }
    }
    files = ordering.arrange(all, picks: picks, dates: [:], reverse: false)
    queue.maxConcurrentOperationCount = 1
    index = files.firstIndex { picks[$0.id] == nil } ?? 0
    window.title = "PairCull  —  " + src.lastPathComponent
    window.delegate = self
    window.appearance = NSAppearance(named: .darkAqua)
    window.minSize = NSSize(width: 940, height: 480)
    if let screen = NSScreen.main?.visibleFrame {
      window.setContentSize(
        NSSize(width: min(1150, screen.width - 40), height: min(760, screen.height - 80)))
    }
    title.font = .monospacedSystemFont(ofSize: 13, weight: .medium)
    title.lineBreakMode = .byTruncatingMiddle
    title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    detail.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    detail.textColor = .secondaryLabelColor
    badge.textColor = .secondaryLabelColor
    func button(_ label: String, _ key: String, _ b: NSButton = NSButton()) -> NSButton {
      b.title = label
      b.bezelStyle = .rounded
      b.identifier = NSUserInterfaceItemIdentifier(key)
      b.target = self
      b.action = #selector(tap(_:))
      b.refusesFirstResponder = true
      return b
    }
    filter.addItems(withTitles: PhotoFilter.picks.map { $0.rawValue })
    sort.addItems(withTitles: PhotoSort.allCases.map { $0.rawValue })
    filter.toolTip = "Filter by tier"
    sort.toolTip = "Sort photos"
    mode.target = self
    mode.action = #selector(changeMode)
    filter.target = self
    filter.action = #selector(changeFilter)
    sort.target = self
    sort.action = #selector(changeSort)
    slider.target = self
    slider.action = #selector(changeSize)
    slider.widthAnchor.constraint(equalToConstant: 104).isActive = true
    slider.toolTip = "Thumbnail size"
    direction.toolTip = "Reverse sort order"
    let fit = button("Fit", "f")
    let actual = button("100%", "z")
    let openGrid = button("Open…", "open")
    let settingsGrid = button("⚙", "settings")
    settingsGrid.toolTip = "Tier colors and shortcuts"

    let top = NSStackView(views: [
      mode, filter, sort, button("↑", "reverse", direction), slider, title, NSView(), badge, detail,
      fit, actual, button("", "pair.all", clearPairing), openGrid, settingsGrid,
    ])
    buttons = Tier.allCases.enumerated().map {
      button($0.element.rawValue, "tier" + String($0.offset), AccentButton())
    }
    // Reserve all count digits so moving a pick from 10 to 9 never shifts the row.
    let tierWidth = 108 + CGFloat(max(0, String(all.count).count - 2)) * 9
    for tierButton in buttons {
      tierButton.widthAnchor.constraint(equalToConstant: tierWidth).isActive = true
    }
    let export = AccentButton()
    _ = button("Prepare batch", "prepare", export)
    export.fillColor = .controlAccentColor
    for control in buttons + [export] {
      control.heightAnchor.constraint(equalToConstant: 20).isActive = true
    }
    let bottom = NSStackView(
      views: [button("←", "left"), button("→", "right")] + buttons + [
        button("0  Clear", "0"), export,
      ])
    for row in [top, bottom] {
      row.orientation = .horizontal
      row.spacing = 10
      row.edgeInsets = NSEdgeInsets(top: 12, left: 16, bottom: 12, right: 16)
    }
    let stage = NSView()
    grid.review = self
    scroll.documentView = grid
    scroll.hasVerticalScroller = true
    scroll.backgroundColor = .black
    scroll.autohidesScrollers = true
    for layer in [viewer, scroll] as [NSView] {
      layer.translatesAutoresizingMaskIntoConstraints = false
      stage.addSubview(layer)
      NSLayoutConstraint.activate([
        layer.leftAnchor.constraint(equalTo: stage.leftAnchor),
        layer.rightAnchor.constraint(equalTo: stage.rightAnchor),
        layer.topAnchor.constraint(equalTo: stage.topAnchor),
        layer.bottomAnchor.constraint(equalTo: stage.bottomAnchor),
      ])
    }
    empty.translatesAutoresizingMaskIntoConstraints = false
    empty.textColor = .secondaryLabelColor
    stage.addSubview(empty)
    empty.centerXAnchor.constraint(equalTo: stage.centerXAnchor).isActive = true
    empty.centerYAnchor.constraint(equalTo: stage.centerYAnchor).isActive = true
    let root = NSStackView(views: [top, stage, bottom])
    root.orientation = .vertical
    root.spacing = 0
    root.alignment = .centerX
    photoControls = [fit, actual]
    root.detachesHiddenViews = false
    window.contentView = root
    for view in [stage, top] {
      view.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
    }
    viewer.shortcut = { [weak self] in self?.action($0) ?? false }
    viewer.status = { [weak self] text in
      if self?.detail.stringValue != text { self?.detail.stringValue = text }
    }
    NotificationCenter.default.addObserver(
      self, selector: #selector(updateAccent), name: NSColor.systemColorsDidChangeNotification,
      object: nil)
    window.center()
    window.makeKeyAndOrderFront(nil)
    show()
  }
  @objc func updateAccent() {
    window.contentView?.display()
  }
  func windowWillClose(_ notification: Notification) { NSApp.terminate(nil) }
  func windowShouldClose(_ sender: NSWindow) -> Bool { !busy }
  func windowDidResize(_ notification: Notification) { if isGrid { grid.resizeGrid() } }
  @objc func changeSize() {
    grid.width = slider.doubleValue
    grid.reveal(index)
    window.makeFirstResponder(grid)
  }
  @objc func changeMode() { setGrid(mode.selectedSegment == 0) }
  func setGrid(_ value: Bool) {
    isGrid = value
    show()
  }
  @objc func changeFilter() {
    selection = PhotoFilter.picks[filter.indexOfSelectedItem]
    rebuild()
  }
  @objc func changeSort() {
    ordering = PhotoSort.allCases[sort.indexOfSelectedItem]
    if ordering == .date && dates == nil && !loadingDates {
      loadingDates = true
      let shots = all
      DispatchQueue.global(qos: .userInitiated).async { [weak self] in
        let result = captureDates(shots)
        DispatchQueue.main.async { [weak self] in
          guard let self = self else { return }
          self.dates = result
          self.loadingDates = false
          if self.ordering == .date { self.rebuild(keepCurrent: true) }
        }
      }
    }
    rebuild()
  }
  func rebuild(keepCurrent: Bool = false) {
    let old = current
    let matches = all.filter {
      (keepCurrent && $0.id == old)
        || (selection.matches($0, picks[$0.id]) && pairing.matches($0, nil))
    }
    files = ordering.arrange(matches, picks: picks, dates: dates ?? [:], reverse: reverse)
    index = files.firstIndex { $0.id == old } ?? 0
    show()
  }
  func refresh() {
    let shot = files.isEmpty ? nil : files[index]
    title.stringValue =
      shot.map { "\(index+1) / \(files.count)    " + $0.file.lastPathComponent } ?? "0 photos"
    for control in photoControls { control.isHidden = isGrid }

    if isGrid { title.stringValue = files.isEmpty ? "0 photos" : "\(index+1) / \(files.count)" }
    title.toolTip = shot.map { $0.status + " · " + $0.file.path }
    clearPairing.isHidden = pairing == .all
    clearPairing.title = pairing.rawValue + "  ×"
    clearPairing.toolTip = "Clear pairing filter"
    filter.selectItem(at: PhotoFilter.picks.firstIndex(of: selection) ?? 0)
    direction.title = reverse ? "↓" : "↑"
    mode.selectedSegment = isGrid ? 0 : 1
    slider.isHidden = !isGrid
    badge.stringValue = ""
    if !isGrid, let pick = picks[current], !prefs.active.contains(pick) {
      badge.stringValue = pick.rawValue + " (disabled)"
    }
    for (i, t) in Tier.allCases.enumerated() {
      let count = all.filter { picks[$0.id] == t }.count
      buttons[i].isHidden = !prefs.active.contains(t)
      buttons[i].isEnabled = !busy && shot != nil && (t == .skip || shot?.source(t) != nil)
      let label = "\(prefs.key(t).uppercased())   \(t.rawValue)   \(count)"
      let text = NSMutableAttributedString(
        string: label,
        attributes: [
          .foregroundColor: NSColor.labelColor,
          .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
        ])
      text.addAttributes(
        [.foregroundColor: color(t), .font: NSFont.systemFont(ofSize: 13, weight: .semibold)],
        range: (label as NSString).range(of: t.rawValue))
      let selected = !isGrid && picks[current] == t
      (buttons[i] as? AccentButton)?.fillColor = selected ? color(t) : nil
      buttons[i].attributedTitle = text
      buttons[i].toolTip = t.rawValue + " · " + String(count)
      buttons[i].setAccessibilityLabel(
        t.rawValue + " " + String(count) + (selected ? ", selected" : ""))
    }
    grid.needsDisplay = true
  }
  func show() {
    // Resolve a deferred filter removal or tier reorder around the requested destination.
    if let previous = pendingPick, previous != current {
      pendingPick = nil
      let destination = current
      files.removeAll { $0.id == previous && !selection.matches($0, picks[$0.id]) }
      if ordering == .tier {
        files = ordering.arrange(files, picks: picks, dates: dates ?? [:], reverse: reverse)
      }
      index = files.firstIndex { $0.id == destination } ?? 0
    }
    refresh()
    window.contentView?.layoutSubtreeIfNeeded()
    scroll.isHidden = !isGrid
    viewer.isHidden = isGrid
    empty.isHidden = !files.isEmpty
    empty.stringValue =
      pairing == .all
      ? "No matching photos. Choose All photos to return."
      : "No matches. Clear the pairing filter with ×."
    if isGrid || files.isEmpty {
      token += 1
      queue.cancelAllOperations()
      viewer.displayPhoto(nil)
      detail.stringValue = loadingDates && ordering == .date ? "Reading dates…" : ""
      window.makeFirstResponder(isGrid ? grid : viewer)
      grid.reveal(index)
      return
    }
    grid.stop()
    window.makeFirstResponder(viewer)
    token += 1
    let request = token
    let url = files[index].file
    queue.cancelAllOperations()
    viewer.displayPhoto(nil)
    detail.stringValue = "Loading…"
    queue.addOperation {
      let image = decode(url)
      DispatchQueue.main.async {
        guard request == self.token else { return }
        self.viewer.displayPhoto(image)
        if self.actualNext {
          self.actualNext = false
          self.viewer.actual()
        }
        if image == nil { self.detail.stringValue = "Preview unavailable" }
      }
    }
  }
  func configure() {
    let dlg = NSAlert()
    dlg.messageText = "Tiers & keys"
    dlg.informativeText =
      "Enable two to four tiers. Disabled picks are preserved and excluded from exports. Use letters or digits except 0, F, S and Z."
    let box = NSView(frame: NSRect(x: 0, y: 0, width: 330, height: 148))
    var wells = [NSColorWell]()
    var checks = [NSButton]()
    var keys = [NSTextField]()
    for (i, t) in Tier.allCases.enumerated() {
      let check = NSButton(
        checkboxWithTitle: t.rawValue
          + (t == .skip ? "    No copy" : t == .edit ? "    RAW" : "    JPEG"), target: nil,
        action: nil)
      check.state = prefs.active.contains(t) ? .on : .off
      let key = NSTextField(string: prefs.key(t))
      let y = CGFloat(3 - i) * 36 + 4
      check.frame = NSRect(x: 0, y: y, width: 192, height: 26)
      key.frame = NSRect(x: 205, y: y, width: 52, height: 26)
      let well = NSColorWell(frame: NSRect(x: 270, y: y, width: 56, height: 26))
      well.color = color(t)
      well.toolTip = t.rawValue + " outline"
      wells.append(well)
      box.addSubview(well)
      box.addSubview(check)
      box.addSubview(key)
      checks.append(check)
      keys.append(key)
    }
    defer {
      for well in wells { well.deactivate() }
      NSColorPanel.shared.orderOut(nil)
      window.makeFirstResponder(isGrid ? grid : viewer)
    }
    dlg.accessoryView = box
    dlg.addButton(withTitle: "Apply")
    dlg.addButton(withTitle: "Cancel")
    dlg.addButton(withTitle: "Defaults")
    while true {
      let answer = dlg.runModal()
      if answer == .alertSecondButtonReturn { return }
      var value = Preferences()
      if answer == .alertFirstButtonReturn {
        value.active = Tier.allCases.enumerated().compactMap {
          checks[$0.offset].state == .on ? $0.element : nil
        }
        value.keys = keys.map { $0.stringValue.trimmingCharacters(in: .whitespaces).lowercased() }
      }
      do {
        try value.validate()
        UserDefaults.standard.set(try JSONEncoder().encode(value), forKey: "tiers")
        colors =
          answer == .alertFirstButtonReturn
          ? wells.map { ($0.color.usingColorSpace(.sRGB) ?? .gray).withAlphaComponent(1) }
          : [.systemRed, .systemOrange, .systemBlue, .systemGreen]
        let rgb = colors.compactMap { $0.usingColorSpace(.sRGB) }.map {
          [Double($0.redComponent), Double($0.greenComponent), Double($0.blueComponent)]
        }
        UserDefaults.standard.set(rgb, forKey: "outlineRGB")
        prefs = value
        if reviewing && !prefs.active.contains(.share) { _ = action("s") }
        refresh()
        return
      } catch { dlg.informativeText = error.localizedDescription }
    }
  }
  func report() {
    let dlg = NSAlert()
    dlg.messageText = "Pairing report"
    dlg.informativeText =
      catalog.summary + "\nDuplicates are shown separately. PairCull never guesses a match."
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 560, height: 290))
    let text = NSTextView(frame: scroll.bounds)
    text.isEditable = false
    text.isSelectable = true
    text.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
    text.string = catalog.issues == 0 ? "All filenames paired." : catalog.report
    scroll.hasVerticalScroller = true
    scroll.documentView = text
    dlg.accessoryView = scroll
    dlg.addButton(withTitle: "Done")
    dlg.runModal()
  }
  @objc func tap(_ sender: NSButton) { _ = action(sender.identifier!.rawValue) }
  func action(_ input: String) -> Bool {
    var key = input
    if input.count == 1 && input != "0" {
      if let i = Tier.allCases.firstIndex(where: {
        prefs.active.contains($0) && prefs.key($0) == input.lowercased()
      }) {
        key = "tier" + String(i)
      } else if Int(input) != nil {
        return false
      }
    }
    guard !busy else { return true }
    switch key {
    case "pair.all":
      pairing = .all
      rebuild()
    case "grid": setGrid(true)
    case "photo": setGrid(false)
    case "reverse":
      reverse.toggle()
      rebuild()
    case "g" where input == "g": setGrid(!isGrid)
    case "settings": configure()
    case "report": report()
    case "open": if let url = choose("Open shoot") { loadShoot(url, url) }
    case "raw": if let url = choose("Choose RAW archive") { loadShoot(folder, url) }
    case "scan": loadShoot(folder, archive)
    case "left", "right":
      guard !files.isEmpty else { return true }
      index = (index + (key == "left" ? -1 : 1) + files.count) % files.count
      show()
    case "s":
      selection = reviewing ? .all : .share
      rebuild()
    case "f": if isGrid { setGrid(false) } else { viewer.reset() }
    case "z":
      if isGrid {
        setGrid(false)
        actualNext = true
      } else {
        viewer.actual()
      }
    case "prepare": finish()
    case "0", "tier0", "tier1", "tier2", "tier3":
      guard !files.isEmpty else { return true }
      var updated = picks
      let choice: Tier? = key == "0" ? nil : Tier.allCases[Int(key.suffix(1))!]
      if let t = choice, t != .skip && files[index].source(t) == nil {
        NSSound.beep()
        return true
      }
      updated[current] = choice
      do {
        UserDefaults.standard.set(try JSONEncoder().encode(updated), forKey: stateKey)
        picks = updated
        pendingPick = current
        // Keep the current image, zoom and grid position until the user navigates.
        refresh()
      } catch { _ = alert("Couldn’t save pick", error.localizedDescription) }
    default: return false
    }
    return true
  }
  func finish() {
    if fm.fileExists(atPath: output.path)
      && !alert(
        "Prepare a fresh batch?",
        "The current Desktop/PairCull folder will be renamed to PairCull previous with a unique suffix. Its contents will be preserved.",
        confirm: true)
    {
      return
    }
    busy = true
    badge.stringValue = "Verifying copies…"
    let snapshot = picks
    let enabled = prefs.active
    let source = folder
    let other = archive
    let dest = output
    let before = all
    DispatchQueue.global(qos: .userInitiated).async {
      let result = Result {
        let fresh = try Catalog(source, other, output: dest)
        guard fresh.shots.map({ [$0.jpeg, $0.raw] }) == before.map({ [$0.jpeg, $0.raw] }) else {
          throw BatchError("Folder contents changed. Rescan before exporting.")
        }
        return try prepare(fresh.shots, picks: snapshot, tiers: enabled, output: dest)
      }
      DispatchQueue.main.async {
        self.busy = false
        self.refresh()
        switch result {
        case .success(let message): _ = alert("Batch ready", message)
        case .failure(let error): _ = alert("Batch incomplete", error.localizedDescription)
        }
        self.window.makeFirstResponder(self.isGrid ? self.grid : self.viewer)
      }
    }
  }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
final class Commands: NSObject, NSMenuItemValidation {
  @objc func performCommand(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String, let review = activeReview, !review.busy
    else { return }
    if let kind = PhotoFilter.pairing.first(where: { "pair." + $0.rawValue == key }) {
      review.pairing = kind
      review.rebuild()
      return
    }
    _ = review.action(key)
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard let review = activeReview, !review.busy, NSApp.modalWindow == nil,
      let key = item.representedObject as? String
    else { return false }
    if let kind = PhotoFilter.pairing.first(where: { "pair." + $0.rawValue == key }) {
      item.state = kind == review.pairing ? .on : .off
      let count = review.all.filter { kind.matches($0, nil) }.count
      let label = kind == .all ? "Any pairing" : (kind == .duplicate ? "Duplicates" : kind.rawValue)
      item.title = label + "  (\(count))"
      return true
    }
    switch key {
    case "s":
      item.title = review.reviewing ? "Show All Photos" : "Review Share Picks"
      return review.reviewing
        || (review.prefs.active.contains(.share)
          && review.all.contains { review.picks[$0.id] == .share })
    case "0": return review.picks[review.current] != nil
    case "left", "right": return review.files.count > 1
    default: return true
    }
  }
}

let commands = Commands()
let menu = NSMenu()
func group(_ name: String) -> NSMenu {
  let entry = menu.addItem(withTitle: name, action: nil, keyEquivalent: "")
  let sub = NSMenu(title: name)
  entry.submenu = sub
  return sub
}

extension NSMenu {
  func command(
    _ title: String, _ action: String, _ key: String = "",
    _ modifiers: NSEvent.ModifierFlags = .command
  ) {
    let entry = addItem(
      withTitle: title, action: #selector(Commands.performCommand(_:)), keyEquivalent: key)
    entry.target = commands
    entry.representedObject = action
    entry.keyEquivalentModifierMask = modifiers
  }
  func native(
    _ title: String, _ selector: Selector, _ key: String = "",
    _ modifiers: NSEvent.ModifierFlags = .command
  ) {
    addItem(withTitle: title, action: selector, keyEquivalent: key).keyEquivalentModifierMask =
      modifiers
  }
  func divider() { addItem(.separator()) }
}

let applicationMenu = group("PairCull")
applicationMenu.native("About PairCull", #selector(NSApplication.orderFrontStandardAboutPanel(_:)))
applicationMenu.divider()
applicationMenu.command("Settings…", "settings", ",")
applicationMenu.divider()
applicationMenu.native("Hide PairCull", #selector(NSApplication.hide(_:)), "h")
applicationMenu.native(
  "Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option])
applicationMenu.native("Show All", #selector(NSApplication.unhideAllApplications(_:)))
applicationMenu.divider()
applicationMenu.native("Quit PairCull", #selector(NSApplication.terminate(_:)), "q")

let fileMenu = group("File")
fileMenu.command("Open Folder…", "open", "o")
fileMenu.command("Choose RAW Folder…", "raw", "o", [.command, .shift])
fileMenu.command("Rescan Folders", "scan", "r")
fileMenu.divider()
fileMenu.command("Pairing Report…", "report", "i")
fileMenu.command("Prepare Batch…", "prepare", "\r")
fileMenu.divider()
fileMenu.native("Close Window", #selector(NSWindow.performClose(_:)), "w")

let editMenu = group("Edit")
editMenu.native("Undo", Selector(("undo:")), "z")
editMenu.native("Redo", Selector(("redo:")), "z", [.command, .shift])
editMenu.divider()
editMenu.native("Cut", #selector(NSText.cut(_:)), "x")
editMenu.native("Copy", #selector(NSText.copy(_:)), "c")
editMenu.native("Paste", #selector(NSText.paste(_:)), "v")
editMenu.native("Select All", #selector(NSText.selectAll(_:)), "a")
editMenu.divider()
editMenu.command("Clear Pick", "0")
editMenu.command("Tiers & Keys…", "settings")

let viewMenu = group("View")
viewMenu.command("Grid", "grid", "g")
viewMenu.command("Single Photo", "photo", "e")
viewMenu.divider()
let pairingMenu = NSMenu(title: "Pairing")
viewMenu.addItem(withTitle: "Pairing", action: nil, keyEquivalent: "").submenu = pairingMenu
for kind in PhotoFilter.pairing {
  pairingMenu.command(kind == .all ? "Any pairing" : kind.rawValue, "pair." + kind.rawValue)
}
pairingMenu.divider()
pairingMenu.command("Pairing Report…", "report")
viewMenu.command("Previous Photo", "left", "[")
viewMenu.command("Next Photo", "right", "]")
viewMenu.command("Review Share Picks", "s")
viewMenu.divider()
viewMenu.command("Fit to Window", "f", "0")
viewMenu.command("Actual Size", "z", "1")
viewMenu.native(
  "Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])

let windowMenu = group("Window")
windowMenu.native("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
windowMenu.native("Zoom", #selector(NSWindow.performZoom(_:)))
windowMenu.divider()
windowMenu.native("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
app.windowsMenu = windowMenu
app.mainMenu = menu
app.activate(ignoringOtherApps: true)
var activeReview: Review?
func loadShoot(_ src: URL, _ raw: URL) {
  activeReview?.busy = true
  activeReview?.badge.stringValue = "Scanning…"
  let dest = fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/PairCull")
  DispatchQueue.global(qos: .userInitiated).async {
    let result = Result { try Catalog(src, raw, output: dest) }
    DispatchQueue.main.async {
      let old = activeReview
      do {
        let review = try Review(src, raw, result.get())
        old?.window.delegate = nil
        old?.window.orderOut(nil)
        activeReview = review
      } catch {
        old?.busy = false
        old?.refresh()
        _ = alert("Cannot open shoot", error.localizedDescription)
        if old == nil { start() }
      }
    }
  }
}
func start() {
  guard let src = choose("Open RAW + JPEG folder") else {
    app.terminate(nil)
    return
  }
  loadShoot(src, src)
}
DispatchQueue.main.async { start() }
app.run()
