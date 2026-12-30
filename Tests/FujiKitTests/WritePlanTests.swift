import Testing

@testable import FujiKit

@Test func onlyManagedChangesArePlanned() throws {
  let desired = try plan("displayName: '', clarity: 0, whiteBalance: {red: 1}")
  let current = try plan(
    "displayName: Old, clarity: -2, whiteBalance: {red: 1, blue: 3}, filmSimulation: provia",
    slots: "C1: test, C2: test")
  let preview = try desired.preview(from: current)
  #expect(preview.map(\.slot) == ["C1"])
  let bank = try #require(preview.first)
  #expect(bank.settings.map(\.property) == [.name, .clarity])
  #expect(bank.settings.map(\.value) == [.name(""), .word(0)])
  #expect(try desired.preview(from: desired).isEmpty)
}

@Test func combinesGrainAndPreservesInheritedSize() throws {
  let desired = try plan("grain: {strength: strong, size: large}")
  let current = try plan("grain: {strength: off}")
  let preview = try desired.preview(from: current)
  let settings = preview.flatMap(\.settings)
  #expect(settings.map(\.value) == [.word(5)])
  #expect(settings.first?.changes.count == 2)
  let partial = try plan("grain: {strength: weak}")
  #expect(try partial.preview(from: desired).flatMap(\.settings).map(\.value) == [.word(4)])
  #expect(throws: ConfigurationError.self) { try partial.preview(from: current) }
}

@Test func previewAutoDRAndMonochromeShifts() throws {
  let desired = try plan(
    "filmSimulation: acros-g, dynamicRange: auto, monochromeWC: 0, whiteBalance: {red: 7, blue: 6}, sharpness: 3, noiseReduction: -4"
  )
  let reset = Recipe(
    profile: .x100v, slot: 1, name: "",
    raw: [
      .simulation: 16, .dynamicRange: 100, .monoWarm: 0, .redShift: 0, .blueShift: 0, .sharpness: 0,
      .noise: 0x2000,
    ])
  let settings = try desired.preview(from: [reset]).flatMap(\.settings)
  #expect(
    settings.map(\.property) == [
      .dynamicRange, .simulation, .monoWarm, .redShift, .blueShift, .sharpness, .noise,
    ])
  #expect(
    settings.map(\.value) == [
      .word(0xffff), .word(15), .word(0), .word(7), .word(6), .word(30), .word(0x8000),
    ])
}

@Test func previewKelvinBeforeSignedShifts() throws {
  let desired = try plan(
    "whiteBalance: {mode: colour-temperature, kelvin: 4900, blue: -4}, highlight: -2")
  let current = try plan("whiteBalance: {mode: auto, blue: 0}, highlight: 0")
  let settings = try desired.preview(from: current).flatMap(\.settings)
  #expect(settings.map(\.property) == [.balance, .kelvin, .blueShift, .highlight])
  #expect(settings.map(\.value) == [.word(0x8007), .word(4900), .word(0xfffc), .word(0xffec)])
}

@Test func previewRefusesIncompatibleInheritedSettings() throws {
  let desired = try plan("colour: 2")
  let current = try plan("filmSimulation: acros")
  #expect(throws: ConfigurationError.self) { try desired.preview(from: current) }
}
