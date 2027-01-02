import Foundation

enum ScanError: LocalizedError, Equatable {
  case restore(UInt16)
  case refused(UInt16)
  var errorDescription: String? {
    switch self {
    case .restore(let slot):
      "Could not verify restoration to C\(slot). Check the camera selector before continuing."
    case .refused(let code): String(format: "Selector request failed (PTP 0x%04X).", code)
    }
  }
}

func readBanks(only requested: UInt16? = nil, send: (Data, Data?) throws -> (Data, Data)) throws
  -> [Recipe]
{
  let profile = CameraProfile.x100v
  if let requested, !profile.banks.contains(requested) { throw RecipeError.unavailable }
  var transaction: UInt8 = 0
  func transfer(_ command: Data, payload: Data? = nil) throws -> (Data, Data) {
    var packet = command
    transaction += 1
    packet[8] = transaction
    return try send(packet, payload)
  }

  func selector(set slot: UInt16? = nil) throws -> UInt16 {
    try bankSelector(set: slot, send: transfer)
  }

  let original = try selector()
  guard profile.banks.contains(original) else { throw RecipeError.unavailable }
  func read(_ slot: UInt16) throws -> Recipe {
    let status = try BankStatus(profile: profile, slot: slot) { try transfer($0) }
    guard status.mode == 6, let recipe = status.recipe else { throw RecipeError.unavailable }
    return recipe
  }
  // Prove the current bank can be read before attempting any selector change.
  let first = try read(original)
  if requested == original { return [first] }
  var recipes = requested == nil ? [first] : []
  let scan = Result<Void, Error> {
    for slot in profile.banks where slot != original && (requested == nil || requested == slot) {
      _ = try selector(set: slot)
      recipes.append(try read(slot))
    }
  }
  do { _ = try selector(set: original) } catch { throw ScanError.restore(original) }
  try scan.get()
  return recipes.sorted { $0.slot < $1.slot }
}

func bankSelector(set slot: UInt16? = nil, send: (Data, Data?) throws -> (Data, Data)) throws
  -> UInt16
{
  if let slot, !CameraProfile.x100v.banks.contains(slot) { throw RecipeError.unavailable }
  let key = FujiProperty.selector.rawValue
  let command = Data([
    16, 0, 0, 0, 1, 0, slot == nil ? 0x15 : 0x16, 0x10, 0, 0, 0, 0,
    UInt8(truncatingIfNeeded: key), UInt8(key >> 8), 0, 0,
  ])
  let (data, response) = try send(command, slot.map { Data([UInt8($0), 0]) })
  var reply = Reader(bytes: response)
  guard response.count >= 12, try reply.word32() == response.count, try reply.word() == 3 else {
    throw DiscoveryError.invalidReply
  }
  let code = try reply.word()
  guard code == 0x2001 else { throw ScanError.refused(code) }
  if let slot {
    guard try bankSelector(send: send) == slot else { throw RecipeError.changed }
    return slot
  }
  guard data.count == 2 else { throw DiscoveryError.invalidReply }
  var value = Reader(bytes: data)
  return try value.word()
}
