import ArgumentParser
import Foundation
import FujiKit

struct Diff: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Compare declared settings with the X100V or a saved export.",
    discussion:
      "Live scans temporarily switch and restore the USB selector. Exit codes: 0 identical, 1 error, 2 differences."
  )

  @Option(name: .shortAndLong, help: "Desired YAML file or directory.")
  var file: String

  @Option(help: "Use a saved YAML export as current state instead of connecting to USB.")
  var against: String?

  func run() throws {
    let plan = try RecipePlan(file: URL(fileURLWithPath: file))
    let differences: [BankDifference]
    if let against {
      differences = try plan.differences(from: RecipePlan(file: URL(fileURLWithPath: against)))
    } else {
      let recipes = try MainActor.assumeIsolated { try Camera.recipes() }
      differences = try plan.differences(from: recipes)
    }
    guard !differences.isEmpty else {
      print("No differences.")
      return
    }
    for bank in differences {
      print("\(bank.slot) — \(bank.recipe)")
      for change in bank.changes {
        func render(_ value: String) -> String {
          change.field == "displayName" ? value.debugDescription : value
        }
        let before = change.inactive ? "<inactive>" : change.current.map(render) ?? "<not reported>"
        print("- \(change.field): \(before)")
        print("+ \(change.field): \(render(change.desired))")
      }
      print()
    }
    let count = differences.reduce(0) { $0 + $1.changes.count }
    print(
      "\(differences.count) bank\(differences.count == 1 ? " differs" : "s differ"), \(count) setting\(count == 1 ? " differs" : "s differ")"
    )
    throw ExitCode(2)
  }
}
