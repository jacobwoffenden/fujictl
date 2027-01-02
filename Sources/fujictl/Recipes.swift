import ArgumentParser
import Foundation
import FujiKit

struct Recipes: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List X100V recipes by temporarily switching and restoring the USB bank selector.",
    aliases: ["recipe"])

  func run() throws {
    let recipes = try MainActor.assumeIsolated { try Camera.recipes() }
    var rows = [["SLOT", "NAME", "FILM SIMULATION", "DR", "WB"]]
    for recipe in recipes {
      rows.append([
        "C\(recipe.slot)", recipe.name.isEmpty ? "(unnamed)" : recipe.name,
        recipe.display(.simulation), recipe.display(.dynamicRange), recipe.display(.balance),
      ])
    }
    let widths = rows[0].indices.map { column in rows.map { $0[column].count }.max() ?? 0 }
    for row in rows {
      print(
        row.enumerated().map { index, value in
          index == row.count - 1
            ? value : value + String(repeating: " ", count: widths[index] - value.count + 2)
        }.joined())
    }
  }
}
