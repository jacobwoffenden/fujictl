import Foundation

// Bank encodings: https://github.com/zgrimz/fujifilm-ptp-reference/blob/main/docs/03-encodings.md
public enum FujiProperty: UInt16, CaseIterable, Sendable {
  case mode = 0xD16E
  case selector = 0xD18C
  case name = 0xD18D
  case dynamicRange = 0xD190
  case priority, simulation, monoWarm, monoGreen, grain, chrome, blue, skin
  case balance = 0xD199
  case redShift, blueShift, kelvin, highlight, shadow, colour, sharpness, noise, clarity
}

public enum CameraProfile: String, Sendable {
  case x100v = "X100V"
  public var banks: ClosedRange<UInt16> { 1...7 }
  var settings: [FujiProperty] {
    FujiProperty.allCases.filter { $0.rawValue >= FujiProperty.dynamicRange.rawValue }
  }
}

public enum FilmSimulation: UInt16, CaseIterable, Sendable {
  case provia = 1
  case velvia, astia, proHi, proStd, mono, monoYellow, monoRed, monoGreen, sepia
  case classicChrome, acros, acrosYellow, acrosRed, acrosGreen, eterna, classicNegative

  public var supportsMonochromeAdjustments: Bool {
    switch self {
    case .mono, .monoYellow, .monoRed, .monoGreen, .acros, .acrosYellow, .acrosRed, .acrosGreen:
      true
    default: false
    }
  }

  public var supportsColour: Bool { !supportsMonochromeAdjustments && self != .sepia }

  public static func display(_ code: UInt16) -> String {
    guard let film = Self(rawValue: code) else { return unknown(code) }
    switch film {
    case .provia: return "Provia"
    case .velvia: return "Velvia"
    case .astia: return "Astia"
    case .proHi: return "PRO Neg. Hi"
    case .proStd: return "PRO Neg. Std"
    case .mono: return "Monochrome"
    case .monoYellow: return "Monochrome + Ye"
    case .monoRed: return "Monochrome + R"
    case .monoGreen: return "Monochrome + G"
    case .sepia: return "Sepia"
    case .classicChrome: return "Classic Chrome"
    case .acros: return "ACROS"
    case .acrosYellow: return "ACROS + Ye"
    case .acrosRed: return "ACROS + R"
    case .acrosGreen: return "ACROS + G"
    case .eterna: return "Eterna"
    case .classicNegative: return "Classic Negative"
    }
  }
}

private func unknown(_ value: UInt16) -> String { String(format: "Unknown (0x%04X)", value) }

public struct Recipe: Sendable, Equatable {
  public let profile: CameraProfile
  public let slot: UInt16
  public let name: String
  // Keep inactive and unrecognised values for lossless inspection.
  public let raw: [FujiProperty: UInt16]
  public var simulation: FilmSimulation? { raw[.simulation].flatMap(FilmSimulation.init) }
  static let noiseCodes: [UInt16] = [
    0x8000, 0x7000, 0x4000, 0x3000, 0x2000, 0x1000, 0, 0x6000, 0x5000,
  ]
  public var noiseReduction: Int? {
    guard let code = raw[.noise] else { return nil }
    return Self.noiseCodes.firstIndex(of: code).map { $0 - 4 }
  }

  public func display(_ key: FujiProperty) -> String {
    if key == .colour && simulation?.supportsColour == false { return "N/A" }
    guard let code = raw[key] else { return "Unavailable" }
    func lookup(_ names: [UInt16: String]) -> String { names[code] ?? unknown(code) }
    func signed(_ value: Int) -> String { value > 0 ? "+\(value)" : String(value) }
    let value = Int(Int16(bitPattern: code))
    switch key {
    case .simulation: return FilmSimulation.display(code)
    case .dynamicRange, .priority, .balance: return lookup(key.labels)
    case .redShift, .blueShift: return signed(value)
    case .kelvin: return "\(code) K"
    case .grain:
      return lookup([
        1: "Off", 2: "Weak, Small", 3: "Strong, Small", 4: "Weak, Large", 5: "Strong, Large",
        6: "Off", 7: "Off",
      ])
    case .chrome, .blue, .skin: return lookup(key.labels)
    case .noise: return noiseReduction.map(signed) ?? unknown(code)
    case .highlight, .shadow, .colour, .sharpness, .clarity, .monoWarm, .monoGreen:
      return value % 10 == 0 ? signed(value / 10) : String(format: "%+.1f", Double(value) / 10)
    default: return unknown(code)
    }
  }
}

extension FujiProperty {
  var labels: [UInt16: String] {
    switch self {
    case .dynamicRange: return [100: "DR100", 200: "DR200", 400: "DR400", 0xFFFF: "Auto"]
    case .priority: return [0: "Off", 1: "Weak", 2: "Strong", 0x8000: "Auto"]
    case .balance:
      return [
        2: "Auto", 4: "Daylight", 6: "Incandescent", 8: "Underwater",
        0x8001: "Fluorescent 1", 0x8002: "Fluorescent 2", 0x8003: "Fluorescent 3",
        0x8006: "Shade", 0x8007: "Colour Temperature", 0x8008: "Custom 1", 0x8009: "Custom 2",
        0x800A: "Custom 3",
      ]
    case .chrome, .blue, .skin: return [1: "Off", 2: "Weak", 3: "Strong"]
    default: return [:]
    }
  }
}
