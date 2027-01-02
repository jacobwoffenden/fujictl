import Foundation

extension BankPreview.Setting {
  fileprivate func payload() throws -> Data {
    switch value {
    case .name(let text) where property == .name:
      guard text.utf16.count < 255, !text.utf8.contains(0) else {
        throw ApplyFailure("Invalid PTP bank name.")
      }
      var bytes = Data([UInt8(text.utf16.count + 1)])
      for unit in text.utf16 {
        bytes.append(UInt8(truncatingIfNeeded: unit))
        bytes.append(UInt8(unit >> 8))
      }
      bytes.append(contentsOf: [0, 0])
      return bytes
    case .word(let word) where CameraProfile.x100v.settings.contains(property) && property != .skin:
      return Data([UInt8(truncatingIfNeeded: word), UInt8(word >> 8)])
    default: throw ApplyFailure("Unexpected recipe property.")
    }
  }

  fileprivate func verify(before: Recipe, after: Recipe) throws {
    var expected = before.raw
    var name = before.name
    switch value {
    case .name(let text): name = text
    case .word(let word):
      // Off is sent as 1 but can read back as 6 or 7 (remembered grain size).
      if property == .grain && word == 1, let stored = after.raw[.grain], [6, 7].contains(stored) {
        expected[property] = stored
      } else {
        expected[property] = word
      }
    }
    guard after.name == name else { throw ApplyFailure("Bank name read-back mismatch.") }
    for key in before.profile.settings where after.raw[key] != expected[key] {
      throw ApplyFailure(String(format: "Unexpected read-back for 0x%04X.", key.rawValue))
    }
  }
}

extension RecipePlan {
  func execute(
    firmware: String, backupRoot: URL, confirm: ([BankPreview]) -> Bool,
    report: (String) -> Void, send: (Data, Data?) throws -> (Data, Data)
  ) throws {
    // The session spans several complete scans. Use the full PTP transaction ID.
    var sequence: UInt32 = 0
    func transfer(_ command: Data, _ data: Data?) throws -> (Data, Data) {
      sequence += 1
      var packet = command
      withUnsafeBytes(of: sequence.littleEndian) { packet.replaceSubrange(8..<12, with: $0) }
      return try send(packet, data)
    }
    let original = try bankSelector(send: transfer)
    guard CameraProfile.x100v.banks.contains(original) else { throw RecipeError.unavailable }
    let before = try readBanks(send: transfer)
    let preview = try preview(from: before)
    guard !preview.isEmpty else {
      report("No changes.")
      return
    }
    guard confirm(preview) else { throw ApplyFailure("Cancelled. No recipe settings written.") }
    let folder = try ApplyBackup.save(
      before, selector: original, firmware: firmware, under: backupRoot)
    report("Verified backup: \(folder.path)")
    guard try bankSelector(send: transfer) == original, try readBanks(send: transfer) == before
    else {
      throw ApplyFailure("Camera state changed after preview. No recipe settings written.")
    }

    func read(_ slot: UInt16) throws -> Recipe {
      let status = try BankStatus(slot: slot) { try transfer($0, nil) }
      guard status.mode == 6, let bank = status.recipe else { throw RecipeError.unavailable }
      return bank
    }
    var verified = 0
    var stage = "Preparing banks"
    var expected = before
    var moved = false
    let result = Result<Void, Error> {
      for bank in preview {
        guard let index = before.firstIndex(where: { "C\($0.slot)" == bank.slot }) else {
          throw RecipeError.unavailable
        }
        let slot = before[index].slot
        stage = "Selecting \(bank.slot)"
        if try bankSelector(send: transfer) != slot {
          moved = true
          _ = try bankSelector(set: slot, send: transfer)
        }
        var current = try read(slot)
        guard current == before[index] else { throw ApplyFailure("Stale bank since preview.") }
        for setting in bank.settings {
          let code = setting.property.rawValue
          stage = String(format: "C%d 0x%04X", Int(slot), code)
          // A mode change can expose an already-correct, formerly inactive field.
          if case .word(let value) = setting.value, current.raw[setting.property] == value {
            continue
          }
          let payload = try setting.payload()
          guard try bankSelector(send: transfer) == slot else { throw RecipeError.changed }
          let command = Data([
            16, 0, 0, 0, 1, 0, 0x16, 0x10, 0, 0, 0, 0, UInt8(truncatingIfNeeded: code),
            UInt8(code >> 8), 0, 0,
          ])
          let (_, response) = try transfer(command, payload)
          var reply = Reader(bytes: response)
          guard response.count >= 12, try reply.word32() == response.count, try reply.word() == 3
          else {
            throw DiscoveryError.invalidReply
          }
          let status = try reply.word()
          guard status == 0x2001 else {
            throw ApplyFailure(String(format: "PTP refusal 0x%04X.", status))
          }
          let after = try read(slot)
          try setting.verify(before: current, after: after)
          current = after
          verified += 1
          report("Verified \(stage) \(setting.changes.map(\.field).joined(separator:", "))")
        }
        expected[index] = current
      }
    }
    let count = "\(verified) " + (verified == 1 ? "write" : "writes")
    var restored = false
    do {
      if moved {
        _ = try bankSelector(set: original, send: transfer)
      } else if try bankSelector(send: transfer) != original {
        throw ScanError.restore(original)
      }
      restored = true
      try result.get()
      stage = "Final bank verification"
      let final = try readBanks(send: transfer)
      guard final == expected, try differences(from: final).isEmpty else {
        throw ApplyFailure("Final values differ from the plan.")
      }
    } catch {
      var reason = error.localizedDescription
      if !restored {
        reason = "Selector restoration unverified: \(reason)"
        if case .failure(let cause) = result { reason = "\(cause.localizedDescription) \(reason)" }
      }
      throw ApplyFailure(
        "\(stage): \(reason) Verified \(count). Changes may be partial. No rollback attempted. Backup: \(folder.path)"
      )
    }
    report("Verified \(count) and all seven banks. Selector restored to C\(original).")
  }
}
