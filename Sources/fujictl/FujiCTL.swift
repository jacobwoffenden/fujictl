import ArgumentParser
import FujiKit

@main
struct FujiCTL: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "fujictl", abstract: "Inspect Fujifilm cameras over USB.",
    subcommands: [Get.self, Describe.self, Export.self, Validate.self, Diff.self, Apply.self])
}

struct Get: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List resources.", subcommands: [Cameras.self, Recipes.self])
}

struct Cameras: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List connected Fujifilm USB cameras.", aliases: ["camera"])

  func run() throws {
    let cameras = try MainActor.assumeIsolated { try Camera.connected() }
    guard !cameras.isEmpty else {
      print("No Fujifilm USB cameras found.")
      return
    }
    print("MODEL\tFIRMWARE\tUSB ID")
    for camera in cameras {
      print("\(camera.model)\t\(camera.firmware)\t\t\(camera.usbID)")
    }
  }
}
