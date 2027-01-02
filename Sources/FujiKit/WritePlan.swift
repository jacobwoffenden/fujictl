// A preview contains no transport and cannot send commands to a camera.
public struct BankPreview: Sendable, Equatable {
  public struct Setting: Sendable, Equatable {
    public let property: FujiProperty
    public let value: Value
    public let changes: [BankDifference.Change]
  }

  public enum Value: Sendable, Equatable {
    case word(UInt16)
    case name(String)
  }

  public let slot: String
  public let recipe: String
  public let settings: [Setting]
}

extension RecipePlan {
  public func preview(from recipes: [Recipe]) throws -> [BankPreview] {
    try preview(current: Self.currentFields(recipes))
  }

  public func preview(from snapshot: RecipePlan) throws -> [BankPreview] {
    try preview(current: snapshot.assignments.mapValues(\.fields))
  }

  // Order dependencies before their adjustments. Grain shares a single property.
  private static let order: [(FujiProperty, [String])] = [
    (.name, ["displayName"]), (.priority, ["dynamicRangePriority"]),
    (.dynamicRange, ["dynamicRange"]),
    (.simulation, ["filmSimulation"]), (.monoWarm, ["monochromeWC"]),
    (.monoGreen, ["monochromeMG"]),
    (.grain, ["grain.strength", "grain.size"]), (.chrome, ["colourChromeEffect"]),
    (.blue, ["colourChromeFxBlue"]), (.balance, ["whiteBalance.mode"]),
    (.kelvin, ["whiteBalance.kelvin"]), (.redShift, ["whiteBalance.red"]),
    (.blueShift, ["whiteBalance.blue"]),
    (.highlight, ["highlight"]), (.shadow, ["shadow"]), (.colour, ["colour"]),
    (.sharpness, ["sharpness"]), (.noise, ["noiseReduction"]), (.clarity, ["clarity"]),
  ]

  private func preview(current: [String: [String: String]]) throws -> [BankPreview] {
    try compare(current).map { bank in
      guard let assigned = assignments[bank.slot], let existing = current[bank.slot] else {
        throw RecipeError.unavailable
      }
      let effective = existing.merging(assigned.fields) { _, desired in desired }
      var settings: [BankPreview.Setting] = []
      for (property, fields) in Self.order {
        let changes = bank.changes.filter { fields.contains($0.field) }
        guard let first = changes.first else { continue }
        guard let encoded = Self.encode(property, first.desired, effective) else {
          let hint =
            property == .grain
            ? "Specify both grain strength and size when enabling grain."
            : "Cannot encode this value."
          throw ConfigurationError(issues: ["\(bank.slot) \(first.field): \(hint)"])
        }
        settings.append(.init(property: property, value: encoded, changes: changes))
      }
      guard settings.flatMap(\.changes).count == bank.changes.count else {
        throw ConfigurationError(issues: ["\(bank.slot): unmapped recipe field"])
      }
      return BankPreview(slot: bank.slot, recipe: bank.recipe, settings: settings)
    }
  }

  private static func encode(_ property: FujiProperty, _ value: String, _ fields: [String: String])
    -> BankPreview.Value?
  {
    switch property {
    case .name:
      guard !value.utf8.contains(0), value.utf16.count < 255 else { return nil }
      return .name(value)
    case .simulation:
      guard
        let film = FilmSimulation.allCases.first(where: {
          RecipeExport.slug(FilmSimulation.display($0.rawValue)) == value
        })
      else { return nil }
      return .word(film.rawValue)
    case .dynamicRange, .priority, .balance, .chrome, .blue:
      guard
        let code = property.labels.first(where: {
          $0.value == value || RecipeExport.slug($0.value) == value
        })?.key
      else { return nil }
      return .word(code)
    case .grain:
      switch (fields["grain.strength"], fields["grain.size"]) {
      case ("off", _): return .word(1)
      case ("weak", "small"): return .word(2)
      case ("strong", "small"): return .word(3)
      case ("weak", "large"): return .word(4)
      case ("strong", "large"): return .word(5)
      default: return nil
      }
    case .noise:
      guard let n = Int(value), (-4...4).contains(n) else { return nil }
      return .word(Recipe.noiseCodes[n + 4])
    case .kelvin, .redShift, .blueShift:
      guard let n = Int16(value) else { return nil }
      return .word(UInt16(bitPattern: n))
    case .highlight, .shadow, .colour, .sharpness, .clarity, .monoWarm, .monoGreen:
      guard let n = Int(value), let scaled = Int16(exactly: n * 10) else { return nil }
      return .word(UInt16(bitPattern: scaled))
    case .mode, .selector, .skin: return nil
    }
  }
}
