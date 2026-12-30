import Testing
import Yams

@testable import FujiKit

@Test func exportsLinkedDocuments() throws {
  let labels = ["Kodak Portra", "Kodak Portra", "Off", "blue: #1", "ACROS", "", ""]
  let recipes = labels.enumerated().map { index, name in
    Recipe(
      profile: .x100v, slot: UInt16(index + 1), name: name,
      raw: [
        .simulation: 11, .priority: 0, .noise: 0x8000, .colour: 20, .grain: 3, .highlight: 0xFFF6,
        .balance: index == 1 ? 0x8007 : 2, .kelvin: 5600, .blueShift: 0xFFFB,
      ])
  }
  let yaml = try RecipeExport.yaml(recipes)
  #expect(try RecipeExport.yaml(recipes.reversed()) == yaml)
  let docs = try Array(compose_all(yaml: yaml))
  #expect(docs.count == 8)
  let camera = try #require(docs.last)
  #expect(camera["kind"]?.string == "Camera")
  var ids = Set<String>()
  for (index, recipe) in recipes.enumerated() {
    let doc = docs[index]
    let id = try #require(doc["metadata"]?["name"]?.string)
    #expect(ids.insert(id).inserted)
    #expect(camera["spec"]?["slots"]?["C\(recipe.slot)"]?.string == id)
    #expect(doc["spec"]?["displayName"]?.string == recipe.name)
  }
  let spec = try #require(docs.first?["spec"])
  #expect(spec["filmSimulation"]?.string == "classic-chrome")
  #expect(spec["whiteBalance"]?["kelvin"] == nil)
  #expect(docs[1]["spec"]?["whiteBalance"]?["kelvin"]?.int == 5600)
  #expect(spec["noiseReduction"]?.int == -4)
  #expect(spec["highlight"]?.int == -1)
  #expect(spec["whiteBalance"]?["blue"]?.int == -5)
  #expect(spec["grain"]?["size"]?.string == "small")
  #expect(throws: RecipeError.unavailable) { try RecipeExport.yaml([]) }
}

// Synthetic inputs based on X100V 3.01 menu checks and the saved export.
// C5 Auto WB shifts (+7 red, +6 blue) are menu-confirmed. C4 grain off can have several encodings.
@Test func verifiedMenuSettings() throws {
  let base: [FujiProperty: UInt16] = [
    .simulation: 11, .grain: 5, .chrome: 2, .blue: 2, .balance: 2, .redShift: 1, .blueShift: 0xFFFB,
    .dynamicRange: 0xFFFF, .priority: 0, .highlight: 10, .shadow: 10, .colour: 40,
    .sharpness: 0, .noise: 0x8000, .clarity: 30,
  ]
  func bank(_ slot: UInt16, _ name: String, _ overrides: [FujiProperty: UInt16]) -> Recipe {
    Recipe(profile: .x100v, slot: slot, name: name, raw: base.merging(overrides) { _, new in new })
  }
  let c3 = bank(3, "Kodak Ultramax", [:])
  let c4 = bank(
    4, "Kodak Ektar",
    [
      .grain: 6, .chrome: 3, .balance: 0x8007, .kelvin: 6050, .redShift: 3, .blueShift: 0,
      .shadow: 0xFFEC,
    ])
  let c5 = bank(
    5, "Kentmere Pan",
    [
      .simulation: 15, .monoWarm: 0, .monoGreen: 0, .chrome: 1, .blue: 1, .colour: 0,
      .sharpness: 30, .clarity: 10, .redShift: 7, .blueShift: 6,
    ])
  let fields: [FujiProperty] = [
    .simulation, .grain, .chrome, .blue, .balance, .dynamicRange, .priority, .highlight, .shadow,
    .colour, .sharpness, .noise, .clarity,
  ]
  #expect(
    fields.map(c3.display) == [
      "Classic Chrome", "Strong, Large", "Weak", "Weak", "Auto", "Auto", "Off", "+1", "+1", "+4",
      "0", "-4", "+3",
    ])
  #expect(
    fields.map(c4.display) == [
      "Classic Chrome", "Off", "Strong", "Weak", "Colour Temperature", "Auto", "Off", "+1", "-2",
      "+4", "0", "-4", "+3",
    ])
  #expect(
    fields.map(c5.display) == [
      "ACROS + G", "Strong, Large", "Off", "Off", "Auto", "Auto", "Off", "+1", "+1", "N/A", "+3",
      "-4", "+1",
    ])
  #expect(c5.raw[.colour] == 0)
  let recipes = [
    bank(1, "", [:]), bank(2, "", [:]), c3, c4, c5, bank(6, "", [:]), bank(7, "", [:]),
  ]
  let docs = try Array(compose_all(yaml: RecipeExport.yaml(recipes)))
  #expect(docs[2]["spec"]?["colour"]?.int == 4)
  #expect(docs[3]["spec"]?["whiteBalance"]?["kelvin"]?.int == 6050)
  #expect(docs[3]["spec"]?["grain"]?["size"] == nil)
  let mono = try #require(docs[4]["spec"])
  #expect(mono["whiteBalance"]?["mode"]?.string == "auto")
  #expect(mono["whiteBalance"]?["red"]?.int == 7)
  #expect(mono["whiteBalance"]?["blue"]?.int == 6)
  #expect(mono["colour"] == nil)
  #expect(mono["monochromeWC"]?.int == 0)
  #expect(mono["monochromeMG"]?.int == 0)
}
