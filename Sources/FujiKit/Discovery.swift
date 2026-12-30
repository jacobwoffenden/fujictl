import Foundation
@preconcurrency import ImageCaptureCore

extension Camera {
  @MainActor
  public static func connected() throws -> [Camera] {
    try scan(details: false, model: nil)
  }

  @MainActor
  public static func describe(model: String?) throws -> Camera {
    try select(scan(details: true, model: model), model: model)
  }

  @MainActor
  public static func recipe(slot: UInt16) throws -> Recipe {
    guard let recipe = try inspectBanks(only: slot).first else { throw RecipeError.unavailable }
    return recipe
  }

  static func select(_ cameras: [Camera], model: String?) throws -> Camera {
    let matches = cameras.filter { $0.matches(model) }
    guard let camera = matches.first else { throw DiscoveryError.missing }
    guard matches.count == 1 else { throw DiscoveryError.ambiguous }
    return camera
  }

  func matches(_ requested: String?) -> Bool {
    requested.map { model.caseInsensitiveCompare($0) == .orderedSame } ?? true
  }

  @MainActor
  private static func scan(details: Bool, model: String?) throws -> [Camera] {
    try withDiscovery { discovery in
      if details && model == nil && discovery.devices.count > 1 { throw DiscoveryError.ambiguous }
      return try discovery.devices.map { device in
        try discovery.inspect(device) { camera in
          var camera = camera
          if details, camera.matches(model), let profile = CameraProfile(rawValue: camera.model) {
            camera.status = try BankStatus(profile: profile) {
              try discovery.send($0, to: device)
            }
          }
          return camera
        }
      }
    }
  }

  @MainActor
  public static func recipes() throws -> [Recipe] {
    try inspectBanks(only: nil)
  }

  @MainActor
  private static func inspectBanks(only slot: UInt16?) throws -> [Recipe] {
    try withDiscovery { discovery in
      guard let device = discovery.devices.first else { throw DiscoveryError.missing }
      guard discovery.devices.count == 1 else { throw DiscoveryError.ambiguous }
      return try discovery.inspect(device) { camera in
        guard camera.model == CameraProfile.x100v.rawValue else { throw RecipeError.unsupported }
        return try readBanks(only: slot) { command, payload in
          try discovery.send(command, to: device, payload: payload)
        }
      }
    }
  }

  @MainActor
  private static func withDiscovery<T>(_ body: (Discovery) throws -> T) throws -> T {
    let browser = ICDeviceBrowser()
    let discovery = Discovery()
    browser.delegate = discovery
    browser.start()
    defer { browser.stop() }
    try discovery.wait { discovery.enumerated }
    // ImageCaptureCore can announce USB cameras after the local enumeration callback.
    let deadline = ContinuousClock.now + .seconds(15)
    try discovery.wait { !discovery.devices.isEmpty || ContinuousClock.now >= deadline }
    return try body(discovery)
  }
}

@MainActor
private final class Discovery: NSObject, @preconcurrency ICDeviceBrowserDelegate {
  var devices: [ICCameraDevice] = []
  var enumerated = false

  func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
    if device.usbVendorID == 0x04CB, let camera = device as? ICCameraDevice {
      devices.append(camera)
    }
  }

  func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
    devices.removeAll { $0 === device }
  }

  func deviceBrowserDidEnumerateLocalDevices(_ browser: ICDeviceBrowser) {
    enumerated = true
  }

  // Keep the main run loop servicing ImageCaptureCore callbacks in the CLI.
  func wait(until done: () -> Bool) throws {
    let deadline = ContinuousClock.now + .seconds(16)
    while !done() {
      guard ContinuousClock.now < deadline else { throw DiscoveryError.timeout }
      RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
    }
  }

  private func request<T: Sendable>(
    _ start: (@escaping @Sendable (Result<T, Error>) -> Void) -> Void
  ) throws -> T {
    let pending = Pending<T>()
    start { value in
      DispatchQueue.main.async { pending.result = value }
    }
    try wait { pending.result != nil }
    guard let result = pending.result else { throw DiscoveryError.timeout }
    return try result.get()
  }

  func send(_ command: Data, to device: ICCameraDevice, payload: Data? = nil) throws -> (Data, Data)
  {
    try request { finish in
      device.requestSendPTPCommand(command, outData: payload) { data, response, error in
        if let error { finish(.failure(error)) } else { finish(.success((data, response))) }
      }
    }
  }

  func inspect<T>(_ device: ICCameraDevice, body: (Camera) throws -> T) throws -> T {
    try request { (finish: @escaping @Sendable (Result<Void, Error>) -> Void) in
      device.requestOpenSession(options: nil) { error in
        finish(error.map { .failure($0) } ?? .success(()))
      }
    }
    let product = device.usbProductID
    // GetDeviceInfo with no parameters or outgoing payload.
    let command = Data([12, 0, 0, 0, 1, 0, 1, 16, 0, 0, 0, 0])
    let result = Result<T, Error> {
      let (data, response) = try send(command, to: device)
      return try body(Camera(data: data, response: response, product: product))
    }
    let closing = Result<Void, Error> {
      try request { (finish: @escaping @Sendable (Result<Void, Error>) -> Void) in
        device.requestCloseSession(options: nil) { error in
          finish(error.map { .failure($0) } ?? .success(()))
        }
      }
    }
    let output = try result.get()
    try closing.get()
    return output
  }
}

@MainActor
private final class Pending<T> {
  var result: Result<T, Error>?
}

extension Camera {
  // Keep discovery, confirmation and verification bound to one device and session.
  @MainActor
  public static func apply(
    _ plan: RecipePlan, backupRoot: URL,
    confirm: ([BankPreview]) -> Bool, report: (String) -> Void
  ) throws {
    try withDiscovery { discovery in
      guard let device = discovery.devices.first else { throw DiscoveryError.missing }
      guard discovery.devices.count == 1 else { throw DiscoveryError.ambiguous }
      try discovery.inspect(device) { camera in
        guard camera.model == "X100V", camera.firmware == "3.01", camera.usbID == "04CB:02E5" else {
          throw ApplyFailure("Experimental apply supports only X100V firmware 3.01 (04CB:02E5).")
        }
        try plan.execute(
          firmware: camera.firmware, backupRoot: backupRoot, confirm: confirm, report: report
        ) { packet, payload in
          guard discovery.devices.count == 1, discovery.devices.first === device else {
            throw ApplyFailure("Connected camera changed during apply.")
          }
          return try discovery.send(packet, to: device, payload: payload)
        }
      }
    }
  }
}
