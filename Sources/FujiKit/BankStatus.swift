import Foundation

public struct BankStatus: Equatable, Sendable {
  public let mode: UInt16?
  public let selector: UInt16?
  public let name: String?
  public let simulation: UInt16?
  public var readable: Bool { selector != nil && name != nil && simulation != nil }

  public let recipe: Recipe?

  init(profile: CameraProfile = .x100v, slot: UInt16? = nil, send: (Data) throws -> (Data, Data))
    throws
  {
    var transaction: UInt8 = 0
    func read(_ key: FujiProperty) throws -> Reader? {
      let property = key.rawValue
      transaction += 1
      // GetDevicePropValue, one UInt32 parameter, no outgoing data.
      let command = Data([
        16, 0, 0, 0, 1, 0, 0x15, 0x10, transaction, 0, 0, 0,
        UInt8(truncatingIfNeeded: property), UInt8(property >> 8), 0, 0,
      ])
      let (data, response) = try send(command)
      var reply = Reader(bytes: response)
      guard response.count >= 12, try reply.word32() == response.count,
        try reply.word() == 3
      else { throw DiscoveryError.invalidReply }
      switch try reply.word() {
      case 0x200A: return nil
      case 0x2001: return Reader(bytes: data)
      default: throw DiscoveryError.invalidReply
      }
    }
    func scalar(_ property: FujiProperty) throws -> UInt16? {
      guard var value = try read(property) else { return nil }
      guard value.bytes.count == 2 else { throw DiscoveryError.invalidReply }
      return try value.word()
    }
    mode = try scalar(.mode)
    selector = try scalar(.selector)
    if let slot {
      guard let current = selector else { throw RecipeError.unavailable }
      guard current == slot else { throw RecipeError.mismatch(current) }
    }
    var label = try read(.name)
    name = try label?.string()
    if let slot {
      guard let name else { throw RecipeError.unavailable }
      var values: [FujiProperty: UInt16] = [:]
      for key in profile.settings { values[key] = try scalar(key) }
      guard try scalar(.selector) == slot else { throw RecipeError.changed }
      guard let film = values[.simulation] else { throw RecipeError.unavailable }
      simulation = film
      recipe = Recipe(profile: profile, slot: slot, name: name, raw: values)
    } else {
      simulation = try scalar(.simulation)
      recipe = nil
    }
  }
}

enum RecipeError: LocalizedError, Equatable {
  case unavailable
  case mismatch(UInt16)
  case changed, unsupported
  var errorDescription: String? {
    switch self {
    case .unavailable: "Recipe unavailable. Check USB RAW CONV./BACKUP RESTORE mode."
    case .mismatch(let current):
      "The camera selector reports C\(current). Read-only inspection cannot switch banks."
    case .changed: "Bank selector changed or became unavailable. Discarded partial results."
    case .unsupported: "Recipe inspection currently supports only the X100V."
    }
  }
}
