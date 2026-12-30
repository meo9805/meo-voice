import AppKit

enum VoiceAction: String, CaseIterable {
  case paste = "粘贴上一条"
  case translate = "语音翻译"
  case ask = "语音提问"
  static let defaults: [String: Shortcut] = [
    VoiceAction.paste.rawValue: .init(
      code: 9, mask: CGEventFlags([.maskControl, .maskCommand]).rawValue),
    VoiceAction.translate.rawValue: .init(
      code: 17, mask: CGEventFlags([.maskControl, .maskAlternate]).rawValue),
    VoiceAction.ask.rawValue: .init(
      code: 38, mask: CGEventFlags([.maskControl, .maskAlternate]).rawValue),
  ]
}
enum GestureMode: String, CaseIterable {
  case toggle = "点按切换"
  case hold = "按住说话"
  case both = "长按或轻点"
  var instruction: String {
    switch self {
    case .toggle: "点一下开始，再点一下结束"
    case .hold: "按住说话，松开输入"
    case .both: "长按说话，轻点切换免提"
    }
  }
}
struct Shortcut: Codable, Equatable, Hashable {
  var code: Int64
  var mask: UInt64 = 0
  static let grave = Shortcut(code: 50)
  static let fn = Shortcut(code: 63)
  static let ctrl = Shortcut(code: 59)
  static let quick = [grave, ctrl, fn, Shortcut(code: 61)]
  static let modifiers: [Int64: CGEventFlags] = [
    59: .maskControl, 62: .maskControl, 58: .maskAlternate, 61: .maskAlternate,
    63: .maskSecondaryFn,
  ]
  static let full: CGEventFlags = [.maskControl, .maskAlternate, .maskCommand, .maskShift]
  static let names: [Int64: String] = [
    50: "·", 59: "左 Ctrl", 62: "右 Ctrl", 61: "右 ⌥", 58: "左 ⌥", 63: "Fn", 49: "空格",
    0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B",
    12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 31: "O", 32: "U", 34: "I", 35: "P",
    37: "L", 38: "J", 40: "K", 45: "N", 46: "M",
    18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 25: "9", 26: "7", 28: "8", 29: "0",
    24: "=", 27: "-", 30: "]", 33: "[", 39: "'", 41: ";", 42: "\\", 43: ",", 44: "/", 47: ".",
    122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
    109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
    79: "F18", 80: "F19",
  ]
  var label: String {
    let f = CGEventFlags(rawValue: mask)
    return [
      (f.contains(.maskControl) ? "⌃" : ""), (f.contains(.maskAlternate) ? "⌥" : ""),
      (f.contains(.maskShift) ? "⇧" : ""), (f.contains(.maskCommand) ? "⌘" : ""),
      Self.names[code] ?? "?",
    ].joined()
  }
  var valid: Bool {
    guard Self.names[code] != nil else { return false }
    if Self.modifiers[code] != nil { return mask == 0 }
    if mask == 0 { return code == 50 || code >= 64 }
    let f = CGEventFlags(rawValue: mask)
    guard f == f.intersection(Self.full), f != .maskShift else { return false }
    if f == .maskCommand && [0, 6, 7, 8, 9, 12, 13, 46, 49, 50].contains(code) { return false }
    return !(code == 49 && (f == .maskControl || f == [.maskCommand, .maskAlternate]))
  }
}
