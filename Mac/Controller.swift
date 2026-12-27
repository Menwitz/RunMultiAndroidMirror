import AppKit
import UserNotifications

let root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Application Support/RunMultiAndroidMirror")
let agent = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/LaunchAgents/local.RunMultiAndroidUSB.plist")
let settingsFile = root.appendingPathComponent("settings.json")

final class Phone {
  var device: Device
  var recovery = Recovery()
  var player: Process?
  var recorder: Process?
  weak var retiring: Process?
  var missing: Date?
  var started = Date(), pulse = Date()
  var hasPulse = false, stalled = false
  var secondary = false
  var lastFrame: Frame?
  var tile: Frame?
  var reports: FrameReports?
  init(_ device: Device) { self.device = device }
  var id: String { device.serial }
}

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate,
  UNUserNotificationCenterDelegate
{
  let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
  let tools = Tools.locate()
  let queue = DispatchQueue(label: "mirror.discovery", qos: .utility)
  var preferences = Settings()
  var phones = [Phone]()
  var health = ServerHealth()
  var paused = false, sleeping = false, scanning = false, rescan = false, quitting = false
  var problem: String?
  var message = "Checking Android tools"
  var tracker: Process?
  var trackerPipe: Pipe?
  var manual = false
  var settingsWindow: NSWindow?
  var lastSave: Data?
  var lastGroup: [String] = []
  var permissionAsked = false
  var loaded = false

  func applicationDidFinishLaunching(_ notification: Notification) {
    if let data = try? Data(contentsOf: settingsFile) {
      do { preferences = try JSONDecoder().decode(Settings.self, from: data) } catch {
        issue("Invalid settings.json. Correct it and reopen Android Mirror.")
        return
      }
    }
    save()
    item.menu = NSMenu()
    item.menu?.delegate = self
    updateIcon()
    UNUserNotificationCenter.current().delegate = self
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self, selector: #selector(sleepNow), name: NSWorkspace.willSleepNotification, object: nil)
    center.addObserver(
      self, selector: #selector(wake), name: NSWorkspace.didWakeNotification, object: nil)
    DistributedNotificationCenter.default().addObserver(
      self, selector: #selector(command(_:)),
      name: Notification.Name("local.RunMultiAndroidMirror.command"), object: nil)
    queue.async {
      let problem = self.tools.problem()
      DispatchQueue.main.async {
        if let problem {
          self.issue(problem)
          return
        }
        self.loaded = true
        self.message = "Waiting for USB"
        self.track()
        self.scan()
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in self.scan() }
      }
    }
  }

  func save() {
    guard problem == nil else { return }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
      let data = try encoder.encode(preferences)
      if lastSave != data {
        try data.write(to: settingsFile, options: .atomic)
        lastSave = data
      }
    } catch { message = "Could not save settings" }
  }

  func issue(_ text: String) {
    problem = text
    message = text
    item.menu = NSMenu()
    item.menu?.delegate = self
    updateIcon()
    NSLog("%@", text)
  }

  func notify(_ text: String) {
    message = text
    let center = UNUserNotificationCenter.current()
    let deliver = {
      let body = UNMutableNotificationContent()
      body.title = "Android Mirror"
      body.body = text
      center.add(UNNotificationRequest(identifier: UUID().uuidString, content: body, trigger: nil))
    }
    if permissionAsked {
      deliver()
    } else {
      permissionAsked = true
      center.requestAuthorization(options: [.alert]) { allowed, _ in if allowed { deliver() } }
    }
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completion: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completion([.banner])
  }

  @objc func sleepNow() { sleeping = true }
  @objc func wake() {
    sleeping = false
    health.failures = 0
    for p in phones {
      p.pulse = Date()
      if !p.recovery.closed { p.recovery = Recovery() }
    }
    scan()
  }

  @objc func command(_ event: Notification) {
    switch event.object as? String {
    case "start":
      paused = false
      manual = true
      scan()
    case "stop": stopAll()
    case "quit": NSApp.terminate(nil)
    default: break
    }
  }

  // The event stream is only a wakeup signal. Use complete snapshots for
  // reconciliation and a periodic bounded check if the stream stalls.
  func track() {
    guard tracker == nil, !quitting else { return }
    let p = tools.process(tools.adb, ["track-devices", "-l"])
    let pipe = Pipe()
    p.standardOutput = pipe
    pipe.fileHandleForReading.readabilityHandler = { handle in
      if handle.availableData.isEmpty {
        handle.readabilityHandler = nil
        return
      }
      DispatchQueue.main.async { self.scan() }
    }
    p.terminationHandler = { _ in
      DispatchQueue.main.async {
        if self.tracker === p {
          self.tracker = nil
          self.trackerPipe = nil
        }
      }
    }
    do {
      try p.run()
      tracker = p
      trackerPipe = pipe
    } catch {
      pipe.fileHandleForReading.readabilityHandler = nil
      message = "Using periodic device checks"
    }
  }

  func scan() {
    guard loaded, !sleeping, !quitting, problem == nil else { return }
    if scanning {
      rescan = true
      return
    }
    scanning = true
    queue.async {
      let result = self.tools.run(self.tools.adb, ["devices", "-l"])?.text
      DispatchQueue.main.async {
        self.scanning = false
        guard !self.sleeping, !self.quitting else { return }
        let valid = result?.contains("List of devices attached") == true
        if self.health.shouldReset(healthy: valid, now: Date()) {
          self.message = "Recovering ADB"
          self.queue.async {
            _ = self.tools.run(self.tools.adb, ["kill-server"])
            _ = self.tools.run(self.tools.adb, ["start-server"])
            DispatchQueue.main.async { self.scan() }
          }
        } else if valid, let result {
          self.track()
          self.reconcile(Device.parse(result))
        } else {
          self.message = "ADB unavailable. Retrying"
          self.updateIcon()
        }
        if self.rescan {
          self.rescan = false
          self.scan()
        }
      }
    }
  }

  func title(_ phone: Phone) -> String {
    preferences.phones[phone.id]?.name ?? phone.device.model
  }

  func reconcile(_ devices: [Device]) {
    let now = Date()
    let available = devices.filter { $0.usb || manual || phones.containsID($0.serial) }
    for p in phones where !available.contains(where: { $0.serial == p.id }) {
      if p.missing == nil {
        p.missing = now
        stop(p)
      }
    }
    phones.removeAll { p in
      p.missing.map { now.timeIntervalSince($0) >= Double(preferences.timeout) } ?? false
    }
    for d in available {
      let old = phones.first { $0.id == d.serial }
      let p = old ?? Phone(d)
      if old == nil { phones.append(p) }
      let changed = old == nil || p.missing != nil || p.device.transport != d.transport
      if changed || p.device.state != d.state {
        if d.state == "unauthorized" {
          notify("Unlock the phone and allow USB debugging for this Mac.")
        }
        if d.state != "device" || changed { stop(p) }
        if changed || !p.recovery.closed {
          p.recovery = Recovery()
          p.recovery.closed = !preferences.automatic || !d.usb
        }
      }
      p.device = d
      p.missing = nil
      if manual && d.state == "device" { p.recovery = Recovery() }
    }
    manual = false
    message = phones.isEmpty ? "Waiting for USB" : "ADB connected"
    inspectWindows()
    refresh()
  }

  var active: [Phone] {
    phones.filter {
      $0.missing == nil && $0.device.state == "device" && !$0.recovery.closed
        && !$0.recovery.exhausted
    }
  }

  func refresh(arrange: Bool = false) {
    defer { updateIcon() }
    guard !paused, !sleeping, !quitting, problem == nil else { return }
    let group = active
    let changed = group.map(\.id) != lastGroup
    lastGroup = group.map(\.id)
    for (i, p) in group.enumerated() {
      let secondary = i > 0 && preferences.muteOthers
      var restart = secondary != p.secondary && preferences.phones[p.id]?.muted == nil
      p.secondary = secondary
      if arrange || (changed && preferences.autoTile) {
        let f = arrange || group.count > 1 ? tile(p, index: i, count: group.count) : nil
        if p.tile != f {
          restart = true
          p.tile = f
        }
      }
      if restart { stopPlayer(p) }
      if p.player == nil && p.retiring?.isRunning != true && p.recovery.ready(at: Date()) {
        launch(p)
      }
    }
  }

  func launch(_ p: Phone) {
    let prefs = preferences.phones[p.id] ?? Preferences()
    let profile = p.recovery.fallback ? Profile.saver : prefs.profile ?? preferences.profile
    var args =
      ["-s", p.id, "--window-title=\(title(p))", "--disable-screensaver", "--print-fps"]
      + profile.arguments
    if preferences.top { args.append("--always-on-top") }
    if preferences.dark { args.append("-S") }
    if preferences.awake { args.append("-w") }
    if p.recovery.fallback || (prefs.muted ?? p.secondary) { args.append("--no-audio") }
    if p.recovery.fallback { args.append("--video-codec=h264") }
    if let frame = p.tile ?? prefs.frame, onScreen(frame) { args += frame.arguments }
    let proc = tools.process(tools.scrcpy, args)
    let reports = FrameReports { [weak p, weak proc] text in
      guard let p, let proc, p.player === proc else { return }
      if text.contains("ERROR:") { NSLog("%@", text) }
      if text.contains("FPS counter stopped") { p.hasPulse = false }
      if text.contains(" fps") {
        if !p.hasPulse { NSLog("Frame counter active") }
        p.hasPulse = true
        p.pulse = Date()
      }
    }
    if let reports {
      proc.standardError = reports.writer
      proc.standardOutput = reports.writer
    }
    proc.terminationHandler = { [weak p] task in
      DispatchQueue.main.async {
        guard let p, p.player === task else { return }
        p.player = nil
        p.reports = nil
        let code: Int32 = task.terminationReason == .exit ? task.terminationStatus : 1
        p.recovery.exited(code, now: Date(), uptime: Date().timeIntervalSince(p.started))
        if p.recovery.closed || p.recovery.exhausted { self.stopRecording(p) }
        if p.recovery.exhausted {
          self.notify("Could not start \(self.title(p)). Choose Restart to try again.")
        }
        self.scan()
        self.schedule(p)
      }
    }
    do {
      try proc.run()
      p.player = proc
      try? reports?.writer.close()
      p.reports = reports
      p.hasPulse = false
      p.stalled = false
      p.started = Date()
      p.pulse = p.started
      NSLog("Mirror started with %@", profile.rawValue)
    } catch {
      p.recovery.exited(1, now: Date(), uptime: 0)
      schedule(p)
    }
  }

  func schedule(_ p: Phone) {
    guard !p.recovery.closed, !p.recovery.exhausted else { return }
    DispatchQueue.main.asyncAfter(
      deadline: .now() + max(0, p.recovery.retryAt.timeIntervalSinceNow)
    ) { self.refresh() }
  }

  func interrupt(_ proc: Process?) {
    guard let proc, proc.isRunning else { return }
    proc.interrupt()
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      if proc.isRunning { kill(proc.processIdentifier, SIGKILL) }
    }
  }

  func stopPlayer(_ p: Phone) {
    let proc = p.player
    if let proc { p.retiring = proc }
    p.player = nil
    p.reports = nil
    interrupt(proc)
    // Let scrcpy finish restoring phone state before starting its replacement.
    if proc != nil {
      p.recovery.retryAt = Date().addingTimeInterval(1.5)
      schedule(p)
    }
  }
  func stop(_ p: Phone) {
    stopPlayer(p)
    stopRecording(p)
  }
  func stopAll() {
    for p in phones {
      p.recovery.closed = true
      stop(p)
    }
    refresh()
  }
  func applicationWillTerminate(_ notification: Notification) {
    quitting = true
    interrupt(tracker)
    for p in phones { stop(p) }
    save()
  }
}

extension Array where Element == Phone {
  func containsID(_ serial: String) -> Bool { contains { $0.id == serial } }
}
