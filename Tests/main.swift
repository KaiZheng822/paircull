import Foundation

let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try fm.createDirectory(at: root, withIntermediateDirectories: true)
defer { try? fm.removeItem(at: root) }
let dest = root.appendingPathComponent("PairCull")
let raw = root.appendingPathComponent("archive/day")
try fm.createDirectory(at: raw, withIntermediateDirectories: true)
let picks: [String: Tier] = ["a.JPG": .skip, "b.jpg": .edit, "c.jpeg": .save, "d.JPG": .share]
for key in picks.keys { try Data(key.utf8).write(to: root.appendingPathComponent(key)) }
func scan() throws -> Catalog { try Catalog(root, root, output: dest) }
func run(_ tiers: [Tier] = Tier.allCases) throws {
  _ = try prepare(scan().shots, picks: picks, tiers: tiers, output: dest)
}
func reject(_ op: () throws -> Void) throws {
  do {
    try op()
    fatalError("Expected rejection")
  } catch is BatchError {}
}
try reject { try run() }
let source = raw.appendingPathComponent("B.cr3")
try Data("raw".utf8).write(to: source)
try Data("solo".utf8).write(to: raw.appendingPathComponent("solo.DNG"))
let catalog = try scan()
print(catalog.summary)
precondition(catalog.shots.count == 5 && catalog.issues == 4)
precondition(catalog.shots.last?.status == "Missing JPEG")
precondition(catalog.shots[1].status == "Paired")
let split = try Catalog(root, raw, output: dest)
precondition(split.summary == catalog.summary)
try run()
for path in ["edit/B.cr3", "save/c.jpeg", "share/d.JPG"] {
  precondition(fm.fileExists(atPath: dest.appendingPathComponent(path).path))
}
precondition(!fm.fileExists(atPath: dest.appendingPathComponent("skip").path))
try run([.skip, .edit])
precondition(!fm.fileExists(atPath: dest.appendingPathComponent("share").path))
try Data("duplicate".utf8).write(to: raw.appendingPathComponent("b.DNG"))
try reject { try run() }
let duplicate = try scan()
precondition(duplicate.shots.filter { $0.ambiguous }.count == 3)
precondition(
  fm.contentsEqual(atPath: source.path, andPath: dest.appendingPathComponent("edit/B.cr3").path))
for n in 2...4 { try Preferences(active: Array(Tier.allCases.prefix(n))).validate() }
try Preferences(keys: ["a", "b", "c", "d"]).validate()
try reject { try Preferences(active: [.skip]).validate() }
try reject { try Preferences(keys: ["a", "a", "c", "d"]).validate() }
try reject { try Preferences(keys: ["0", "b", "c", "d"]).validate() }
print("Pairing, preferences and export tests passed")

let saved = Shot(
  id: "10", jpeg: root.appendingPathComponent("IMG10.JPG"), raw: nil, ambiguous: false)
let second = Shot(
  id: "2", jpeg: root.appendingPathComponent("IMG2.JPG"), raw: source, ambiguous: false)
let samples = [saved, second]
var ratings: [String: Tier] = ["10": .save, "2": .save]
precondition(samples.filter { PhotoFilter.save.matches($0, ratings[$0.id]) }.count == 2)
ratings["10"] = .share
precondition(samples.filter { PhotoFilter.save.matches($0, ratings[$0.id]) }.map { $0.id } == ["2"])
precondition(PhotoFilter.share.matches(saved, ratings["10"]))
precondition(PhotoFilter.jpeg.matches(saved, nil))
precondition(PhotoFilter.paired.matches(second, nil))
for (order, expected) in [(PhotoSort.name, "2"), (.date, "10"), (.tier, "2"), (.folder, "2")] {
  for reversed in [false, true] {
    let result = order.arrange(
      samples, picks: ratings, dates: ["10": "2026:01:02", "2": "2026:01:03"], reverse: reversed)
    precondition(result[reversed ? 1 : 0].id == expected)
  }
}
print("Grid filters, tier changes and sorting passed")
precondition(Set(PhotoFilter.picks).intersection(PhotoFilter.pairing) == [.all])
precondition(
  samples.filter {
    PhotoFilter.share.matches($0, ratings[$0.id]) && PhotoFilter.jpeg.matches($0, nil)
  }.map { $0.id } == ["10"])
