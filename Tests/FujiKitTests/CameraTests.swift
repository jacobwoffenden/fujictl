import Foundation
import Testing

@testable import FujiKit

private let ok = Data([12, 0, 0, 0, 3, 0, 1, 32, 0, 0, 0, 0])

private func deviceInfo() -> Data {
  var data = Data([100, 0, 6, 0, 0, 0, 100, 0, 2, 70, 0, 0, 0, 0, 0])
  data.append(contentsOf: [1, 0, 0, 0, 1, 16])  // One operation
  data.append(Data(repeating: 0, count: 16))  // Four empty arrays
  for text in ["FUJIFILM", "X100V", "3.01", "private"] {
    data.append(UInt8(text.utf16.count + 1))
    data.append((text + "\0").data(using: .utf16LittleEndian)!)
  }
  return data
}

@Test func decodesDeviceInfo() throws {
  let camera = try Camera(data: deviceInfo(), response: ok, product: 0x02E5)
  #expect(camera.model == "X100V")
  #expect(camera.firmware == "3.01")
  #expect(camera.usbID == "04CB:02E5")
}

@Test func rejectsTruncatedInfoAndFailedCommands() {
  #expect(throws: DiscoveryError.self) {
    try Camera(data: deviceInfo().prefix(18), response: ok, product: 0)
  }
  var failed = ok
  failed[6] = 2
  #expect(throws: DiscoveryError.self) {
    try Camera(data: deviceInfo(), response: failed, product: 0)
  }
}

@Test func selection() throws {
  let camera = try Camera(data: deviceInfo(), response: ok, product: 0x02E5)
  #expect(camera.manufacturer == "FUJIFILM")
  #expect(camera.operationCount == 1)
  #expect(try Camera.select([camera], model: "x100v") == camera)
  #expect(throws: DiscoveryError.missing) { try Camera.select([camera], model: "X100VI") }
  #expect(throws: DiscoveryError.ambiguous) { try Camera.select([camera, camera], model: nil) }
}

@Test func readsBankWithoutSelecting() throws {
  var commands: [Data] = []
  let values = [Data([6, 0]), Data([1, 0]), Data([2, 65, 0, 0, 0]), Data([11, 0])]
  let status = try BankStatus { command in
    commands.append(command)
    return (values[commands.count - 1], ok)
  }
  #expect(commands.allSatisfy { $0[6] == 0x15 && $0[7] == 0x10 })
  #expect(commands.map { $0[12] } == [0x6E, 0x8C, 0x8D, 0x92])
  #expect(status.readable)
  #expect(status.name == "A")
  #expect(status.mode == 6)
  #expect(status.selector == 1)
  #expect(status.simulation == 11)
}

@Test func unavailableBank() throws {
  var unsupported = ok
  unsupported[6] = 0x0A
  let status = try BankStatus { _ in (Data(), unsupported) }
  #expect(!status.readable)
  #expect(status.selector == nil)
  #expect(throws: DiscoveryError.invalidReply) {
    try BankStatus { _ in (Data([1]), ok) }
  }
}
