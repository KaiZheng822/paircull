import Foundation

enum Tier: String, CaseIterable, Codable {
  case skip = "Skip"
  case edit = "Edit"
  case save = "Save"
  case share = "Share"
}

struct Preferences: Codable {
  var active = Tier.allCases
  var keys = ["1", "2", "3", "4"]
  func key(_ tier: Tier) -> String { keys[Tier.allCases.firstIndex(of: tier)!] }
  func validate() throws {
    guard (2...4).contains(active.count), Set(active).count == active.count, keys.count == 4 else {
      throw BatchError("Enable two to four tiers.")
    }
    let used = active.map(key)
    let allowed = "123456789abcdeghijklmnopqrtuvwxy"
    guard Set(used).count == used.count, used.allSatisfy({ $0.count == 1 && allowed.contains($0) })
    else {
      throw BatchError(
        "Use a different letter or digit for each enabled tier. 0, F, S and Z are reserved.")
    }
  }
}

let fm = FileManager.default
let rawTypes = Set(
  "dng cr2 cr3 nef nrw arw raf rw2 orf pef srw raw".split(separator: " ").map(String.init))
struct BatchError: LocalizedError {
  let errorDescription: String?
  init(_ message: String) { errorDescription = message }
}

struct Shot {
  let id: String
  let jpeg: URL?
  let raw: URL?
  let ambiguous: Bool
  var file: URL { jpeg ?? raw! }
  var status: String {
    if ambiguous { return "Duplicate stem" }
    if jpeg == nil { return "Missing JPEG" }
    if raw == nil { return "Missing RAW" }
    return "Paired"
  }
  func source(_ tier: Tier) -> URL? {
    switch tier {
    case .skip: return nil
    case .edit: return raw
    case .save, .share: return jpeg
    }
  }
}

struct Catalog {
  let shots: [Shot]
  let report: String
  let summary: String
  let issues: Int
  init(_ src: URL, _ archive: URL, output: URL) throws {
    func canonical(_ url: URL) -> URL {
      guard let path = realpath(url.path, nil) else { return url.standardizedFileURL }
      defer { free(path) }
      return URL(fileURLWithPath: String(cString: path))
    }
    let root = canonical(src)
    let other = canonical(archive)
    let shared = root.path == other.path
    let target = canonical(output.deletingLastPathComponent()).appendingPathComponent(
      output.lastPathComponent
    ).path.lowercased()
    func scan(_ dir: URL, jpeg: Bool, raw: Bool) throws -> [URL] {
      let path = dir.path.lowercased()
      guard path != target, !path.hasPrefix(target + "/") else {
        throw BatchError("Choose a folder outside Desktop/PairCull.")
      }
      var failure: Error?
      guard fm.fileExists(atPath: dir.path),
        let walk = fm.enumerator(
          at: dir, includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey],
          options: [.skipsHiddenFiles, .skipsPackageDescendants],
          errorHandler: { _, e in
            failure = e
            return false
          })
      else { throw BatchError("Cannot open " + dir.path) }
      var results = [URL]()
      for case let url as URL in walk {
        let lower = url.path.lowercased()
        if lower == target || lower.hasPrefix(target + " previous ") {
          walk.skipDescendants()
          continue
        }
        let ext = url.pathExtension.lowercased()
        guard jpeg && ["jpg", "jpeg"].contains(ext) || raw && rawTypes.contains(ext) else {
          continue
        }
        let attr = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        if attr.isRegularFile == true && attr.isSymbolicLink != true { results.append(url) }
      }
      if let failure = failure { throw failure }
      return results
    }
    var urls = try scan(root, jpeg: true, raw: shared)
    if !shared { urls += try scan(other, jpeg: false, raw: true) }
    let groups = Dictionary(grouping: urls) {
      $0.deletingPathExtension().lastPathComponent.lowercased()
    }
    var list = [Shot]()
    var notes = [String]()
    var paired = 0
    var noRaw = 0
    var noJPEG = 0
    var duplicates = 0
    for group in groups.values {
      let raws = group.filter { rawTypes.contains($0.pathExtension.lowercased()) }
      let jpgs = group.filter { !rawTypes.contains($0.pathExtension.lowercased()) }
      let conflict = raws.count > 1 || jpgs.count > 1
      if conflict {
        duplicates += 1
      } else if raws.isEmpty {
        noRaw += 1
      } else if jpgs.isEmpty {
        noJPEG += 1
      } else {
        paired += 1
      }
      for url in conflict ? group : [jpgs.first ?? raws[0]] {
        let isRaw = rawTypes.contains(url.pathExtension.lowercased())
        let id = isRaw ? "raw:" + url.path : String(url.path.dropFirst(root.path.count + 1))
        let shot = Shot(
          id: id, jpeg: isRaw ? nil : url, raw: isRaw ? url : (conflict ? nil : raws.first),
          ambiguous: conflict)
        list.append(shot)
        if conflict || shot.jpeg == nil || shot.raw == nil {
          notes.append(shot.status + "   " + url.path)
        }
      }
    }
    guard !list.isEmpty else { throw BatchError("No supported RAW or JPEG files found.") }
    shots = list.sorted { a, b in
      if (a.jpeg == nil) != (b.jpeg == nil) { return a.jpeg != nil }
      return a.id.localizedStandardCompare(b.id) == .orderedAscending
    }
    issues = notes.count
    summary =
      "\(paired) paired   ·   \(noRaw) missing RAW   ·   \(noJPEG) missing JPEG   ·   \(duplicates) duplicate groups"
    report = notes.sorted().joined(separator: "\n")
  }
}

enum PhotoFilter: String, CaseIterable {
  case all = "All photos"
  case unrated = "Unrated"
  case skip = "Skip"
  case edit = "Edit"
  case save = "Save"
  case share = "Share"
  case paired = "Paired"
  case jpeg = "Missing RAW"
  case raw = "Missing JPEG"
  case duplicate = "Duplicate stem"

  func matches(_ shot: Shot, _ pick: Tier?) -> Bool {
    switch self {
    case .all: return true
    case .unrated: return pick == nil
    case .skip, .edit, .save, .share: return pick?.rawValue == rawValue
    default: return shot.status == rawValue
    }
  }
}

enum PhotoSort: String, CaseIterable {
  case name = "Filename"
  case date = "Capture date"
  case tier = "Tier"
  case folder = "Folder"
  func arrange(_ shots: [Shot], picks: [String: Tier], dates: [String: String], reverse: Bool)
    -> [Shot]
  {
    func before(_ a: Shot, _ b: Shot) -> Bool {
      switch self {
      case .date:
        let x = dates[a.id] ?? ""
        let y = dates[b.id] ?? ""
        if x != y { return x < y }
      case .tier:
        let x = picks[a.id].flatMap { Tier.allCases.firstIndex(of: $0) } ?? -1
        let y = picks[b.id].flatMap { Tier.allCases.firstIndex(of: $0) } ?? -1
        if x != y { return x < y }
      case .folder:
        let x = a.file.deletingLastPathComponent().path
        let y = b.file.deletingLastPathComponent().path
        if x != y { return x.localizedStandardCompare(y) == .orderedAscending }
      case .name: break
      }
      let c = a.file.lastPathComponent.localizedStandardCompare(b.file.lastPathComponent)
      return c == .orderedSame ? a.id < b.id : c == .orderedAscending
    }
    return shots.sorted { reverse ? before($1, $0) : before($0, $1) }
  }
}

extension PhotoFilter {
  static let picks: [PhotoFilter] = [.all, .unrated, .skip, .edit, .save, .share]
  static let pairing: [PhotoFilter] = [.all, .paired, .jpeg, .raw, .duplicate]
}
