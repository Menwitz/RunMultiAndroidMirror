import AppKit

let appID = "local.RunMultiAndroidMirror.app"
let running = NSRunningApplication.runningApplications(withBundleIdentifier: appID)
  .contains { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
if let action = CommandLine.arguments.dropFirst().first, ["start", "stop", "quit"].contains(action)
{
  if running {
    DistributedNotificationCenter.default().postNotificationName(
      Notification.Name("local.RunMultiAndroidMirror.command"),
      object: action, userInfo: nil, deliverImmediately: true)
  }
  exit(running ? 0 : 2)
}
if running { exit(0) }
let app = NSApplication.shared
let controller = Controller()
app.setActivationPolicy(.accessory)
app.delegate = controller
app.run()
