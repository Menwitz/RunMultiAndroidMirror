import Foundation

struct Device: Equatable {
  let serial: String
  let state: String
  let model: String
  let transport: String
  let usb: Bool

  static func parse(_ output: String) -> [Device] {
    output.split(separator: "\n").compactMap { line in
      let fields = line.split(whereSeparator: { $0.isWhitespace }).map(String.init)
      guard fields.count >= 2,
        ["device", "offline", "unauthorized", "authorizing"].contains(fields[1])
      else { return nil }
      func field(_ key: String) -> String? {
        fields.dropFirst(2).first { $0.hasPrefix(key + ":") }.map {
          String($0.dropFirst(key.count + 1))
        }
      }
      return Device(
        serial: fields[0], state: fields[1],
        model: field("model")?.replacingOccurrences(of: "_", with: " ") ?? "Android",
        transport: field("transport_id") ?? fields[0], usb: field("usb") != nil)
    }
  }
}

// A manual close applies only to the current connection. Failed starts
// eventually stop trying, while a new USB connection gets a fresh budget.
struct Recovery {
  var attempts = 0
  var closed = false
  var retryAt = Date.distantPast
  var fallback = false
  var exhausted: Bool { attempts > 5 }

  mutating func exited(_ code: Int32, now: Date, uptime: TimeInterval) {
    if code == 0 {
      closed = true
      return
    }
    if uptime >= 30 { attempts = 0 }
    attempts += 1
    if code == 1 { fallback = true }
    retryAt = now.addingTimeInterval(Double([1, 2, 4, 8, 16, 30][min(attempts - 1, 5)]))
  }

  func ready(at date: Date) -> Bool {
    !closed && !exhausted && date >= retryAt
  }
}

struct ServerHealth {
  var failures = 0
  var lastReset = Date.distantPast
  mutating func shouldReset(healthy: Bool, now: Date) -> Bool {
    if healthy {
      failures = 0
      return false
    }
    failures += 1
    // ADB is shared with other tools. Never restart it for an empty
    // device list or a single unhealthy phone.
    guard failures >= 3, now.timeIntervalSince(lastReset) >= 120 else { return false }
    lastReset = now
    failures = 0
    return true
  }
}

enum Profile: String, Codable, CaseIterable {
  case saver = "Battery saver"
  case balanced = "Balanced"
  case high = "High quality"
  case multiple = "Multiple devices"
  var arguments: [String] {
    let spec: (Int, Int, Int)
    switch self {
    case .saver: spec = (1280, 30, 2)
    case .balanced: spec = (1920, 60, 8)
    case .high: spec = (0, 60, 16)
    case .multiple: spec = (1280, 30, 4)
    }
    return ["--max-fps=\(spec.1)", "--video-bit-rate=\(spec.2)M"]
      + (spec.0 == 0 ? [] : ["--max-size=\(spec.0)"])
  }
}

struct Frame: Codable, Equatable {
  var x: Int, y: Int, width: Int, height: Int
  var arguments: [String] {
    ["--window-x=\(x)", "--window-y=\(y)", "--window-width=\(width)", "--window-height=\(height)"]
  }
  // Window server coordinates include the title bar. SDL sizes refer to the client area.
  static func tile(_ index: Int, count: Int, in area: Frame, ratio: Double) -> Frame {
    let columns = min(count, max(1, area.width / 245))
    let rows = (count + columns - 1) / columns
    let cell = area.width / columns
    let row = area.height / rows
    let width = max(1, min(cell - 16, Int(Double(row - 48) * ratio)))
    let height = max(1, Int(Double(width) / ratio))
    return Frame(
      x: area.x + index % columns * cell + (cell - width) / 2,
      y: area.y + index / columns * row + 36, width: width, height: height)
  }
}

struct Preferences: Codable {
  var name: String?
  var profile: Profile?
  var muted: Bool?
  var frame: Frame?
}
struct Settings: Codable {
  var automatic = true, awake = true, dark = true, top = true
  var autoTile = true, muteOthers = true
  var timeout = 60
  var profile = Profile.balanced
  var phones: [String: Preferences] = [:]
}

// Drain output as it arrives so a large screenshot cannot fill a pipe and
// block the watchdog. Only the worker queue waits for subprocesses.
struct Tools {
  let adb: String, scrcpy: String
  static func locate() -> Tools {
    let home = NSHomeDirectory()
    let paths = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").map(
      String.init)
    func locate(_ name: String, extra: [String] = []) -> String {
      let dirs = extra + paths + ["/opt/homebrew/bin", "/usr/local/bin"]
      return dirs.map { $0 + "/" + name }.first(where: FileManager.default.isExecutableFile) ?? ""
    }
    return Tools(
      adb: locate("adb", extra: [home + "/Library/Android/sdk/platform-tools"]),
      scrcpy: locate("scrcpy"))
  }

  func problem() -> String? {
    guard let version = run(adb, ["version"])?.text, version.contains("Android Debug Bridge"),
      run(adb, ["help"])?.text.contains("devices [-l]") == true
    else { return "Check Android SDK platform tools" }
    guard let help = run(scrcpy, ["--help"])?.text,
      ["--video-bit-rate", "--no-audio", "--max-fps", "--print-fps", "--no-playback"].allSatisfy(
        help.contains)
    else { return "Install a compatible scrcpy version" }
    return nil
  }

  func process(_ path: String, _ args: [String]) -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    var env = ProcessInfo.processInfo.environment
    env["ADB"] = adb
    p.environment = env
    p.standardInput = FileHandle.nullDevice
    return p
  }

  func run(_ path: String, _ args: [String], timeout: Double = 5) -> Data? {
    guard !path.isEmpty else { return nil }
    let p = process(path, args)
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return nil }
    let expiry = DispatchWorkItem { if p.isRunning { kill(p.processIdentifier, SIGKILL) } }
    DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: expiry)
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    expiry.cancel()
    return p.terminationStatus == 0 ? data : nil
  }
}
extension Data {
  var text: String { String(decoding: self, as: UTF8.self) }
}

// scrcpy buffers stdout when it targets a normal pipe. A private terminal
// makes each FPS report available immediately without opening Terminal.app.
final class FrameReports {
  let writer: FileHandle
  private let source: DispatchSourceRead
  private var pending = Data()
  init?(consume: @escaping (String) -> Void) {
    var master: Int32 = -1
    var slave: Int32 = -1
    guard openpty(&master, &slave, nil, nil, nil) == 0 else { return nil }
    let fd = master
    writer = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
    source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    source.setCancelHandler { close(fd) }
    source.setEventHandler { [weak self] in
      guard let self else { return }
      var buffer = [UInt8](repeating: 0, count: 4096)
      let n = read(fd, &buffer, buffer.count)
      guard n > 0 else {
        self.source.cancel()
        return
      }
      self.pending.append(contentsOf: buffer.prefix(n))
      while let end = self.pending.firstIndex(of: 10) {
        consume(String(decoding: self.pending[..<end], as: UTF8.self))
        self.pending.removeSubrange(...end)
      }
      if self.pending.count > 65536 { self.pending.removeAll() }
    }
    source.resume()
  }
  deinit { source.cancel() }
}
