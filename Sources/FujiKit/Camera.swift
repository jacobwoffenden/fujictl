import Foundation

public struct Camera: Equatable, Sendable {
  public let manufacturer: String
  public let operationCount: Int
  public let properties: [UInt16]
  public var bankPropertyCount: Int { properties.filter { (0xD18C...0xD1A4).contains($0) }.count }
  public internal(set) var status: BankStatus?
  public let model: String
  public let firmware: String
  public let usbID: String

  init(data: Data, response: Data, product: Int32) throws {
    var reply = Reader(bytes: response)
    guard try reply.word32() == response.count, try reply.word() == 3,
      try reply.word() == 0x2001
    else { throw DiscoveryError.invalidReply }
    _ = try reply.word32()  // Transaction ID

    var info = Reader(bytes: data)
    try info.skip(8)  // Standard version, extension ID and version
    _ = try info.string()
    try info.skip(2)  // Functional mode
    operationCount = try info.codes().count
    _ = try info.codes()  // Events
    properties = try info.codes()
    _ = try info.codes()  // Capture formats
    _ = try info.codes()  // Image formats
    manufacturer = try info.string()
    model = try info.string()
    firmware = try info.string()
    usbID = String(format: "04CB:%04X", product)
  }
}

enum DiscoveryError: String, LocalizedError {
  case missing = "No matching Fujifilm USB camera found."
  case ambiguous = "Multiple cameras match. Specify a model or connect only one matching camera."
  case invalidReply = "Invalid or unsuccessful PTP response."
  case timeout = "Camera discovery timed out. Check USB access and close other camera apps."
  var errorDescription: String? { rawValue }
}

struct Reader {
  mutating func codes() throws -> [UInt16] {
    let count = Int(try word32())
    guard count <= bytes.count / 2 else { throw DiscoveryError.invalidReply }
    return try (0..<count).map { _ in try word() }
  }

  var bytes: Data

  mutating func skip(_ count: Int) throws {
    guard count <= bytes.count else { throw DiscoveryError.invalidReply }
    bytes.removeFirst(count)
  }

  mutating func word() throws -> UInt16 {
    guard bytes.count >= 2 else { throw DiscoveryError.invalidReply }
    defer { bytes.removeFirst(2) }
    return bytes.withUnsafeBytes { UInt16(littleEndian: $0.loadUnaligned(as: UInt16.self)) }
  }

  mutating func word32() throws -> UInt32 {
    try UInt32(word()) | UInt32(word()) << 16
  }

  mutating func string() throws -> String {
    guard let count = bytes.popFirst() else { throw DiscoveryError.invalidReply }
    if count == 0 { return "" }
    let units = try (1..<count).map { _ in try word() }
    guard try word() == 0 else { throw DiscoveryError.invalidReply }
    return String(decoding: units, as: UTF16.self)
  }
}
