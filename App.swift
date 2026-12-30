import AppKit
import Sparkle
import SwiftUI

// WKWebView consumes the mouse down even in the transparent title area.
// Keep the native controls and the outer resize edges with AppKit.
final class VoiceWindow:NSWindow {
  private var down:NSEvent?
  override func sendEvent(_ event:NSEvent) {
    if event.type == .leftMouseDown {
      down=event
      let p=event.locationInWindow
      let top=frame.height-p.y
      if p.x>84 && p.x<frame.width-6 && top>=4 && top<30 && attachedSheet==nil {
        if event.clickCount==2 {performZoom(nil)}
        else {dragBackground()}
        return
      }
    } else if event.type == .leftMouseUp {down=nil}
    super.sendEvent(event)
  }
  func dragBackground() {
    guard attachedSheet==nil,let event=down,event.window===self,
          NSEvent.pressedMouseButtons & 1 != 0 else{return}
    down=nil
    performDrag(with:event)
  }
}

final class HUDPanel: NSPanel {
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
@main @MainActor final class App: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate
{
  static func main() {
    if CommandLine.arguments.dropFirst().elementsEqual(["--import-deepseek-key"]) {
      exit(Vault.importEnvironment())
    }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let owner = App()
    app.delegate = owner
    withExtendedLifetime(owner) { app.run() }
  }
  let check = CommandLine.arguments.contains("--check")
  lazy var model = Model(testing: check)
  var item: NSStatusItem!
  var timer: Timer?
  var updater: SPUStandardUpdaterController?
  @objc func checkUpdates() {
    guard !model.active,!model.enrolling else {model.notify("请先结束听写或声纹录入");return}
    guard let updater,updater.updater.canCheckForUpdates else {model.notify("正在检查更新，请稍候");return}
    updater.checkForUpdates(nil)
  }
  @objc func openGuide() {
    guard !model.active,!model.enrolling else {return}
    show()
    studio.guide=true
    studio.push(force:true)
  }
  var window: NSWindow!
  lazy var studio = Studio(model)
  var hud: HUDPanel!
  func applicationDidFinishLaunching(_ notification: Notification) {
    if !check, let id = Bundle.main.bundleIdentifier,
      let existing = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(
        where: { $0.processIdentifier != getpid() && $0.activationPolicy != .prohibited })
    {
      existing.activate()
      NSApp.terminate(nil)
      return
    }
    let bar = NSMenu()
    let root = NSMenuItem()
    bar.addItem(root)
    let appMenu = NSMenu()
    root.submenu = appMenu
    appMenu.addItem(
      withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    appMenu.addItem(
      withTitle: "退出 meo 语音输入", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    let editItem = NSMenuItem()
    bar.addItem(editItem)
    let edit = NSMenu(title: "编辑")
    editItem.submenu = edit
    for (name, selector, key) in [
      ("撤销", "undo:", "z"), ("剪切", "cut:", "x"), ("复制", "copy:", "c"), ("粘贴", "paste:", "v"),
      ("全选", "selectAll:", "a"),
    ] {
      edit.addItem(withTitle: name, action: NSSelectorFromString(selector), keyEquivalent: key)
    }
    NSApp.mainMenu = bar
    let pages=NSMenuItem()
    bar.addItem(pages)
    let navigation=NSMenu(title:"前往")
    pages.submenu=navigation
    let destinations:[Page]=[.home,.history,.learning,.words,.phrases,.personalize,.voice,.settings]
    for (i,page) in destinations.enumerated() {
      let link=navigation.addItem(withTitle:page.rawValue,action:#selector(goToPage(_:)),keyEquivalent:String(i+1))
      link.target=self
      link.representedObject=page.rawValue
    }
    let frame = NSRect(x: 0, y: 0, width: 960, height: 680)
    window = VoiceWindow(
      contentRect: frame,
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    window.title = "meo 语音输入"
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.isReleasedWhenClosed = false
    window.isMovableByWindowBackground = true
    window.contentView = studio.web
    if !check {
      let cover = NSVisualEffectView(frame: studio.web.bounds)
      cover.autoresizingMask = [.width, .height]
      cover.blendingMode = .withinWindow
      cover.material = .windowBackground
      let indicator = NSProgressIndicator()
      indicator.style = .spinning
      indicator.controlSize = .small
      indicator.startAnimation(nil)
      let label = NSTextField(labelWithString: "正在打开 meo 语音输入…")
      label.textColor = .secondaryLabelColor
      let stack = NSStackView(views: [indicator, label])
      stack.translatesAutoresizingMaskIntoConstraints = false
      cover.addSubview(stack)
      NSLayoutConstraint.activate([
        stack.centerXAnchor.constraint(equalTo: cover.centerXAnchor),
        stack.centerYAnchor.constraint(equalTo: cover.centerYAnchor),
      ])
      studio.web.addSubview(cover)
      studio.onReady = { [weak cover] in cover?.removeFromSuperview() }
    }
    window.setContentSize(frame.size)
    window.minSize = NSSize(width: 884, height: 640)
    window.center()
    window.delegate = self
    if !check {window.setFrameAutosaveName("MeoVoiceMainWindow")}
    hud = HUDPanel(
      contentRect: NSRect(x: 0, y: 0, width: 418, height: 152),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    hud.isMovableByWindowBackground = true
    hud.isOpaque = false
    hud.backgroundColor = .clear
    hud.hasShadow = false
    hud.isFloatingPanel = true
    hud.level = .statusBar
    hud.hidesOnDeactivate = false
    hud.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    hud.contentView = NSHostingView(rootView: Bubble(m: model))
    model.openWindow = { [weak self] in self?.show() }
    model.dismissHUD = { [weak self] in self?.hud.orderOut(nil) }
    model.presentHUD = { [weak self] in self?.display() }
    if check {
      Task { await verify() }
      return
    }
    let updates=SPUStandardUpdaterController(startingUpdater:true,updaterDelegate:nil,userDriverDelegate:nil)
    updater=updates
    studio.checkUpdate={ [weak self] in self?.checkUpdates() }
    studio.updatePreference={ [weak updates] enabled in
      if let enabled {updates?.updater.automaticallyChecksForUpdates=enabled}
      return updates?.updater.automaticallyChecksForUpdates ?? false
    }
    studio.push(force:true)
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "meo 语音输入")
    item.button?.toolTip = "meo 语音输入"
    let menu = NSMenu()
    menu.delegate = self
    item.menu = menu
    model.permissions()
    timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
      Task { @MainActor in if let self, !self.model.active { self.model.permissions() } }
    }
    Task {
      await model.inspect()
      if CommandLine.arguments.contains("--request-mic"), !model.microphone { model.requestMic() }
    }
    show()
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ label: String, _ selector: Selector, _ key: String = "") {
      menu.addItem(withTitle: label, action: selector, keyEquivalent: key).target = self
    }
    add("打开 meo 语音输入", #selector(show))
    if model.active { add("取消听写", #selector(cancel)) }
    if model.latest != nil { add("复制上一次听写", #selector(copyLast)) }
    menu.addItem(.separator())
    add(model.paused ? "恢复听写键" : "暂停听写键  ·  " + model.keyName, #selector(pause))
    add("最近记录", #selector(history))
    add("学习记录", #selector(learning))
    add("文风与行业", #selector(personalize))
    add("我的声纹", #selector(profile))
    add("个人词典", #selector(terms))
    add("使用引导", #selector(openGuide))
    add("检查更新…", #selector(checkUpdates))
    add("设置…", #selector(settings), ",")
    menu.addItem(.separator())
    add("退出 meo 语音输入", #selector(quit), "q")
  }
  @objc func show() {
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func display() {
    let screen =
      NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
    if let r = screen?.visibleFrame {
      hud.setFrameOrigin(NSPoint(x: r.midX - hud.frame.width / 2, y: r.minY + 12))
    }
    if !hud.isVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
      hud.alphaValue = 0
      hud.orderFrontRegardless()
      NSAnimationContext.runAnimationGroup { ctx in
        ctx.duration = 0.13
        hud.animator().alphaValue = 1
      }
    } else {
      hud.alphaValue = 1
      hud.orderFrontRegardless()
    }
  }
  @objc func pause() { if !model.active { model.paused.toggle() } }
  @objc func history() { model.page = .history; show() }
  @objc func learning() { model.page = .learning; show() }
  @objc func goToPage(_ item:NSMenuItem) {
    guard let raw=item.representedObject as? String,let page=Page(rawValue:raw) else {return}
    model.stopCapture()
    if model.enrolling {model.stopEnrollment()}
    if model.trialArmed {model.trial(false)}
    model.page=page
    show()
  }
  @objc func personalize() { model.page = .personalize; show() }
  @objc func profile() {
    model.page = .voice
    show()
  }
  @objc func settings() {
    model.page = .settings
    show()
  }
  @objc func terms() {
    model.page = .words
    show()
  }
  @objc func cancel() { model.cancel() }
  @objc func copyLast() { if let last = model.latest { model.copy(last.text) } }
  @objc func quit() { NSApp.terminate(nil) }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    show()
    return true
  }
  func windowDidResignKey(_ notification: Notification) { model.stopCapture() }
  func windowWillClose(_ notification: Notification) {
    model.stopEnrollment()
    model.stopCapture()
    if model.trialArmed { model.trial(false) }
    if model.active && !hud.isVisible { model.cancel() }
  }
  func applicationWillTerminate(_ notification: Notification) {
    timer?.invalidate()
    model.close()
    Destination.finishPaste()
  }
}
