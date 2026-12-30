import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let bar = NSMenu()
let first = NSMenuItem()
first.submenu = NSMenu()
bar.addItem(first)
let edit = NSMenu(title: "编辑")
edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
let root = NSMenuItem()
root.submenu = edit
bar.addItem(root)
app.mainMenu = bar
let window = NSWindow(
  contentRect: NSRect(x: 0, y: 0, width: 710, height: 180), styleMask: [.titled, .closable],
  backing: .buffered, defer: false)
window.title = "meo 语音输入 · 隔离测试文稿"
window.center()
let field = NSTextView(frame: NSRect(x: 22, y: 22, width: 666, height: 125))
field.isRichText = false
field.font = NSFont.systemFont(ofSize: 23)
field.string = "测试 · "
field.setSelectedRange(NSRange(location: field.string.utf16.count, length: 0))
window.contentView?.addSubview(field)
window.makeKeyAndOrderFront(nil)
window.makeFirstResponder(field)
app.activate(ignoringOtherApps: true)
if CommandLine.arguments.contains("--edit-sample") {
  Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { timer in
    guard field.string.hasSuffix("复盘素材清单") else {return}
    timer.invalidate()
    DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
      guard field.string.hasSuffix("复盘素材清单") else {return}
      field.insertText("捋捋细节再回顾",replacementRange:NSRange(location:field.string.utf16.count-6,length:2))
    }
  }
  Timer.scheduledTimer(withTimeInterval:0.12,repeats:true) { timer in
    guard field.string.hasSuffix("帮我看一下原图") else { return }
    timer.invalidate()
    DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
      guard field.string.hasSuffix("帮我看一下原图") else { return }
      field.insertText("瞧瞧",replacementRange:NSRange(location:field.string.utf16.count-5,length:3))
    }
  }
  Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { timer in
    guard field.string.hasSuffix("江城申峰设计咨询有限公司。") else {return}
    timer.invalidate()
    DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
      let at=field.string.utf16.count-"申峰设计咨询有限公司。".utf16.count
      field.insertText("",replacementRange:NSRange(location:at,length:1))
      DispatchQueue.main.asyncAfter(deadline:.now()+1.6) {
        field.insertText("深",replacementRange:NSRange(location:at,length:0))
      }
    }
  }
  var scheduled = false
  Timer.scheduledTimer(withTimeInterval:0.1,repeats:true) { timer in
    guard !scheduled, field.string.hasSuffix("今天去正州开会") else { return }
    scheduled = true
    timer.invalidate()
    DispatchQueue.main.asyncAfter(deadline:.now()+0.65) {
      guard field.string.hasSuffix("今天去正州开会") else { return }
      field.insertText("郑",replacementRange:NSRange(location:field.string.utf16.count-4,length:1))
    }
  }
}
app.run()
