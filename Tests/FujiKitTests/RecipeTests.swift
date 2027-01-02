import Foundation
import Testing

@testable import FujiKit

// C1, X100V firmware 3.01. Values in wire order from 0xD190 to 0xD1A2.
// The owner confirmed every setting displayed for Kodak Portra in the camera menu.
// Monochrome axes, smooth skin and inactive Kelvin are USB observations only.
private let portra: [UInt16] = [
  400, 0, 11, 0, 0, 3, 3, 2, 1, 2, 1, 0xFFFB, 10000, 0xFFF6, 0xFFF6, 20, 0xFFEC, 0x8000, 0,
]

private func readBank(_ selectors: [UInt16], requests: inout [UInt16]) throws -> BankStatus {
  var banks = selectors.makeIterator()
  return try BankStatus(slot: 1) { data in
    #expect(data.count == 16 && data[6] == 0x15 && data[7] == 0x10)
    let code = UInt16(data[12]) | (UInt16(data[13]) << 8)
    requests.append(code)
    let ok = Data([12, 0, 0, 0, 3, 0, 1, 32, data[8], 0, 0, 0])
    let value: UInt16
    switch code {
    case 0xD16E: value = 6
    case 0xD18C:
      let next = banks.next()
      value = try #require(next)
    case 0xD18D: return (Data([13]) + Data("Kodak Portra\0".utf16.flatMap { [UInt8($0), 0] }), ok)
    case 0xD190...0xD1A2: value = portra[Int(code - 0xD190)]
    default: throw DiscoveryError.invalidReply
    }
    return (Data([UInt8(truncatingIfNeeded: value), UInt8(value >> 8)]), ok)
  }
}

@Test func portraRegression() throws {
  var requests: [UInt16] = []
  let status = try readBank([1, 1], requests: &requests)
  let recipe = try #require(status.recipe)
  #expect(recipe.name == "Kodak Portra")
  #expect(recipe.raw.count == 19)
  #expect(recipe.simulation == .classicChrome)
  #expect(recipe.raw[.kelvin] == 10000)
  #expect(requests.last == 0xD18C)
  let expected = [
    "DR400", "Off", "Classic Chrome", "0", "0", "Strong, Small", "Strong", "Weak", "Off", "Auto",
    "+1", "-5", "10000 K", "-1", "-1", "+2", "-2", "-4", "0",
  ]
  #expect(CameraProfile.x100v.settings.map(recipe.display) == expected)
}

@Test func refusesWrongBank() {
  var requests: [UInt16] = []
  #expect(throws: RecipeError.mismatch(2)) { try readBank([2], requests: &requests) }
  #expect(requests == [0xD16E, 0xD18C])
}

@Test func discardsChangedBank() {
  var requests: [UInt16] = []
  #expect(throws: RecipeError.changed) { try readBank([1, 2], requests: &requests) }
}

@Test func preservesUnknownAndMissingSettings() {
  let recipe = Recipe(profile: .x100v, slot: 1, name: "", raw: [.simulation: 0xFFFF, .noise: 123])
  #expect(recipe.display(.simulation) == "Unknown (0xFFFF)")
  #expect(recipe.display(.noise) == "Unknown (0x007B)")
  #expect(recipe.display(.grain) == "Unavailable")
}

// X100V 3.01, C2. Synthetic wire values reconstructed from the saved export.
// Expected settings independently confirmed in the camera menu.
@Test func fujicolorProRegression() {
  let recipe = Recipe(
    profile: .x100v, slot: 2, name: "Fujicolor Pro",
    raw: [
      .simulation: 0x11, .dynamicRange: 400, .priority: 0, .grain: 3, .chrome: 3, .blue: 2,
      .balance: 0x8007, .kelvin: 4900, .redShift: 0, .blueShift: 0xFFFC,
      .highlight: 0xFFEC, .shadow: 40, .colour: 40, .sharpness: 0xFFEC, .noise: 0x8000,
      .clarity: 0xFFD8,
    ])
  let expected: [FujiProperty: String] = [
    .simulation: "Classic Negative", .dynamicRange: "DR400", .priority: "Off",
    .grain: "Strong, Small", .chrome: "Strong", .blue: "Weak",
    .balance: "Colour Temperature", .kelvin: "4900 K", .redShift: "0", .blueShift: "-4",
    .highlight: "-2", .shadow: "+4", .colour: "+4", .sharpness: "-2", .noise: "-4", .clarity: "-4",
  ]
  for (key, value) in expected {
    #expect(recipe.display(key) == value)
  }
}
