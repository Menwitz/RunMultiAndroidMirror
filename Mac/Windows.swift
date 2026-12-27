import AppKit

extension Controller {
  // Core Graphics and SDL use a top left origin. AppKit uses bottom left.
  func area(_ screen: NSScreen) -> Frame {
    let rect = screen.visibleFrame
    return Frame(
      x: Int(rect.minX), y: Int((NSScreen.screens.first?.frame.height ?? 0) - rect.maxY),
      width: Int(rect.width), height: Int(rect.height))
  }
  func onScreen(_ f: Frame) -> Bool {
    NSScreen.screens.map(area).contains { s in
      f.width > 0 && f.height > 0 && f.x + f.width > s.x + 30 && f.x < s.x + s.width - 30
        && f.y >= s.y && f.y < s.y + s.height - 40
    }
  }
  func tile(_ p: Phone, index: Int, count: Int) -> Frame? {
    guard let screen = NSScreen.main else { return nil }
    let ratio = p.lastFrame.map { Double($0.width) / Double(max(1, $0.height)) } ?? 0.46
    return Frame.tile(index, count: count, in: area(screen), ratio: ratio)
  }

  func inspectWindows() {
    guard phones.contains(where: { $0.player != nil }) else { return }
    let list =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    for p in phones {
      guard let task = p.player, task.isRunning else { continue }
      if let window = list.first(where: {
        $0["kCGWindowOwnerPID"] as? Int32 == task.processIdentifier
          && (($0["kCGWindowBounds"] as? [String: NSNumber])?["Height"]?.intValue ?? 0) > 100
      }), let b = window["kCGWindowBounds"] as? [String: NSNumber],
        let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"], h.intValue > 100
      {
        let bar = Int(
          NSWindow.frameRect(forContentRect: .zero, styleMask: [.titled, .resizable]).height)
        let f = Frame(
          x: x.intValue, y: y.intValue + bar, width: w.intValue, height: h.intValue - bar)
        p.lastFrame = f
        if p.tile == nil && onScreen(f) {
          preferences.phones[p.id, default: Preferences()].frame = f
        }
      }
      // Zero FPS is a healthy heartbeat on an idle screen. Require an
      // established counter before treating a missing report as a stall.
      if p.hasPulse && Date().timeIntervalSince(p.pulse) > 25 && !p.stalled {
        p.stalled = true
        notify("Restarting an unresponsive mirror for \(title(p)).")
        stopPlayer(p)
        p.recovery.exited(1, now: Date(), uptime: 0)
        schedule(p)
      }
    }
    save()
  }

  func captureFolder() throws -> URL {
    let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Movies/Android Mirror")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    return folder
  }

  func screenshot(_ p: Phone) {
    let id = p.id
    DispatchQueue.global(qos: .userInitiated).async {
      let data = self.tools.run(
        self.tools.adb, ["-s", id, "exec-out", "screencap", "-p"], timeout: 15)
      DispatchQueue.main.async {
        guard let data, data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) else {
          self.notify("Screenshot failed. Check the phone connection.")
          return
        }
        do {
          let url = try self.captureFolder().appendingPathComponent(
            "Screen \(UUID().uuidString).png")
          try data.write(to: url, options: .atomic)
          NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch { self.notify("Could not save the screenshot.") }
      }
    }
  }

  // Recording is an explicit, separate process. It never starts on reconnect.
  func record(_ p: Phone) {
    do {
      let file = try captureFolder().appendingPathComponent("Recording \(UUID().uuidString).mp4")
      let proc = tools.process(
        tools.scrcpy,
        ["-s", p.id, "--no-playback", "--no-control", "--no-audio", "--record=\(file.path)"])
      proc.terminationHandler = { [weak p] task in
        DispatchQueue.main.async {
          if p?.recorder === task { p?.recorder = nil }
          self.updateIcon()
          if FileManager.default.fileExists(atPath: file.path) {
            NSWorkspace.shared.activateFileViewerSelecting([file])
          } else {
            self.notify("Recording failed. Check available storage and encoder support.")
          }
        }
      }
      try proc.run()
      p.recorder = proc
      updateIcon()
    } catch { notify("Could not start recording.") }
  }

  func stopRecording(_ p: Phone) {
    interrupt(p.recorder)
    p.recorder = nil
    updateIcon()
  }
}
