import Foundation
import Yams

public enum RecipeExport {
  public static func yaml(_ recipes: [Recipe]) throws -> String {
    let profile = CameraProfile.x100v
    let ordered = recipes.sorted { $0.slot < $1.slot }
    guard ordered.map(\.slot) == Array(profile.banks) else { throw RecipeError.unavailable }
    var names = Set<String>()
    var docs: [Node] = []
    var slots: [(Node, Node)] = []
    for recipe in ordered {
      let base = slug(recipe.name)
      var id = base.isEmpty ? "recipe-c\(recipe.slot)" : base
      while !names.insert(id).inserted { id += "-c\(recipe.slot)" }
      docs.append(resource("Recipe", id, spec: spec(recipe)))
      slots.append((Node("C\(recipe.slot)"), text(id)))
    }
    docs.append(
      resource(
        "Camera", profile.rawValue.lowercased(),
        spec: ["model": Node(profile.rawValue), "slots": Node(slots)]))
    return try serialize(nodes: docs, indent: 2, allowUnicode: true, explicitStart: true)
  }

  static func slug(_ name: String) -> String {
    name.lowercased().split { !$0.isASCII || !($0.isLetter || $0.isNumber) }.joined(separator: "-")
  }

  private static func text(_ value: String) -> Node {
    Node(value, .implicit, .doubleQuoted)
  }

  private static func resource(_ kind: String, _ id: String, spec: Node) -> Node {
    [
      "apiVersion": "fujictl.dev/v1alpha1", "kind": Node(kind), "metadata": ["name": text(id)],
      "spec": spec,
    ]
  }

  static func spec(_ recipe: Recipe) -> Node {
    var fields: [(Node, Node)] = [("displayName", text(recipe.name))]
    func token(_ key: FujiProperty) -> Node? {
      guard recipe.raw[key] != nil else { return nil }
      let label = recipe.display(key)
      if label.hasPrefix("Unknown") { return text(label) }
      if key == .dynamicRange && label != "Auto" { return Node(label) }
      let value = slug(label)
      return value == "off" ? text(value) : Node(value)
    }
    func number(_ key: FujiProperty) -> Node? {
      guard let code = recipe.raw[key] else { return nil }
      let value = Int(Int16(bitPattern: code))
      switch key {
      case .redShift, .blueShift, .kelvin: return Node(String(value))
      case .noise:
        return recipe.noiseReduction.map { Node(String($0)) } ?? text(recipe.display(key))
      default: return Node(value % 10 == 0 ? String(value / 10) : String(Double(value) / 10))
      }
    }
    func add(_ name: Node, _ value: Node?) {
      if let value { fields.append((name, value)) }
    }
    add("filmSimulation", token(.simulation))
    add("dynamicRange", token(.dynamicRange))
    add("dynamicRangePriority", token(.priority))
    var wb: [(Node, Node)] = []
    if let mode = token(.balance) { wb.append(("mode", mode)) }
    if let red = number(.redShift) { wb.append(("red", red)) }
    if let blue = number(.blueShift) { wb.append(("blue", blue)) }
    if recipe.raw[.balance] == 0x8007, let k = number(.kelvin) { wb.append(("kelvin", k)) }
    if !wb.isEmpty { add("whiteBalance", Node(wb)) }
    if let grain = recipe.raw[.grain] {
      switch grain {
      case 2...5:
        add(
          "grain",
          [
            "strength": grain.isMultiple(of: 2) ? "weak" : "strong",
            "size": grain < 4 ? "small" : "large",
          ])
      default: add("grain", ["strength": token(.grain) ?? text("Unknown")])
      }
    }
    add("colourChromeEffect", token(.chrome))
    add("colourChromeFxBlue", token(.blue))
    if recipe.simulation?.supportsMonochromeAdjustments == true {
      add("monochromeWC", number(.monoWarm))
      add("monochromeMG", number(.monoGreen))
    }
    add("highlight", number(.highlight))
    add("shadow", number(.shadow))
    if recipe.simulation?.supportsColour != false { add("colour", number(.colour)) }
    add("sharpness", number(.sharpness))
    add("noiseReduction", number(.noise))
    add("clarity", number(.clarity))
    return Node(fields)
  }
}
