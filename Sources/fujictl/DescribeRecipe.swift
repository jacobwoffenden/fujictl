import ArgumentParser
import Foundation
import FujiKit

struct DescribeRecipe: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "recipe", abstract: "Read an X100V bank and restore the original USB selector.")

  @Argument(help: "Recipe bank (C1–C7).")
  var slot: String

  func run() throws {
    guard let number = CameraProfile.x100v.banks.first(where: { "C\($0)" == slot.uppercased() })
    else { throw ValidationError("Expected a bank from C1 to C7.") }
    let recipe = try MainActor.assumeIsolated { try Camera.recipe(slot: number) }
    func field(_ label: String, _ value: String) {
      print((label + ":").padding(toLength: 21, withPad: " ", startingAt: 0) + value)
    }
    field("Name", recipe.name.isEmpty ? "(unnamed)" : recipe.name)
    field("Slot", "C\(recipe.slot)")
    field("Camera", recipe.profile.rawValue)
    print()
    field("Film Simulation", recipe.display(.simulation))
    field("Dynamic Range", recipe.display(.dynamicRange))
    field("D-Range Priority", recipe.display(.priority))
    print("\nWhite Balance:")
    field("  Mode", recipe.display(.balance))
    if recipe.raw[.balance] == 0x8007 { field("  Temperature", recipe.display(.kelvin)) }
    field("  Red", recipe.display(.redShift))
    field("  Blue", recipe.display(.blueShift))
    print()
    field("Grain", recipe.display(.grain))
    field("Colour Chrome", recipe.display(.chrome))
    field("Colour Chrome Blue", recipe.display(.blue))
    if recipe.simulation?.supportsMonochromeAdjustments == true {
      field("Monochrome WC", recipe.display(.monoWarm))
      field("Monochrome MG", recipe.display(.monoGreen))
    }
    print()
    field("Highlight", recipe.display(.highlight))
    field("Shadow", recipe.display(.shadow))
    field("Colour", recipe.display(.colour))
    field("Sharpness", recipe.display(.sharpness))
    field("Noise Reduction", recipe.display(.noise))
    field("Clarity", recipe.display(.clarity))
  }
}
