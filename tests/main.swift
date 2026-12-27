import Foundation

let now = Date()
var health = ServerHealth()
for i in 1...3 { precondition(health.shouldReset(healthy: false, now: now) == (i == 3)) }
for _ in 1...4 { precondition(!health.shouldReset(healthy: false, now: now)) }
precondition(!health.shouldReset(healthy: true, now: now.addingTimeInterval(130)))
precondition(health.failures == 0)
var retries = Recovery()
for delay in [1, 2, 4, 8, 16, 30] {
  retries.exited(1, now: now, uptime: 0)
  precondition(retries.fallback && retries.retryAt.timeIntervalSince(now) == Double(delay))
  precondition(!retries.ready(at: now))
}
precondition(retries.exhausted)
retries.exited(2, now: now, uptime: 35)
precondition(retries.attempts == 1 && retries.ready(at: now.addingTimeInterval(1)))
retries.exited(0, now: now, uptime: 1)
precondition(!retries.ready(at: .distantFuture))
let list = Device.parse(
  """
  List of devices attached
  alpha device usb:1 model:Pixel_6 transport_id:1
  beta device usb:2 model:Galaxy transport_id:11
  third unauthorized usb:3 transport_id:2
  fourth offline usb:4 transport_id:3
  emulator-5554 device transport_id:4
  host:5555 device transport_id:5
  """)
precondition(
  list.count == 6
    && list.filter { $0.usb && $0.state == "device" }.map(\.model) == ["Pixel 6", "Galaxy"])
precondition(Device.parse("List of devices attached\n").isEmpty)
let area = Frame(x: 0, y: 20, width: 1440, height: 850)
for n in 1...10 {
  let frames = (0..<n).map { Frame.tile($0, count: n, in: area, ratio: 0.45) }
  for (i, f) in frames.enumerated() {
    precondition(f.x >= 0 && f.x + f.width <= area.width && f.y + f.height <= area.y + area.height)
    for g in frames.prefix(i) {
      precondition(g.x + g.width <= f.x || f.x + f.width <= g.x || g.y + g.height <= f.y)
    }
  }
}
precondition(Profile.high.arguments.allSatisfy { !$0.contains("max-size") })
precondition(Profile.multiple.arguments.contains("--video-bit-rate=4M"))
var config = Settings()
config.phones["one"] = Preferences(name: "Work", profile: .saver, muted: true, frame: area)
let restored = try JSONDecoder().decode(Settings.self, from: JSONEncoder().encode(config))
precondition(restored.phones["one"]?.frame == area && restored.phones["one"]?.profile == .saver)
let tools = Tools(adb: "", scrcpy: "")
precondition(tools.problem() != nil)
precondition(tools.run("/bin/sleep", ["8"], timeout: 0.2) == nil)
precondition(Date().timeIntervalSince(now) < 5)
if CommandLine.arguments.contains("--live") { precondition(Tools.locate().problem() == nil) }
print(
  "Server recovery, retry limits, manual close, USB discovery, layout, profiles, persistence and timeouts passed"
)

// Check that a quiet screen still delivers a heartbeat before the child exits.
var pulse = false
let reports = FrameReports { line in if line.contains("0 fps") { pulse = true } }!
let stub = tools.process("/bin/sh", ["-c", "printf '0 fps\\n'; sleep 2"])
stub.standardOutput = reports.writer
try stub.run()
try reports.writer.close()
let deadline = Date().addingTimeInterval(1)
while !pulse && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
precondition(pulse && stub.isRunning)
stub.waitUntilExit()
print("Live frame counter test passed")
