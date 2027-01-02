import Foundation
import Testing

@testable import FujiKit

func plan(_ spec: String, slots: String = "C1: test") throws -> RecipePlan {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let yaml = """
    apiVersion: fujictl.dev/v1alpha1
    kind: Camera
    metadata: {name: x100v}
    spec: {model: X100V, slots: {\(slots)}}
    ---
    apiVersion: fujictl.dev/v1alpha1
    kind: Recipe
    metadata: {name: test}
    spec: {\(spec)}
    """
  try yaml.write(to: file, atomically: true, encoding: .utf8)
  return try RecipePlan(file: file)
}

@Test func ignoresUnmanagedBanksAndNestedFields() throws {
  let desired = try plan("whiteBalance: {red: +1}")
  let current = try plan(
    "displayName: Test, clarity: 4, whiteBalance: {red: 1, blue: -3}", slots: "C1: test, C2: test")
  #expect(try desired.differences(from: current).isEmpty)
}

@Test func comparesZeroAndEmptyName() throws {
  let desired = try plan("displayName: '', clarity: 0, whiteBalance: {blue: 0}")
  let current = try plan("displayName: Test, clarity: -2, whiteBalance: {blue: -3}")
  let delta = try desired.differences(from: current)
  let bank = try #require(delta.first)
  #expect(bank.changes.map(\.field) == ["clarity", "displayName", "whiteBalance.blue"])
  #expect(bank.changes.map(\.current) == ["-2", "Test", "-3"])
  #expect(bank.changes.map(\.desired) == ["0", "", "0"])
}

@Test func liveAndOfflineDiffAgree() throws {
  let desired = try plan(
    "filmSimulation: acros-g, monochromeWC: 0, grain: {strength: strong, size: small}")
  let current = try plan("filmSimulation: provia, grain: {strength: off}")
  let live = Recipe(
    profile: .x100v, slot: 1, name: "", raw: [.simulation: 1, .grain: 6, .monoWarm: 0])
  let delta = try desired.differences(from: [live])
  #expect(try desired.differences(from: current) == delta)
  #expect(
    delta.flatMap(\.changes).filter(\.inactive).map(\.field) == ["grain.size", "monochromeWC"])
}

@Test func incompatibleInheritedModeAndMissingBankFail() throws {
  let desired = try plan("whiteBalance: {kelvin: 4900}")
  let current = try plan("whiteBalance: {mode: auto}")
  #expect(throws: ConfigurationError.self) { try desired.differences(from: current) }
  #expect(throws: ConfigurationError.self) { try desired.differences(from: []) }
}
