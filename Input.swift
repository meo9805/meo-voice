import AppKit
import Carbon.HIToolbox

enum WebScope {
  static let browsers:Set<String>=["com.apple.Safari","com.apple.SafariTechnologyPreview","com.google.Chrome","com.microsoft.edgemac","company.thebrowser.Browser","com.brave.Browser","org.mozilla.firefox","org.chromium.Chromium"]
  static func key(_ domain:String) -> String? {
    let host=domain.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    guard host.count<=253, host.contains("."),
      host.split(separator:".",omittingEmptySubsequences:false).allSatisfy({
        !$0.isEmpty && $0.count<=63 && !$0.hasPrefix("-") && !$0.hasSuffix("-") &&
        $0.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || $0=="-")}
      }) else {return nil}
    return "web:"+host
  }
  static func key(url:URL) -> String? {
    guard ["https","http"].contains(url.scheme?.lowercased() ?? ""),let host=url.host else {return nil}
    return key(host)
  }
}

struct Destination {
  let pid: pid_t
  let element: AXUIElement
  let range: CFRange?
  // Called only for configured browsers when the user has opted into site rules.
  // No tab title, address-bar text, page contents or URL path are retained.
  func webKey() -> String? {
    var node=element
    var top:String?
    let start=ProcessInfo.processInfo.systemUptime
    for _ in 0..<32 {
      if ProcessInfo.processInfo.systemUptime-start > 0.12 {return nil}
      let role=Self.attribute(node,kAXRoleAttribute) as? String
      if role=="AXWebArea" {
        let raw=Self.attribute(node,"AXURL")
        let url=(raw as? URL) ?? (raw as? String).flatMap(URL.init(string:))
        top=url.flatMap(WebScope.key(url:))
      }
      if role=="AXWindow" || role=="AXApplication" {return top}
      guard let parent=Self.attribute(node,kAXParentAttribute),
        CFGetTypeID(parent)==AXUIElementGetTypeID() else {return nil}
      node=parent as! AXUIElement
    }
    return nil
  }
  static func attribute(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
    var v: CFTypeRef?
    guard AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success else { return nil }
    return v
  }
  static func selection(_ e: AXUIElement) -> CFRange? {
    guard let v = attribute(e, kAXSelectedTextRangeAttribute), CFGetTypeID(v) == AXValueGetTypeID()
    else { return nil }
    var r = CFRange()
    return AXValueGetValue(v as! AXValue, .cfRange, &r) ? r : nil
  }
  static func read(_ pid: pid_t) -> Destination? {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 0.14)
    guard let el = attribute(app, kAXFocusedUIElementAttribute),
      CFGetTypeID(el) == AXUIElementGetTypeID()
    else { return nil }
    let e = el as! AXUIElement
    AXUIElementSetMessagingTimeout(e, 0.14)
    guard attribute(e, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else {
      return nil
    }
    return Destination(pid: pid, element: e, range: selection(e))
  }
  var writable: Bool {
    let role = Self.attribute(element, kAXRoleAttribute) as? String ?? ""
    guard Self.attribute(element, kAXEnabledAttribute) as? Bool != false else { return false }
    if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) { return true }
    return ["AXGroup", "AXWebArea"].contains(role) && range != nil
      && Self.attribute(element, "AXEditable") as? Bool == true
  }

  // Read at most one adjoining UTF-16 unit per side. Never send context to the network.
  func stitched(_ text: String) -> String {
    guard let range, range.location >= 0, range.length == 0, writable else { return text }
    func adjacent(_ location: Int) -> Character? {
      guard location >= 0 else { return nil }
      var span = CFRange(location: location, length: 1)
      var result: CFTypeRef?
      guard let arg = AXValueCreate(.cfRange, &span),
        AXUIElementCopyParameterizedAttributeValue(
          element, kAXStringForRangeParameterizedAttribute as CFString, arg, &result) == .success
      else { return nil }
      return (result as? String)?.first
    }
    return Self.join(text, before: adjacent(range.location - 1), after: adjacent(range.location))
  }
  static func join(_ text: String, before: Character?, after: Character?) -> String {
    guard !text.isEmpty, !text.contains("\n") else { return text }
    func word(_ c: Character?) -> Bool {
      guard let c else { return false }
      return c.isASCII && (c.isLetter || c.isNumber)
    }
    var out = text
    if let left = before, left == out.first, "，。、；：,.;:".contains(left), out.count > 1 {
      out.removeFirst()
    }
    if word(before) && word(out.first) { out = " " + out }
    if let right = after, !right.isWhitespace, out.last == "。", out.count > 1 { out.removeLast() }
    if word(out.last) && word(after) { out += " " }
    return out
  }

  enum Receipt: Equatable {
    case confirmed, changed, unsupported, unconfirmed
    var message: String {
      switch self {
      case .confirmed: "已输入"
      case .changed: "光标或窗口已变，未写入"
      case .unsupported: "当前输入框无法写入"
      case .unconfirmed: "未能确认写入，请检查输入框"
      }
    }
  }

  // A web editor may report AXSelectedText success without dispatching an input event.
  // Commit through the editor's normal paste path and verify the inserted span locally.
  @MainActor private func current(unchanged: Bool) -> Destination? {
    guard !IsSecureEventInputEnabled(),
      NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
      let now = Self.read(pid), CFEqual(now.element, element)
    else { return nil }
    if unchanged, let r = range,
      r.location != now.range?.location || r.length != now.range?.length
    {
      return nil
    }
    return now
  }

  @MainActor var stillFocused:Bool { current(unchanged:false) != nil }
  @MainActor func trackedEdit(_ count:Int,total:Int)->String? {
    guard let start=range?.location,let next=Self.attribute(element,kAXNumberOfCharactersAttribute) as? Int,
      next>=0, next<=200000, abs(next-total)<=16 else {return nil}
    // Never expand the range into pre-existing text following an insertion.
    guard next==total || start+count==total else {return nil}
    return trackedSpan(count+(next-total),total:next)?.0
  }
  // For correction learning, never fall back to the full value of a chat field.
  @MainActor func trackedSpan(_ count: Int, total: Int?) -> (String,Int)? {
    guard let at = range?.location, at >= 0, count > 0, count <= 1024,
      let now = current(unchanged:false), now.writable, let caret = now.range,
      let size = Self.attribute(element,kAXNumberOfCharactersAttribute) as? Int,
      size >= at + count, size <= 200000, total == nil || size == total,
      caret.location >= at, caret.location + caret.length <= at + count else { return nil }
    if let marked = Self.attribute(element,"AXTextInputMarkedRange") {
      var composition = CFRange()
      guard CFGetTypeID(marked) == AXValueGetTypeID(),
        AXValueGetValue(marked as! AXValue,.cfRange,&composition), composition.length == 0
      else { return nil }
    }
    var requested = CFRange(location:at,length:count)
    var result: CFTypeRef?
    guard let arg = AXValueCreate(.cfRange,&requested),
      AXUIElementCopyParameterizedAttributeValue(element,kAXStringForRangeParameterizedAttribute as CFString,arg,&result) == .success,
      let value = result as? String, value.utf16.count == count else { return nil }
    return (value,size)
  }

  @MainActor private func landed(_ text: String) async -> Bool {
    let size = text.utf16.count
    guard let r = range, r.location >= 0, r.location < Int.max - size else { return false }
    var span = CFRange(location: r.location, length: size)
    let requested = AXValueCreate(.cfRange, &span)!
    for delay in [65, 85, 130, 200, 250, 320, 400] {
      try? await Task.sleep(for: .milliseconds(delay))
      guard !Task.isCancelled, !IsSecureEventInputEnabled(),
        NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return false }
      // A busy Chromium renderer can time out on AX while it is still reading
      // the pasteboard. Retry only the read, never the actual paste.
      guard let now = Self.read(pid) else { continue }
      guard CFEqual(now.element, element) else { return false }
      guard now.range?.length == 0, now.range?.location == r.location + size else { continue }
      var actual: CFTypeRef?
      if AXUIElementCopyParameterizedAttributeValue(
        element,
        kAXStringForRangeParameterizedAttribute as CFString, requested, &actual) == .success,
        let s = actual as? String, s == text
      {
        return true
      }
      // Some Chromium controls expose the value but not AXStringForRange.
      if let value = Self.attribute(element, kAXValueAttribute) as? NSString,
        value.length >= r.location + size,
        value.substring(with: NSRange(location: r.location, length: size)) == text
      {
        return true
      }
    }
    return false
  }

  @MainActor private static var pendingRestore: (() -> Void)?
  @MainActor static func finishPaste() {
    pendingRestore?()
    pendingRestore = nil
  }

  @MainActor func insert(_ text: String) async -> Receipt {
    guard !text.isEmpty, current(unchanged: true) != nil else { return .changed }
    let role = Self.attribute(element, kAXRoleAttribute) as? String ?? ""
    guard writable else { return .unsupported }
    // Native AppKit text views can replace a selection without touching the clipboard.
    // A browser editor must receive a real paste event, even when AX claims it is writable.
    var node = element
    var web = false
    for _ in 0..<24 {
      guard let parent = Self.attribute(node, kAXParentAttribute),
        CFGetTypeID(parent) == AXUIElementGetTypeID()
      else { break }
      node = parent as! AXUIElement
      let name = Self.attribute(node, kAXRoleAttribute) as? String
      if name == "AXWebArea" {
        web = true
        break
      }
      if name == "AXWindow" { break }
    }
    let bundle = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? ""
    if !web, Self.attribute(element, "AXTextInputMarkedRange") == nil,
      bundle.hasPrefix("com.apple."), role == "AXTextArea", range != nil,
      current(unchanged: true) != nil,
      AXUIElementSetAttributeValue(element, kAXSelectedTextAttribute as CFString, text as CFString)
        == .success
    {
      return await landed(text) ? .confirmed : .unconfirmed
    }
    guard let src = CGEventSource(stateID: .combinedSessionState) else { return .unsupported }
    let events = [(55, true), (9, true), (9, false), (55, false)].compactMap { key, down in
      CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(key), keyDown: down)
    }
    guard events.count == 4 else { return .unsupported }
    guard Self.pendingRestore == nil else { return .unsupported }
    let board = NSPasteboard.general
    let serial = board.changeCount
    var saved: [NSPasteboardItem] = []
    let original = board.pasteboardItems ?? []
    var total = 0
    guard original.count <= 5 else { return .unsupported }
    for item in original {
      guard
        item.types.allSatisfy({ type in
          !["concealed", "transient", "password"].contains {
            type.rawValue.lowercased().contains($0)
          }
        })
      else { return .unsupported }
      let copy = NSPasteboardItem()
      for type in item.types {
        guard let data = item.data(forType: type), data.count < 5_000_000 - total,
          copy.setData(data, forType: type)
        else { return .unsupported }
        total += data.count
      }
      saved.append(copy)
    }
    guard !Task.isCancelled, current(unchanged: true) != nil, board.changeCount == serial else {
      return .changed
    }
    let payload = NSPasteboardItem()
    payload.setString(text, forType: .string)
    payload.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
    board.clearContents()
    guard board.writeObjects([payload]) else {
      board.writeObjects(saved)
      return .unsupported
    }
    let version = board.changeCount
    func restore() {
      guard board.changeCount == version else { return }
      board.clearContents()
      if !saved.isEmpty { board.writeObjects(saved) }
    }
    Self.pendingRestore = restore
    defer { Self.finishPaste() }
    try? await Task.sleep(for: .milliseconds(30))
    guard !Task.isCancelled, board.changeCount == version, current(unchanged: true) != nil else {
      return .changed
    }
    for i in 0..<4 {
      if i == 1
        && (Task.isCancelled || board.changeCount != version || current(unchanged: true) == nil)
      {
        events[3].flags = []
        events[3].postToPid(pid)
        return .changed
      }
      events[i].flags = i == 3 ? [] : .maskCommand
      events[i].postToPid(pid)
      if i < 3 { try? await Task.sleep(for: .milliseconds(12)) }
    }
    let sent = ContinuousClock.now
    let confirmed = await landed(text)
    // Keep restoration inside this operation so a fast retry or quit cannot race it.
    if !confirmed && board.changeCount == version {
      // Even if focus disappears immediately, the posted event may still be queued.
      await Task.detached {
        try? await Task.sleep(until: sent + .milliseconds(1200), clock: .continuous)
      }.value
    }
    return confirmed ? .confirmed : .unconfirmed
  }
}

final class KeyListener {
  var changed: ((Bool) -> Void)?
  var actions = VoiceAction.defaults
  var invoke: ((VoiceAction) -> Void)?
  var escape: (() -> Void)?
  var listening: Bool {
    port.map { CFMachPortIsValid($0) && CGEvent.tapIsEnabled(tap: $0) } ?? false
  }
  var active = false
  var shortcut = Shortcut.grave
  var mode = GestureMode.toggle
  var paused = false
  var recording: ((Shortcut?, Bool) -> Void)?
  private var pending: Int64?
  private var eaten: Int64?
  private var blocked = false

  func accept(_ type: CGEventType, _ code: Int64, _ flags: CGEventFlags, repeatKey: Bool = false)
    -> Bool
  {
    let c = code == 179 ? 63 : code
    let mods = flags.intersection(Shortcut.full)
    if type == .keyUp, c == eaten {
      eaten = nil
      if pressed {
        pressed = false
        changed?(false)
      }
      return true
    }
    if type == .keyDown && c == eaten { return true }
    if let receive = recording {
      if type == .keyDown {
        pending = nil
        if !repeatKey {
          eaten = c
          let key = Shortcut(code: c, mask: mods.rawValue)
          receive(key.valid ? key : nil, c == 53)
        }
        return true
      }
      if type == .flagsChanged {
        if let flag = Shortcut.modifiers[c], flags.contains(flag), mods.subtracting(flag).isEmpty {
          pending = c
        } else if pending == c && mods.isEmpty {
          pending = nil
          receive(Shortcut(code: c), false)
        } else {
          pending = nil
        }
      }
      return false
    }
    if type == .keyDown && c == 53 && active {
      escape?()
      return true
    }
    if paused && !active { return false }
    if type == .keyDown, !repeatKey, !paused, let invoke,
      let action = VoiceAction.allCases.first(where: {
        let key = actions[$0.rawValue]
        return key?.code == c && key?.mask == mods.rawValue && key != shortcut
      })
    {
      if pressed {
        pressed = false
        blocked = true
        if mode != .toggle { escape?() }
      }
      eaten = c
      invoke(action)
      return true
    }
    if let bit = Shortcut.modifiers[shortcut.code] {
      if type == .flagsChanged && c == shortcut.code {
        if flags.contains(bit) {
          guard !pressed && !blocked && mods.subtracting(bit).isEmpty else { return false }
          pressed = true
          if mode != .toggle { changed?(true) }
        } else {
          blocked = false
          if pressed {
            pressed = false
            if mode == .toggle { changed?(true) }
            changed?(false)
          }
        }
        return c == 63
      }
      if pressed
        && (type == .keyDown || type == .flagsChanged || type == .leftMouseDown
          || type == .rightMouseDown)
      {
        pressed = false
        blocked = true
        if mode != .toggle { escape?() }
      }
      return false
    }
    guard type == .keyDown, c == shortcut.code, mods.rawValue == shortcut.mask, !repeatKey else {
      return false
    }
    pressed = true
    eaten = c
    changed?(true)
    return true
  }
  func resetKey() {
    pressed = false
    blocked = false
    eaten = nil
    pending = nil
  }

  var pressed = false
  private var port: CFMachPort?
  private var source: CFRunLoopSource?
  func install() {
    if let port {
      if CFMachPortIsValid(port) {
        if !CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: true) }
        return
      }
      remove()
    }
    guard AXIsProcessTrusted() else { return }
    let mask =
      (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
      | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.leftMouseDown.rawValue)
      | (1 << CGEventType.rightMouseDown.rawValue)
    guard
      let tap = CGEvent.tapCreate(
        tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
        eventsOfInterest: CGEventMask(mask),
        callback: { _, type, event, ctx in
          guard let ctx else { return Unmanaged.passUnretained(event) }
          let listener = Unmanaged<KeyListener>.fromOpaque(ctx).takeUnretainedValue()
          if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let p = listener.port { CGEvent.tapEnable(tap: p, enable: true) }
            listener.resetKey()
            listener.escape?()
            return Unmanaged.passUnretained(event)
          }
          let code = event.getIntegerValueField(.keyboardEventKeycode)
          if listener.recording != nil && !NSApp.isActive {
            listener.recording?(nil, true)
            listener.recording = nil
          }
          if listener.accept(
            type, code, event.flags,
            repeatKey: type == .keyDown && event.getIntegerValueField(.keyboardEventAutorepeat) != 0
          ) {
            return nil
          }
          return Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque())
    else { return }
    port = tap
    let src = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
    source = src
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
  }
  func remove() {
    if let p = port {
      CGEvent.tapEnable(tap: p, enable: false)
      CFMachPortInvalidate(p)
    }
    port = nil
    source = nil
    resetKey()
    active = false
  }
}
