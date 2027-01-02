import ArgumentParser
import FujiKit

struct Export: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Export all recipes and camera assignments to YAML, restoring the USB selector.")

  enum Format: String, ExpressibleByArgument { case yaml }
  @Option(name: .shortAndLong, help: "Output format.")
  var output: Format = .yaml

  func run() throws {
    let recipes = try MainActor.assumeIsolated { try Camera.recipes() }
    print(try RecipeExport.yaml(recipes), terminator: "")
  }
}
