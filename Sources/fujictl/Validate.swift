import ArgumentParser
import Foundation
import FujiKit

struct Validate: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Validate X100V recipes and camera assignments offline.")

  @Option(name: .shortAndLong, help: "YAML file or directory.")
  var file: String

  func run() throws {
    let resources = try ConfigurationValidator.validate(URL(fileURLWithPath: file))
    for resource in resources { print("\(resource) valid") }
  }
}
