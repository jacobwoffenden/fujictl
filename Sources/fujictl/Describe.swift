import ArgumentParser
import Foundation
import FujiKit

struct Describe: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Show device details and conditions.",
    subcommands: [DescribeCamera.self, DescribeRecipe.self])
}

struct DescribeCamera: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "camera", abstract: "Inspect a camera without changing settings.",
    aliases: ["cameras"])

  @Argument(help: "Camera model, required when multiple cameras are connected.")
  var model: String?

  func run() throws {
    let camera = try MainActor.assumeIsolated { try Camera.describe(model: model) }
    let status = camera.status
    let mode = status?.mode.map { $0 == 6 ? "RAW Conversion / Backup Restore" : hex($0) }
    let bank = status?.selector.map { (1...7).contains($0) ? "C\($0)" : hex($0) }
    let film = status?.simulation.map(FilmSimulation.display)
    let readable = status.map { $0.readable ? "True" : "False" } ?? "Unknown"
    let reason =
      status.map { $0.readable ? "BankPropertiesAccessible" : "BankPropertiesUnavailable" }
      ?? "UnverifiedModel"
    let ready =
      status?.readable == false
      ? "False     BankPropertiesUnavailable" : "True      PTPSessionEstablished"
    let ids = camera.usbID.split(separator: ":")
    print(
      """
      Name:               \(camera.model)
      Manufacturer:       \(camera.manufacturer)
      Firmware:           \(camera.firmware)

      Connection:
        Transport:        USB
        Mode:             \(mode ?? "Unknown")
        Vendor ID:        0x\(ids[0])
        Product ID:       0x\(ids[1])
        Protocol:         PTP

      Capabilities:
        Custom Banks:     \(CameraProfile(rawValue: camera.model).map { String($0.banks.count) } ?? "Unknown")
        Recipe Writing:   Unverified
        RAW Conversion:   Unverified

      Custom Settings:
        Bank Selector:    \(bank ?? "Unknown")
        Recipe:           \(status?.name ?? "Unknown")
        Film Simulation:  \(film ?? "Unknown")

      PTP (advertised):
        Operations:       \(camera.operationCount)
        Properties:       \(camera.properties.count)
        Bank Properties:  \(camera.bankPropertyCount)

      Conditions:
        TYPE              STATUS    REASON
        Connected         True      USBDeviceDetected
        Ready             \(ready)
        RecipeReadable    \(readable.padding(toLength: 10, withPad: " ", startingAt: 0))\(reason)
        RecipeWritable    Unknown   NotTested
      """)
    if status?.readable == false {
      print("\nCheck that CONNECTION MODE is set to USB RAW CONV./BACKUP RESTORE.")
    }
  }

  private func hex(_ code: UInt16) -> String { String(format: "0x%04X", code) }
}
