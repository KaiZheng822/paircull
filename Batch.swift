import Foundation

func prepare(_ files: [Shot], picks: [String: Tier], tiers: [Tier], output: URL) throws -> String {
  var jobs = [(URL, Tier)]()
  var names = Set<String>()
  for shot in files {
    guard let tier = picks[shot.id], tier != .skip, tiers.contains(tier) else { continue }
    guard let source = shot.source(tier) else {
      throw BatchError(
        shot.file.lastPathComponent + " — " + shot.status + ". Change the pick or rescan.")
    }
    guard names.insert(tier.rawValue + "/" + source.lastPathComponent.lowercased()).inserted else {
      throw BatchError("Duplicate output name: " + source.lastPathComponent)
    }
    jobs.append((source, tier))
  }
  guard !jobs.isEmpty else { throw BatchError("No photos selected for export.") }
  let parent = output.deletingLastPathComponent()
  let stage = parent.appendingPathComponent(".paircull-" + UUID().uuidString)
  try fm.createDirectory(at: stage, withIntermediateDirectories: false)
  defer { try? fm.removeItem(at: stage) }
  for tier in tiers where tier != .skip {
    try fm.createDirectory(
      at: stage.appendingPathComponent(tier.rawValue.lowercased()),
      withIntermediateDirectories: false)
  }
  for (source, tier) in jobs {
    let dest = stage.appendingPathComponent(tier.rawValue.lowercased()).appendingPathComponent(
      source.lastPathComponent)
    guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
      try source.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
    else { throw BatchError("Expected a regular file: " + source.path) }
    try fm.copyItem(at: source, to: dest)
    guard fm.contentsEqual(atPath: source.path, andPath: dest.path) else {
      throw BatchError("Verification failed: " + source.lastPathComponent)
    }
  }
  var message = "\(jobs.count) verified copies in \(output.path)"
  if fm.fileExists(atPath: output.path) {
    let backup = parent.appendingPathComponent(
      "PairCull previous " + String(UUID().uuidString.prefix(8)))
    try fm.moveItem(at: output, to: backup)
    do { try fm.moveItem(at: stage, to: output) } catch {
      try fm.moveItem(at: backup, to: output)
      throw error
    }
    message += "\nPrevious folder preserved as " + backup.lastPathComponent
  } else {
    try fm.moveItem(at: stage, to: output)
  }
  return message
}
