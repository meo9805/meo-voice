import AppKit

@main struct ChatTest {
  @MainActor static func main() async {
    guard CommandLine.arguments.count == 2, let pid = Int32(CommandLine.arguments[1]),
      pid > 0
    else { exit(2) }
    var ready = 0
    for _ in 0..<220 {
      try? await Task.sleep(for: .milliseconds(90))
      guard let app = NSRunningApplication(processIdentifier: pid),
        app.bundleIdentifier == "com.github.Electron"
      else { continue }
      let ax = AXUIElementCreateApplication(pid)
      if app.isActive, let w = Destination.attribute(ax, "AXFocusedWindow"),
        let d = Destination.read(pid),
        Destination.attribute(d.element, "AXRole") as? String == "AXTextArea",
        let value = Destination.attribute(d.element, "AXValue") as? String,
        value == "" || value == "\n",
        (Destination.attribute(w as! AXUIElement, "AXTitle") as? String)?.hasPrefix("meo · 隔离聊天框")
          == true
      {
        // Wait for the editor and Electron's menu to finish taking focus on startup.
        ready += 1
        guard ready >= 4 else { continue }
        let matched=d.webKey()=="web:editor.test"
        print("focused editor site",matched)
        guard matched else {exit(1)}
        let result = await d.insert("meo听写验证七三九")
        let isolated = d.trackedSpan("meo听写验证七三九".utf16.count,total:nil)?.0 == "meo听写验证七三九"
        print("editor range readable",isolated)
        try? await Task.sleep(for: .milliseconds(600))
        let title = Destination.attribute(w as! AXUIElement, "AXTitle") as? String ?? ""
        let once = title.hasPrefix("meo-chat-pass-1")
        print("editor receipt", result, "DOM one paste", once,
              "input delivered", title.hasPrefix("meo-chat-"))
        guard once && result == .confirmed else { exit(1) }
        for _ in 0..<30 {
          guard app.isActive else { exit(2) }
          if let next = Destination.attribute(ax, "AXFocusedWindow"), !CFEqual(w, next),
            (Destination.attribute(next as! AXUIElement, "AXTitle") as? String)?.hasPrefix(
              "meo-chat-other-window") == true,
            let other = Destination.read(pid), !CFEqual(d.element, other.element)
          {
            let rejected = await d.insert("不应写入")
            try? await Task.sleep(for: .milliseconds(200))
            let empty = (Destination.attribute(other.element, "AXValue") as? String) == ""
            print("window switch", rejected, "other empty", empty)
            exit(rejected == .changed && empty ? 0 : 1)
          }
          try? await Task.sleep(for: .milliseconds(100))
        }
        exit(2)
      } else { ready = 0 }
    }
    print("No isolated editor in focus")
    exit(2)
  }
}
