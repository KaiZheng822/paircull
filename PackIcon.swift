import Foundation

func chunk(_ type: String, _ data: Data) -> Data {
  var length = UInt32(data.count + 8).bigEndian
  return Data(type.utf8) + withUnsafeBytes(of: &length) { Data($0) } + data
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
var payload = Data()
for (size, standard, retina) in [
  (16, "icp4", "ic11"), (32, "icp5", "ic12"), (128, "ic07", "ic13"), (256, "ic08", "ic14"),
  (512, "ic09", "ic10"),
] {
  for (suffix, type) in [("", standard), ("@2x", retina)] {
    let url = folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
    payload += chunk(type, try Data(contentsOf: url))
  }
}
try chunk("icns", payload).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
