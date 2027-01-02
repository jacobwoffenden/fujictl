import ArgumentParser
import Foundation
import FujiKit

struct Apply: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Preview or interactively apply X100V recipes.",
    discussion:
      "Live operations temporarily switch the USB selector. Writes require interactive confirmation and a verified backup."
  )

  @Flag(help: "Show proposed properties without writing them.")
  var dryRun = false

  @Option(name: .shortAndLong, help: "Desired YAML file or directory.")
  var file: String

  @Option(help: "Use a saved YAML export instead of connecting to USB.")
  var against: String?

  @Option(help: "Limit planning and writes to one assigned bank (C1–C7).")
  var slot: String?

  func validate() throws {
    if !dryRun && against != nil { throw ValidationError("--against requires --dry-run.") }
    if !dryRun && (isatty(STDIN_FILENO) != 1 || isatty(STDOUT_FILENO) != 1) {
      throw ValidationError(
        "Live apply requires an interactive terminal. Use --dry-run to preview.")
    }
  }

  func run() throws {
    let plan = try RecipePlan(file: URL(fileURLWithPath: file), only: slot?.uppercased())
    if !dryRun {
      let root = URL.applicationSupportDirectory.appending(path: "fujictl/backups")
      try MainActor.assumeIsolated {
        try Camera.apply(
          plan, backupRoot: root,
          confirm: { banks in
            print("Experimental apply — X100V 3.01")
            show(banks)
            let phrase = "apply " + banks.map(\.slot).joined(separator: " ")
            print("Changes are not atomic. Keep the camera connected and close other camera apps.")
            print("Type '\(phrase)' to proceed, or press Return to cancel:")
            return readLine() == phrase
          }, report: { print($0) })
      }
      return
    }
    let banks: [BankPreview]
    if let against {
      banks = try plan.preview(from: RecipePlan(file: URL(fileURLWithPath: against)))
    } else {
      let current = try MainActor.assumeIsolated { try Camera.recipes() }
      banks = try plan.preview(from: current)
    }
    print("Dry run (\(against == nil ? "live camera" : "saved export"))")
    show(banks)
    print("No recipe settings written.")
  }

  private func show(_ banks: [BankPreview]) {
    if banks.isEmpty {
      print("No changes.")
      return
    }
    for bank in banks {
      print("\n\(bank.slot) — \(bank.recipe)")
      for setting in bank.settings {
        let code = String(format: "0x%04X", setting.property.rawValue)
        let value: String
        switch setting.value {
        case .word(let word): value = String(format: "0x%04X", word)
        case .name: value = "string"
        }
        let details = setting.changes.map { change in
          func render(_ s: String) -> String {
            change.field == "displayName" ? s.debugDescription : s
          }
          let old = change.inactive ? "<inactive>" : change.current.map(render) ?? "<not reported>"
          return "\(change.field): \(old) → \(render(change.desired))"
        }
        print("  \(code)  \(value)  \(details.joined(separator:", "))")
      }
    }
    let settings = banks.flatMap(\.settings)
    print(
      "\nBanks: \(banks.count)  Fields: \(settings.flatMap(\.changes).count)  Proposed properties: \(settings.count)"
    )
  }
}
