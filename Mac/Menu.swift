import SwiftUI

// NSMenu owns each item's action for the lifetime of the open menu.
final class ActionItem: NSMenuItem {
  var handler: (() -> Void)?
  @objc func performAction() { handler?() }
}
extension NSMenu {
  @discardableResult
  func row(_ name: String, checked: Bool = false, action: (() -> Void)? = nil) -> NSMenuItem {
    let entry = ActionItem(
      title: name, action: action == nil ? nil : #selector(ActionItem.performAction),
      keyEquivalent: "")
    entry.target = entry
    entry.handler = action
    entry.state = checked ? .on : .off
    addItem(entry)
    return entry
  }
  func group(_ name: String) -> NSMenu {
    let child = NSMenu(title: name)
    row(name).submenu = child
    return child
  }
}

extension Controller {
  func updateIcon() {
    let count = phones.filter { $0.player != nil }.count
    let recording = phones.contains { $0.recorder != nil }
    let symbol = recording ? "record.circle" : paused ? "pause.circle" : "iphone"
    item.button?.image = NSImage(
      systemSymbolName: symbol, accessibilityDescription: "Android Mirror")
    item.button?.title =
      problem != nil || health.failures > 0
      ? " !" : recording ? " REC" : count > 0 ? " \(count)" : ""
    item.button?.toolTip = "Android Mirror · " + message
  }

  func menuNeedsUpdate(_ menu: NSMenu) {
    guard menu === item.menu else { return }
    menu.removeAllItems()
    menu.row("Android Mirror  ·  " + (paused ? "Paused" : message))
    menu.addItem(.separator())
    for p in phones {
      let sub = menu.group(title(p) + "  ·  " + status(p))
      if p.device.state == "device" && p.missing == nil && !paused {
        if let player = p.player {
          sub.row("Show window") {
            NSRunningApplication(processIdentifier: player.processIdentifier)?.activate(options: [
              .activateAllWindows
            ])
          }
        }
        sub.row(p.player == nil ? "Open mirror" : "Restart mirror") { self.restart(p) }
        sub.row("Take screenshot") { self.screenshot(p) }
        if p.recorder == nil {
          sub.row("Record screen") { self.record(p) }
        } else {
          sub.row("Stop recording") { self.stopRecording(p) }
        }
        sub.row("Disconnect mirror") {
          p.recovery.closed = true
          self.stop(p)
          self.refresh()
        }
        sub.addItem(.separator())
      }
      sub.row("Rename…") { self.rename(p) }
      let prefs = preferences.phones[p.id] ?? Preferences()
      let options = sub.group("Performance")
      options.row("Use default", checked: prefs.profile == nil) {
        self.modify(p) { $0.profile = nil }
      }
      for profile in Profile.allCases {
        options.row(profile.rawValue, checked: prefs.profile == profile) {
          self.modify(p) { $0.profile = profile }
        }
      }
      let sound = sub.group("Audio")
      sound.row("Automatic", checked: prefs.muted == nil) { self.modify(p) { $0.muted = nil } }
      sound.row("Muted", checked: prefs.muted == true) { self.modify(p) { $0.muted = true } }
      sound.row("Play audio", checked: prefs.muted == false) { self.modify(p) { $0.muted = false } }
    }
    if !phones.isEmpty { menu.addItem(.separator()) }
    menu.row(paused ? "Resume mirrors" : "Pause all mirrors") {
      self.paused.toggle()
      if self.paused { self.phones.forEach(self.stop) }
      self.refresh()
    }
    menu.row("Arrange windows") { self.refresh(arrange: true) }
    menu.row("Open captures") {
      if let folder = try? self.captureFolder() { NSWorkspace.shared.open(folder) }
    }
    menu.addItem(.separator())
    menu.row("Settings…") { self.showSettings() }.keyEquivalent = ","
    menu.row("Quit Android Mirror") { NSApp.terminate(nil) }.keyEquivalent = "q"
  }

  func status(_ p: Phone) -> String {
    if p.missing != nil { return "Disconnected" }
    if p.device.state == "unauthorized" { return "Allow USB debugging" }
    if p.device.state != "device" { return p.device.state.capitalized }
    if p.recorder != nil { return "Recording" }
    if p.recovery.exhausted { return "Restart needed" }
    if p.player != nil { return p.recovery.fallback ? "Compatibility mode" : "Mirroring" }
    return paused || p.recovery.closed ? "Ready" : "Connecting"
  }
  func restart(_ p: Phone) {
    p.recovery = Recovery()
    stopPlayer(p)
    refresh()
  }
  func modify(_ p: Phone, _ action: (inout Preferences) -> Void) {
    action(&preferences.phones[p.id, default: Preferences()])
    save()
    if p.player != nil { restart(p) }
  }
  func rename(_ p: Phone) {
    NSApp.activate(ignoringOtherApps: true)
    let alert = NSAlert()
    alert.messageText = "Name this phone"
    alert.informativeText = "Leave blank to use the model name."
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 26))
    field.stringValue = preferences.phones[p.id]?.name ?? ""
    alert.accessoryView = field
    alert.addButton(withTitle: "Save")
    alert.addButton(withTitle: "Cancel")
    alert.window.initialFirstResponder = field
    if alert.runModal() == .alertFirstButtonReturn {
      let name = String(
        field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
      modify(p) { $0.name = name.isEmpty ? nil : name }
    }
  }

  func showSettings() {
    NSApp.activate(ignoringOtherApps: true)
    if let window = settingsWindow, window.isVisible {
      window.makeKeyAndOrderFront(nil)
      return
    }
    let login = FileManager.default.fileExists(atPath: agent.path)
    let view = SettingsView(config: preferences, login: login) { config, enabled in
      // The agent is a one shot login launcher. Its presence determines
      // whether a future login starts the app.
      do {
        if enabled != login {
          if enabled {
            try FileManager.default.copyItem(
              at: root.appendingPathComponent("login.plist"), to: agent)
          } else {
            try FileManager.default.removeItem(at: agent)
          }
        }
      } catch {
        self.notify("Could not change login settings.")
        return
      }
      let current = self.preferences
      self.preferences = config
      self.preferences.phones = current.phones
      self.save()
      for p in self.phones {
        if !config.autoTile { p.tile = nil }
        if p.player != nil { self.stopPlayer(p) }
      }
      self.lastGroup = []
      self.refresh()
      self.settingsWindow?.close()
    }
    let window = NSWindow(contentViewController: NSHostingController(rootView: view))
    window.title = "Android Mirror"
    window.styleMask = [.titled, .closable]
    window.isReleasedWhenClosed = false
    window.center()
    window.makeKeyAndOrderFront(nil)
    settingsWindow = window
  }
}

struct SettingsView: View {
  @State var config: Settings
  @State var login: Bool
  let apply: (Settings, Bool) -> Void
  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      Text("Connections").font(.headline)
      Toggle("Launch at login", isOn: $login)
      Toggle("Open authorized USB phones automatically", isOn: $config.automatic)
      Picker("Remove disconnected phones after", selection: $config.timeout) {
        ForEach([0, 15, 30, 60, 120, 300, 600], id: \.self) { t in
          Text(t == 0 ? "Immediately" : "\(t) seconds").tag(t)
        }
      }
      Divider()
      Text("Mirrors").font(.headline)
      Picker("Default profile", selection: $config.profile) {
        ForEach(Profile.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      Toggle("Keep phones awake", isOn: $config.awake)
      Toggle("Turn phone screens off", isOn: $config.dark)
      Toggle("Keep mirrors on top", isOn: $config.top)
      Toggle("Arrange multiple windows automatically", isOn: $config.autoTile)
      Toggle("Mute secondary phones", isOn: $config.muteOthers)
      Divider()
      HStack {
        Text("Applying restarts open mirrors.").foregroundStyle(.secondary).font(.caption)
        Spacer()
        Button("Apply") { apply(config, login) }.keyboardShortcut(.defaultAction)
      }
    }.padding(22).frame(width: 420)
  }
}
