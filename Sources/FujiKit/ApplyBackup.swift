import Foundation

struct ApplyFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum ApplyBackup {
  private struct Snapshot: Encodable {
    struct Bank: Encodable {
      let name: String
      let properties: [String: String]
    }
    let model: String
    let firmware: String
    let selector: UInt16
    let banks: [String: Bank]
  }

  static func save(_ recipes: [Recipe], selector: UInt16, firmware: String, under root: URL) throws
    -> URL
  {
    let yaml = try RecipeExport.yaml(recipes)
    var banks: [String: Snapshot.Bank] = [:]
    for recipe in recipes {
      guard Set(recipe.raw.keys) == Set(recipe.profile.settings) else {
        throw ApplyFailure("Incomplete C\(recipe.slot) snapshot. Refusing to write.")
      }
      let raw = Dictionary(
        uniqueKeysWithValues: recipe.raw.map {
          (String(format: "0x%04X", $0.key.rawValue), String(format: "0x%04X", $0.value))
        })
      banks["C\(recipe.slot)"] = .init(name: recipe.name, properties: raw)
    }
    let snapshot = Snapshot(
      model: CameraProfile.x100v.rawValue, firmware: firmware, selector: selector, banks: banks)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let raw = try encoder.encode(snapshot)
    let stamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
    let folder = root.appendingPathComponent("\(stamp)-\(UUID().uuidString)", isDirectory: true)
    let fm = FileManager.default
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    for (file, data) in [("raw.json", raw), ("recipes.yaml", Data(yaml.utf8))] {
      let url = folder.appendingPathComponent(file)
      try data.write(to: url, options: .withoutOverwriting)
      try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
      let handle = try FileHandle(forWritingTo: url)
      defer { try? handle.close() }
      try handle.synchronize()
      guard try Data(contentsOf: url) == data else {
        throw ApplyFailure("Backup verification failed at \(url.path)")
      }
    }
    return folder
  }
}
