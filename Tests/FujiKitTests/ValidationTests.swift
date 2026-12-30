import Foundation
import Testing

@testable import FujiKit

private func validateFiles(_ files: [String: String]) throws -> [String] {
  let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: directory) }
  for (file, source) in files {
    let url = directory.appendingPathComponent(file)
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try source.write(to: url, atomically: true, encoding: .utf8)
  }
  return try ConfigurationValidator.validate(directory)
}

private func recipe(_ spec: String) -> String {
  """
  apiVersion: fujictl.dev/v1alpha1
  kind: Recipe
  metadata: {name: test}
  spec: \(spec)
  """
}

private let camera = """
  apiVersion: fujictl.dev/v1alpha1
  kind: Camera
  metadata: {name: x100v}
  spec: {model: X100V, slots: {C1: test}}
  """

@Test func referencesAcrossFiles() throws {
  let result = try validateFiles([
    "camera.yaml": camera, "recipes/test.yml": recipe("{filmSimulation: classic-chrome}"),
    "notes.txt": "ignored",
  ])
  #expect(result == ["camera/x100v", "recipe/test"])
}

@Test func exportedRecipesValidate() throws {
  let banks = (1...7).map { index in
    Recipe(
      profile: .x100v, slot: UInt16(index), name: index == 1 ? "Off" : "",
      raw: [
        .simulation: index == 7 ? 12 : 11, .colour: 0, .priority: 0, .grain: 6, .balance: 2,
        .redShift: 0, .blueShift: 0, .noise: 0x8000,
      ])
  }
  let result = try validateFiles(["export.yaml": RecipeExport.yaml(banks)])
  #expect(result.count == 8)
}

@Test(arguments: [
  "{}", "{highlight: -3}", "{highlight: 1.5}", "{shadow: 5}", "{colour: null}", "{clarity: '2'}",
  "{clarity: 6}", "{grain: {size: huge}}", "{grain: {strength: off, size: small}}",
  "{grain: {strenght: strong}}", "{whiteBalance: {red: 10}}",
  "{whiteBalance: {mode: auto, kelvin: 4900}}", "{whiteBalance: {kelvin: 10001}}",
  "{filmSimulation: reala-ace}", "{filmSimulation: acros-g, colour: 0}",
  "{filmSimulation: classic-chrome, monochromeWC: 1}", "{displayName: true}",
  "{colour: 1, colour: 0}", "{color: 2}",
])
func rejectsInvalidSpec(_ spec: String) {
  #expect(throws: ConfigurationError.self) { try validateFiles(["bad.yaml": recipe(spec)]) }
}

@Test func invalidCollections() {
  let good = recipe("{clarity: 0}")
  for source in [
    "", camera, good + "\n---\n" + good, good + "\n---\nspec: [",
    good.replacingOccurrences(of: "v1alpha1", with: "v2"),
    good.replacingOccurrences(of: "kind: Recipe", with: "kind: Unknown"),
    good + "\n---\n" + camera.replacingOccurrences(of: "C1:", with: "C8:"),
    good + "\n---\n" + camera.replacingOccurrences(of: "X100V", with: "X100VI"),
  ] {
    #expect(throws: ConfigurationError.self) { try validateFiles(["bad.yaml": source]) }
  }
  #expect(throws: ConfigurationError.self) { try validateFiles([:]) }
}

@Test func reportsEveryBadField() throws {
  do {
    _ = try validateFiles([
      "bad.yaml": recipe("{clarity: 9, whiteBalance: {blue: -10}, typo: true}")
    ])
    Issue.record("Accepted invalid fields")
  } catch let error as ConfigurationError {
    for path in ["spec.clarity", "spec.whiteBalance.blue", "spec.typo"] {
      #expect(error.issues.contains { $0.contains(path) })
    }
  }
}

@Test func partialSettings() throws {
  let valid = recipe(
    "{whiteBalance: {blue: -9}, highlight: +4, shadow: -2, clarity: 0, grain: {strength: off}}")
  let resources = try validateFiles(["partial.yaml": valid])
  #expect(resources == ["recipe/test"])
  #expect(throws: ConfigurationError.self) {
    try validateFiles(["invalid.yaml": recipe("{colour: 0, monochromeWC: 0}")])
  }
}
