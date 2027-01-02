import Foundation
import Testing

@testable import FujiKit

private struct MockBanks {
  var current: UInt8 = 4
  var writes: [UInt8] = []
  var failAt: UInt8?
  var ignoreRestore = false

  mutating func send(_ packet: Data, _ payload: Data?) throws -> (Data, Data) {
    let ok = Data([12, 0, 0, 0, 3, 0, 1, 32, packet[8], 0, 0, 0])
    if let payload {
      #expect(Array(packet[6...7]) == [0x16, 0x10])
      #expect(Array(packet[12...]) == [0x8C, 0xD1, 0, 0])
      #expect(payload.count == 2 && payload[1] == 0)
      writes.append(payload[0])
      if !ignoreRestore || payload[0] != 4 { current = payload[0] }
      return (Data(), ok)
    }
    #expect(Array(packet[6...7]) == [0x15, 0x10])
    switch packet[12] {
    case 0x8C: return (Data([current, 0]), ok)
    case 0x6E: return (Data([6, 0]), ok)
    case 0x8D:
      if current == failAt { throw DiscoveryError.timeout }
      return (Data([2, 48 + current, 0, 0, 0]), ok)
    default: return (Data([11, 0]), ok)
    }
  }

  mutating func scan(only slot: UInt16? = nil) throws -> [Recipe] {
    try readBanks(only: slot) { try send($0, $1) }
  }
}

@Test func restoresOriginalAndOrdersResults() throws {
  var mock = MockBanks()
  let recipes = try mock.scan()
  #expect(recipes.map(\.name) == ["1", "2", "3", "4", "5", "6", "7"])
  #expect(mock.writes == [1, 2, 3, 5, 6, 7, 4])
  #expect(mock.current == 4)
}

@Test func restoresOnReadFailure() {
  var mock = MockBanks(failAt: 2)
  #expect(throws: DiscoveryError.timeout) { try mock.scan() }
  #expect(mock.writes == [1, 2, 4])
}

@Test func detectsFailedRestoration() {
  var mock = MockBanks(ignoreRestore: true)
  #expect(throws: ScanError.restore(4)) { try mock.scan() }
}

@Test func invalidInitialBankNeverWrites() {
  var mock = MockBanks(current: 0)
  #expect(throws: RecipeError.unavailable) { try mock.scan() }
  #expect(mock.writes.isEmpty)
}

@Test func readsOnlyTargetAndRestores() throws {
  var mock = MockBanks()
  let recipes = try mock.scan(only: 2)
  #expect(recipes.map(\.slot) == [2])
  #expect(mock.writes == [2, 4])
  #expect(mock.current == 4)
}

@Test func currentAndInvalidSlotsNeverWrite() throws {
  var mock = MockBanks()
  let recipes = try mock.scan(only: 4)
  #expect(recipes.map(\.slot) == [4])
  #expect(throws: RecipeError.unavailable) { try mock.scan(only: 8) }
  #expect(mock.writes.isEmpty)
}
