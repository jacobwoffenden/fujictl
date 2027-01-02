import Foundation
import Yams

public struct BankDifference: Equatable, Sendable {
  public struct Change: Equatable, Sendable {
    public let field: String
    public let current: String?
    public let desired: String
    public let inactive: Bool
  }
  public let slot: String
  public let recipe: String
  public let changes: [Change]
}

public struct RecipePlan: Sendable {
  struct Assignment: Sendable {
    let name: String
    let fields: [String: String]
  }
  let assignments: [String: Assignment]

  public init(file: URL, only slot: String? = nil) throws {
    let resources = try ConfigurationValidator.load(file)
    let cameras = resources.filter { $0.id.hasPrefix("camera/") }
    guard cameras.count == 1, let slots = cameras.first?.spec["slots"]?.mapping else {
      throw ConfigurationError(issues: [
        "Expected exactly one Camera document in \(file.path)."
      ])
    }
    let specs = Dictionary(uniqueKeysWithValues: resources.map { ($0.id, $0.spec) })
    var banks: [String: Assignment] = [:]
    for (key, value) in slots {
      guard let slot = key.scalar?.string, let name = value.scalar?.string,
        let spec = specs["recipe/" + name]
      else {
        throw ConfigurationError(issues: ["Unresolved camera assignment in \(file.path)."])
      }
      banks[slot] = Assignment(name: name, fields: Self.fields(spec))
    }
    if let slot {
      guard let target = banks[slot] else {
        throw ConfigurationError(issues: ["No assignment for \(slot) in \(file.path)."])
      }
      assignments = [slot: target]
    } else {
      assignments = banks
    }
  }

  // Compare semantic values, ignoring YAML key order, quoting and integer signs.
  private static func fields(_ node: Node, prefix: String = "") -> [String: String] {
    var result: [String: String] = [:]
    for (key, value) in node.mapping ?? [:] {
      guard let name = key.scalar?.string else { continue }
      let path = prefix + name
      if let text = value.scalar?.string {
        if path != "displayName", let number = Int(text) {
          result[path] = String(number)
        } else {
          result[path] = text
        }
      } else {
        result.merge(fields(value, prefix: path + ".")) { _, new in new }
      }
    }
    return result
  }

  public func differences(from recipes: [Recipe]) throws -> [BankDifference] {
    try compare(Self.currentFields(recipes))
  }

  static func currentFields(_ recipes: [Recipe]) -> [String: [String: String]] {
    var current: [String: [String: String]] = [:]
    for recipe in recipes {
      current["C\(recipe.slot)"] = Self.fields(RecipeExport.spec(recipe))
    }
    return current
  }

  public func differences(from snapshot: RecipePlan) throws -> [BankDifference] {
    try compare(snapshot.assignments.mapValues(\.fields))
  }

  private func inactive(_ field: String, in values: [String: String]) -> Bool {
    switch field {
    case "grain.size": return values["grain.strength"] == "off"
    case "whiteBalance.kelvin":
      return values["whiteBalance.mode"].map {
        $0 != "colour-temperature" && !$0.hasPrefix("Unknown")
      } ?? false
    case "monochromeWC", "monochromeMG", "colour":
      guard
        let film = FilmSimulation.allCases.first(where: {
          RecipeExport.slug(FilmSimulation.display($0.rawValue)) == values["filmSimulation"]
        })
      else { return false }
      return field == "colour" ? !film.supportsColour : !film.supportsMonochromeAdjustments
    default: return false
    }
  }

  func compare(_ current: [String: [String: String]]) throws -> [BankDifference] {
    var differences: [BankDifference] = []
    for slot in assignments.keys.sorted() {
      guard let desired = assignments[slot], let actual = current[slot] else {
        throw ConfigurationError(issues: ["No current recipe for \(slot)."])
      }
      let effective = actual.merging(desired.fields) { _, new in new }
      var changes: [BankDifference.Change] = []
      // Only explicitly declared leaves are managed, including zero and empty strings.
      for (field, value) in desired.fields.sorted(by: { $0.key < $1.key }) {
        if inactive(field, in: effective) {
          throw ConfigurationError(issues: [
            "\(slot) recipe/\(desired.name): \(field) is incompatible with the resulting settings."
          ])
        }
        guard actual[field] != value else { continue }
        changes.append(
          .init(
            field: field, current: actual[field], desired: value,
            inactive: inactive(field, in: actual)))
      }
      if !changes.isEmpty {
        differences.append(.init(slot: slot, recipe: desired.name, changes: changes))
      }
    }
    return differences
  }
}
