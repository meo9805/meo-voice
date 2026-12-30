import AppKit

// This separate executable is never bundled. Its input and destination are both fixed.
@main struct FlowTest {
  @MainActor static func main() async {
    guard CommandLine.arguments.contains("--fixture-audio"),
      let pid = Int32(CommandLine.arguments.last ?? ""),
      let app = NSRunningApplication(processIdentifier: pid),
      app.bundleIdentifier == "local.meo.voice.fixture"
    else { exit(2) }
    let _ = NSApplication.shared
    app.activate(options: [])
    try? await Task.sleep(for: .milliseconds(400))
    guard app.isActive, let initial = Destination.read(pid) else {
      print("focus missing")
      exit(2)
    }
    func value() -> String { Destination.attribute(initial.element, "AXValue") as? String ?? "" }
    let seed = "测试 · "
    guard value() == seed else { exit(2) }
    let m = Model(testing: true)
    m.mode = .tidy
    m.profile.rules["local.meo.voice.fixture"]=AppRule(name:"文稿",style:"商务沟通",field:"摄影修图",localOnly:true)
    m.microphone = true
    m.connected = true
    if !CommandLine.arguments.contains("--learn") {
    await m.inspect()
    func tap() async {
      guard app.isActive, let now = Destination.read(pid), CFEqual(now.element, initial.element)
      else {
        print("focus changed")
        exit(2)
      }
      _ = m.keys.accept(.keyDown, 50, [])
      _ = m.keys.accept(.keyUp, 50, [])
      try? await Task.sleep(for: .milliseconds(90))
    }
    func waitDone() async {
      for _ in 0..<100 where m.active { try? await Task.sleep(for: .milliseconds(80)) }
      print("phase", m.phase, m.message)
    }
    await tap()
    try? await Task.sleep(for: .milliseconds(750))
    _ = m.keys.accept(.keyDown, 53, [])
    _ = m.keys.accept(.keyUp, 53, [])
    try? await Task.sleep(for: .milliseconds(500))
    guard !m.active, value() == seed, m.entries.isEmpty else {
      print("escape failed")
      exit(1)
    }
    print("Esc PASS")
    await tap()
    try? await Task.sleep(for: .milliseconds(3200))
    var r = CFRange(location: 0, length: 0)
    guard
      AXUIElementSetAttributeValue(
        initial.element, "AXSelectedTextRange" as CFString, AXValueCreate(.cfRange, &r)!)
        == .success
    else { exit(2) }
    await tap()
    await waitDone()
    guard value() == seed, m.needsReview, m.entries.first?.text.contains("新版") == true else {
      print("focus protection failed")
      exit(1)
    }
    print("caret guard PASS")
    r.location = seed.utf16.count
    guard
      AXUIElementSetAttributeValue(
        initial.element, "AXSelectedTextRange" as CFString, AXValueCreate(.cfRange, &r)!)
        == .success
    else { exit(2) }
    _ = m.keys.accept(.keyDown, 9, [.maskControl, .maskCommand])
    _ = m.keys.accept(.keyUp, 9, [])
    try? await Task.sleep(for: .milliseconds(180))
    await waitDone()
    guard let entry = m.entries.first, value() == seed + entry.text, m.entries.count == 1,
      !m.needsReview
    else {
      print(
        "replay failed", value().utf16.count, m.entries.count,
        Destination.read(pid)?.range?.location ?? -1)
      exit(1)
    }
    print("replay PASS")
    let prior = value()
    await tap()
    try? await Task.sleep(for: .milliseconds(3250))
    await tap()
    await waitDone()
    guard let latest = m.entries.first, latest.text.contains("新版"), m.entries.count == 2,
      value() == prior + latest.text, !m.needsReview
    else {
      print("write failed")
      exit(1)
    }
    guard latest.appID=="local.meo.voice.fixture",latest.style=="商务沟通",latest.localOnly==true,
      latest.cloudMS == nil, m.selectedFields == [.photo] else { print("app rule mismatch"); exit(1) }
    print("app rule selected, network suppressed PASS")
    guard let timing=latest.timing,let capture=timing["capture"],capture>1000,
      timing["first"] != nil,timing["asr"] != nil,timing["write"] != nil,
      timing["gate"]==nil, timing["speaker"]==nil else {print("invalid stage timing");exit(1)}
    print("asr to editor PASS", latest.ms, "ms",timing)
    let priorDemo = value()
    m.protected = true
    m.trial(true)
    guard m.trialArmed else { exit(1) }
    await tap()
    await waitDone()
    guard m.demo, m.entries.count == 2, m.preview.contains("新版"), value() == priorDemo + m.preview,
      !m.needsReview, m.protected
    else {
      print("sample mismatch")
      exit(1)
    }
    print("one-shot local ASR sample PASS")
    }
    m.protected = true
    let wrong = "今天去正州开会"
    guard let field = Destination.read(pid), field.pid == pid,
      await field.insert(wrong) == .confirmed, value().hasSuffix(wrong) else { exit(1) }
    let row = Entry(id:UUID(),date:Date(),raw:wrong,text:wrong,ms:0,source:"本机",demo:false)
    m.entries = [row]
    m.latest = row
    m.autoLearn = true
    m.observeCorrection(field,row)
    try? await Task.sleep(for:.milliseconds(3400))
    guard m.terms.first?.written == "郑州", m.latest?.text == "今天去郑州开会" else {
      print("learn failed",field.trackedSpan(wrong.utf16.count,total:nil) != nil, value().hasSuffix("今天去郑州开会"))
      exit(1)
    }
    m.undoLearning()
    guard m.terms.first?.written != "郑州", value().hasSuffix("今天去郑州开会") else {exit(1)}
    print("automatic learning and undo PASS")
    let line="帮我看一下原图", id="local.meo.voice.fixture"
    guard let editor=Destination.read(pid), await editor.insert(line) == .confirmed else {exit(1)}
    for _ in 0..<2 {
      m.entries=[Entry(id:UUID(),date:Date(),raw:line,text:line,ms:0,source:"本机",demo:false,verified:true,appID:id)]
      m.learnStyle(0,"帮我瞧瞧原图")
    }
    let trial=Entry(id:UUID(),date:Date(),raw:line,text:line,ms:0,source:"本机",demo:false,verified:true,appID:id)
    m.entries=[trial]
    m.latest=trial
    m.observeCorrection(editor,trial)
    try? await Task.sleep(for:.milliseconds(3300))
    guard m.profile.apply("帮我看一下文档",app:id,style:.natural)=="帮我瞧瞧文档",
      m.profile.apply("帮我看一下文档",app:"elsewhere",style:.natural)=="帮我看一下文档",
      value().hasSuffix("帮我瞧瞧原图") else {print("expression learning failed");exit(1)}
    print("expression choice from shorter edit, novel sentence and isolation PASS")
    let sample="复盘素材清单"
    guard let growing=Destination.read(pid), await growing.insert(sample) == .confirmed else {exit(1)}
    for suffix in ["样片细节","活动安排"] {
      let seed="复盘"+suffix
      m.entries=[Entry(id:UUID(),date:Date(),raw:seed,text:seed,ms:0,source:"本机",demo:false,verified:true,appID:id)]
      m.learnStyle(0,"捋捋细节再回顾"+suffix)
    }
    let third=Entry(id:UUID(),date:Date(),raw:sample,text:sample,ms:0,source:"本机",demo:false,verified:true,appID:id)
    m.entries=[third];m.latest=third
    m.observeCorrection(growing,third)
    try? await Task.sleep(for:.milliseconds(3300))
    let next="复盘成片效果"
    guard value().hasSuffix("捋捋细节再回顾素材清单"),
      m.profile.apply(next,app:id,style:.natural)=="捋捋细节再回顾成片效果",
      let item=m.profile.tastes[id]?.learned.first(where:{$0.from=="复盘"}) else {
      print("longer edit failed",m.profile.tastes[id]?.signals ?? []);exit(1)
    }
    m.forget(id,id:item.id)
    guard m.profile.apply(next,app:id,style:.natural)==next else {exit(1)}
    print("unlisted expression, longer edit, generalization and forget PASS")
    let org="江城申峰设计咨询有限公司。", prior=m.terms
    guard let orgField=Destination.read(pid),await orgField.insert(org) == .confirmed else {exit(1)}
    let orgEntry=Entry(id:UUID(),date:Date(),raw:org,text:org,ms:0,source:"本机",demo:false,verified:true,appID:id)
    m.latest=orgEntry;m.entries=[orgEntry];m.observeCorrection(orgField,orgEntry)
    try? await Task.sleep(for:.milliseconds(2100))
    guard value().hasSuffix("江城峰设计咨询有限公司。"),m.terms==prior,m.entries.first?.text==org else {print("deletion guard failed");exit(1)}
    try? await Task.sleep(for:.milliseconds(2300))
    guard m.terms.first?.written=="江城深峰设计咨询有限公司", m.terms.first?.heard==String(org.dropLast()) else {print("full name failed");exit(1)}
    m.undoLearning()
    guard m.terms==prior else {exit(1)}
    print("deletion pause, full name correction and undo PASS")
    m.close()
    exit(0)
  }
}
