import Foundation
import Yams

public struct ConfigurationError: LocalizedError {
  public let issues: [String]
  public var errorDescription: String? { issues.joined(separator: "\n") }
}

public enum ConfigurationValidator {
  public static func validate(_ url: URL) throws -> [String] {
    try load(url).map(\.id)
  }

  static func load(_ url: URL) throws -> [(id: String, spec: Node)] {
    let files = try inputs(url)
    var resources: [(id: String, spec: Node)] = []
    var seen = Set<String>()
    var references: [(path: String, name: String)] = []
    var errors: [String] = []
    for file in files {
      var index = 0
      do {
        let source = try String(contentsOf: file, encoding: .utf8)
        var documents = try compose_all(yaml: source)
        while let root = documents.next() {
          index += 1
          let document = Document(source: "\(file.path) [document \(index)]")
          document.check(root)
          if let id = document.id {
            if !seen.insert(id).inserted { document.issue("metadata.name", "duplicate \(id)") }
            if let spec = root["spec"] { resources.append((id, spec)) }
          }
          errors += document.errors
          references += document.references
        }
        if let error = documents.error { throw error }
        if index == 0 { errors.append("\(file.path): empty YAML file") }
      } catch {
        errors.append("\(file.path): \(error)")
      }
    }
    for ref in references where !seen.contains("recipe/\(ref.name)") {
      errors.append("\(ref.path): recipe '\(ref.name)' not found")
    }
    if files.isEmpty { errors.append("\(url.path): no YAML files found") }
    guard errors.isEmpty else { throw ConfigurationError(issues: errors) }
    return resources
  }

  private static func inputs(_ url: URL) throws -> [URL] {
    guard try url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else {
      return [url]
    }
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
    let entries = try FileManager.default.contentsOfDirectory(
      at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    var files: [URL] = []
    for entry in entries.sorted(by: { $0.path < $1.path }) {
      let info = try entry.resourceValues(forKeys: keys)
      if info.isSymbolicLink == true { continue }
      if info.isDirectory == true {
        files += try inputs(entry)
      } else if info.isRegularFile == true
        && ["yaml", "yml"].contains(entry.pathExtension.lowercased())
      {
        files.append(entry)
      }
    }
    return files
  }
}

private final class Document {
  let source: String
  var id: String?
  var errors: [String] = []
  var references: [(path: String, name: String)] = []

  init(source: String) { self.source = source }

  func issue(_ path: String, _ message: String) {
    errors.append("\(source) \(id ?? "") \(path): \(message)")
  }

  func mapping(_ node: Node?, _ path: String, keys: Set<String>?) -> [String: Node] {
    guard let pairs = node?.mapping, !pairs.isEmpty else {
      issue(path, "expected a nonempty mapping")
      return [:]
    }
    var result: [String: Node] = [:]
    for (key, value) in pairs {
      guard let name = key.scalar?.string, !name.isEmpty else {
        issue(path, "expected a field name")
        continue
      }
      let field = path.isEmpty ? name : "\(path).\(name)"
      if let keys, !keys.contains(name) {
        issue(field, "unknown field")
        continue
      }
      if result.updateValue(value, forKey: name) != nil { issue(field, "duplicate field") }
    }
    return result
  }

  func string(_ node: Node?, _ path: String, allowEmpty: Bool = false) -> String? {
    guard let node, let s = node.scalar, node.tag == Tag(.str),
      allowEmpty || !s.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      issue(path, allowEmpty ? "expected a string" : "expected a nonempty string")
      return nil
    }
    return s.string
  }

  func check(_ root: Node) {
    let fields = mapping(root, "", keys: ["apiVersion", "kind", "metadata", "spec"])
    let kind = fields["kind"]?.scalar?.string
    let metadata = mapping(fields["metadata"], "metadata", keys: ["name"])
    if let name = string(metadata["name"], "metadata.name"), let kind,
      ["Recipe", "Camera"].contains(kind)
    {
      id = "\(kind.lowercased())/\(name)"
    }
    if fields["apiVersion"]?.scalar?.string != "fujictl.dev/v1alpha1" {
      issue("apiVersion", "expected fujictl.dev/v1alpha1")
    }
    switch kind {
    case "Recipe": checkRecipe(fields["spec"])
    case "Camera":
      let spec = mapping(fields["spec"], "spec", keys: ["model", "slots"])
      if spec["model"]?.scalar?.string != CameraProfile.x100v.rawValue {
        issue("spec.model", "expected X100V")
      }
      let slots = mapping(spec["slots"], "spec.slots", keys: nil)
      for bank in slots.keys.sorted() {
        let path = "spec.slots.\(bank)"
        if !CameraProfile.x100v.banks.contains(where: { "C\($0)" == bank }) {
          issue(path, "expected C1 through C7")
        }
        if let value = string(slots[bank], path) {
          references.append(("\(source) \(id ?? "") \(path)", value))
        }
      }
    default: issue("kind", "expected Recipe or Camera")
    }
  }

  func checkRecipe(_ node: Node?) {
    let effects = ["off", "weak", "strong"]
    let films = FilmSimulation.allCases
    let filmNames = films.map { RecipeExport.slug(FilmSimulation.display($0.rawValue)) }
    let options = [
      "filmSimulation": filmNames, "dynamicRange": ["auto", "DR100", "DR200", "DR400"],
      "dynamicRangePriority": ["off", "auto", "weak", "strong"],
      "colourChromeEffect": effects, "colourChromeFxBlue": effects,
    ]
    let ranges = [
      "highlight": -2...4, "shadow": -2...4, "colour": -4...4, "sharpness": -4...4,
      "noiseReduction": -4...4, "clarity": -5...5, "monochromeWC": -9...9, "monochromeMG": -9...9,
    ]
    let keys = Set(options.keys).union(ranges.keys).union(["displayName", "grain", "whiteBalance"])
    let spec = mapping(node, "spec", keys: keys)
    func choice(_ node: Node?, _ path: String, _ allowed: [String]) {
      guard let node else { return }
      if !allowed.contains(node.scalar?.string ?? "") {
        issue("spec." + path, "expected one of " + allowed.joined(separator: ", "))
      }
    }
    func integer(_ node: Node?, _ path: String, _ range: ClosedRange<Int>) {
      guard let node else { return }
      guard let scalar = node.scalar, scalar.style == .plain, node.tag == Tag(.int),
        let value = Int(scalar.string), range.contains(value)
      else {
        issue("spec." + path, "expected an integer from \(range.lowerBound) to \(range.upperBound)")
        return
      }
    }
    if let name = spec["displayName"] { _ = string(name, "spec.displayName", allowEmpty: true) }
    for key in options.keys.sorted() { choice(spec[key], key, options[key]!) }
    for key in ranges.keys.sorted() { integer(spec[key], key, ranges[key]!) }
    if let index = filmNames.firstIndex(of: spec["filmSimulation"]?.scalar?.string ?? "") {
      let film = films[index]
      if !film.supportsColour && spec["colour"] != nil {
        issue("spec.colour", "unavailable for this simulation")
      }
      for key in ["monochromeWC", "monochromeMG"]
      where !film.supportsMonochromeAdjustments && spec[key] != nil {
        issue("spec." + key, "requires a monochrome or ACROS simulation")
      }
    }
    if spec["filmSimulation"] == nil, spec["colour"] != nil,
      spec["monochromeWC"] != nil || spec["monochromeMG"] != nil
    {
      issue("spec.colour", "cannot combine colour with monochrome adjustments")
    }
    if let grain = spec["grain"] {
      let g = mapping(grain, "spec.grain", keys: ["strength", "size"])
      choice(g["strength"], "grain.strength", effects)
      choice(g["size"], "grain.size", ["small", "large"])
      if g["strength"]?.scalar?.string == "off" && g["size"] != nil {
        issue("spec.grain.size", "omit when grain is off")
      }
    }
    if let balance = spec["whiteBalance"] {
      let wb = mapping(balance, "spec.whiteBalance", keys: ["mode", "red", "blue", "kelvin"])
      choice(
        wb["mode"], "whiteBalance.mode",
        [
          "auto", "daylight", "shade", "incandescent", "underwater",
          "fluorescent-1", "fluorescent-2", "fluorescent-3", "colour-temperature", "custom-1",
          "custom-2", "custom-3",
        ])
      for key in ["red", "blue"] { integer(wb[key], "whiteBalance." + key, -9...9) }
      integer(wb["kelvin"], "whiteBalance.kelvin", 2500...10000)
      if let mode = wb["mode"]?.scalar?.string, mode != "colour-temperature", wb["kelvin"] != nil {
        issue("spec.whiteBalance.kelvin", "incompatible with \(mode) mode")
      }
    }
  }
}
