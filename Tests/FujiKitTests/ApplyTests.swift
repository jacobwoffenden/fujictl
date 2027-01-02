import Foundation
import Testing

@testable import FujiKit

// Deterministic in-memory USB camera. No physical transport is constructed.
private final class SimulatedCamera {
  var selector: UInt8 = 4
  var banks: [UInt8: [FujiProperty: Data]] = [:]
  var attempts: [FujiProperty] = []
  var targets: [UInt8] = []
  var messages: [String] = []
  var refuse: FujiProperty?
  var ignore: FujiProperty?
  var sideEffect = false
  var failRestore = false
  var lastTransaction: UInt32 = 0
  var onFirstWrite: (() throws -> Void)?
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

  init() {
    var bank = Dictionary(
      uniqueKeysWithValues: CameraProfile.x100v.settings.map { ($0, Data([0, 0])) })
    bank[.name] = Data([0])
    bank[.simulation] = Data([1, 0])
    bank[.grain] = Data([6, 0])
    bank[.dynamicRange] = Data([100, 0])
    bank[.balance] = Data([2, 0])
    bank[.kelvin] = Data([16, 39])
    bank[.noise] = Data([0, 32])
    for key in [FujiProperty.chrome, .blue, .skin] { bank[key] = Data([1, 0]) }
    for slot: UInt8 in 1...7 { banks[slot] = bank }
  }
  deinit { try? FileManager.default.removeItem(at: root) }

  func apply(_ desired: RecipePlan, confirm: ([BankPreview]) -> Bool = { _ in true }) throws {
    lastTransaction = 0
    try desired.execute(
      firmware: "3.01", backupRoot: root, confirm: confirm, report: { self.messages.append($0) },
      send: send)
  }

  func send(_ packet: Data, _ payload: Data?) throws -> (Data, Data) {
    var reader = Reader(bytes: Data(packet[8...]))
    let id = try reader.word32()
    #expect(id == lastTransaction + 1)
    lastTransaction = id
    guard let key = FujiProperty(rawValue: try reader.word()) else {
      throw DiscoveryError.invalidReply
    }
    var reply = Data([12, 0, 0, 0, 3, 0, 1, 32]) + packet[8..<12]
    if let payload {
      #expect(packet[6] == 0x16)
      if key == .selector {
        if !(failRestore && payload[0] == 4 && !attempts.isEmpty) { selector = payload[0] }
      } else {
        if attempts.isEmpty { try onFirstWrite?() }
        attempts.append(key)
        targets.append(selector)
        if refuse == key {
          reply[6] = 0x1C
        } else if ignore != key {
          banks[selector]?[key] = payload
        }
        if sideEffect { banks[selector]?[.skin] = Data([3, 0]) }
      }
      return (Data(), reply)
    }
    #expect(packet[6] == 0x15)
    if key == .selector { return (Data([selector, 0]), reply) }
    if key == .mode { return (Data([6, 0]), reply) }
    guard let bytes = banks[selector]?[key] else {
      reply[6] = 0x0A
      return (Data(), reply)
    }
    return (bytes, reply)
  }
}

@Test func verifiedApplyAndRepeat() throws {
  let camera = SimulatedCamera()
  let desired = try plan(
    "displayName: Test, filmSimulation: classic-chrome, grain: {strength: strong, size: small}, whiteBalance: {red: 1, blue: -5}, noiseReduction: -4"
  )
  let root = camera.root
  camera.onFirstWrite = {
    let folder = try #require(
      FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil).first)
    let yaml = folder.appendingPathComponent("recipes.yaml")
    #expect(try ConfigurationValidator.validate(yaml).count == 8)
    let raw = try Data(contentsOf: folder.appendingPathComponent("raw.json"))
    let object = try #require(JSONSerialization.jsonObject(with: raw) as? [String: Any])
    let banks = try #require(object["banks"] as? [String: [String: Any]])
    #expect(banks.count == 7)
    let props = try #require(banks["C1"]?["properties"] as? [String: String])
    #expect(props.count == 19)
    #expect(props["0xD192"] == "0x0001")
    #expect(object["selector"] as? Int == 4)
  }
  try camera.apply(desired)
  #expect(camera.attempts == [.name, .simulation, .grain, .redShift, .blueShift, .noise])
  #expect(Set(camera.targets) == [1])
  #expect(camera.banks[1]?[.name] == Data([5, 84, 0, 101, 0, 115, 0, 116, 0, 0, 0]))
  #expect(camera.banks[1]?[.blueShift] == Data([251, 255]))
  #expect(camera.selector == 4)
  try camera.apply(desired) { _ in
    Issue.record("Prompted with no changes")
    return false
  }
  #expect(camera.attempts.count == 6)
  #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).count == 1)
}

@Test func cancelAndStaleStatePreventWrites() throws {
  let camera = SimulatedCamera()
  let desired = try plan("clarity: 2")
  #expect(throws: ApplyFailure.self) { try camera.apply(desired) { _ in false } }
  #expect(!FileManager.default.fileExists(atPath: camera.root.path))
  #expect(throws: ApplyFailure.self) {
    try camera.apply(desired) { _ in
      camera.banks[1]?[.shadow] = Data([10, 0])
      return true
    }
  }
  #expect(camera.attempts.isEmpty)
  #expect(camera.selector == 4)
}

@Test func failedBackupPreventsWrites() throws {
  let camera = SimulatedCamera()
  try Data().write(to: camera.root)
  let desired = try plan("clarity: 2")
  #expect(throws: (any Error).self) { try camera.apply(desired) }
  #expect(camera.attempts.isEmpty)
}

@Test func incompleteSnapshotPreventsWrites() throws {
  let camera = SimulatedCamera()
  camera.banks[7]?[.skin] = nil
  let desired = try plan("clarity: 2")
  #expect(throws: ApplyFailure.self) { try camera.apply(desired) }
  #expect(camera.attempts.isEmpty)
}

@Test func partialFailureStopsAndKeepsBackup() throws {
  let camera = SimulatedCamera()
  camera.refuse = .sharpness
  let desired = try plan("highlight: 1, sharpness: 2, clarity: 1", slots: "C1: test, C2: test")
  do {
    try camera.apply(desired)
    Issue.record("Unexpected success")
  } catch let error as ApplyFailure {
    #expect(error.message.contains("0x201C"))
    #expect(error.message.contains("Verified 1 write."))
    #expect(error.message.contains(camera.root.path))
  }
  #expect(camera.attempts == [.highlight, .sharpness])
  #expect(camera.selector == 4)
  #expect(try FileManager.default.contentsOfDirectory(atPath: camera.root.path).count == 1)
}

@Test func readBackRejectsIgnoredWritesAndSideEffects() throws {
  let desired = try plan("shadow: 1, clarity: 1")
  for sideEffect in [false, true] {
    let camera = SimulatedCamera()
    if sideEffect { camera.sideEffect = true } else { camera.ignore = .shadow }
    #expect(throws: ApplyFailure.self) { try camera.apply(desired) }
    #expect(camera.attempts == [.shadow])
    #expect(camera.selector == 4)
  }
}

@Test func selectorRestorationFailureIsReported() throws {
  let camera = SimulatedCamera()
  camera.failRestore = true
  let desired = try plan("clarity: 2")
  #expect(throws: ApplyFailure.self) { try camera.apply(desired) }
  #expect(camera.selector == 1)
}
