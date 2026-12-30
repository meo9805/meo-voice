import AVFoundation
import SwiftUI
import WebKit

extension App {
  func verify() async {
    let args = CommandLine.arguments
    guard let i = args.firstIndex(of: "--check"), args.count > i + 1 else { exit(2) }
    let directory = URL(fileURLWithPath: args[i + 1])
    try! FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    func save(_ name: String, _ view: NSView) async {
      studio.push(force: true)
      try? await Task.sleep(for: .milliseconds(480))
      if view === studio.web {
        let img = try! await studio.web.takeSnapshot(configuration: nil)
        let data = NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(
          using: .png, properties: [:])!
        try! data.write(to: directory.appendingPathComponent(name + ".png"))
        let title = try? await studio.web.evaluateJavaScript(
          "document.querySelector('h1')?.textContent")
        check(title as? String == model.page.rawValue, "studio " + name)
        return
      }
      view.layoutSubtreeIfNeeded()
      guard let b = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
        fatalError("capture")
      }
      view.cacheDisplay(in: view.bounds, to: b)
      try! b.representation(using: .png, properties: [:])!.write(
        to: directory.appendingPathComponent(name + ".png"))
    }
    func log(_ s: String) {
      print(s)
      fflush(stdout)
    }
    func check(_ state: Bool, _ label: String) {
      if !state {
        log("FAIL " + label)
        exit(1)
      }
    }
    let m = model
    check(Format.normalize("请用 DepC 和 Jathop 。", m.terms) == "请用 DeepSeek 和 GitHub。", "terms")
    check(!Format.safe("明天上线", for: "明天不要上线", terms: []), "negation")
    check(!Format.safe("预算是 200 元", for: "预算是 20 元", terms: []), "numbers")
    check(!Format.safe("预算 100 元", for:"预算 100 万元",terms:[]),"amount units")
    check(!Format.needsHelp("明天十点见"), "short")
    check(Format.needsHelp("先去北京，不对，改成郑州"), "correction")
    let pairs = Term.suggestions("把金修图发给正州的同事","把精修图发给郑州的同事")
    check(pairs.map(\.heard) == ["金修图","正州"], "multiple corrections")
    check(Format.normalize("正州的金修图",pairs) == "郑州的精修图", "reuse terms")
    check(Term.suggestions("发给他 3 份","发给她 4 份").isEmpty, "no single letter or quantity")
    check(Term.suggestions("进修","精修").isEmpty, "ambiguous term")
    check(!Format.safe("发送四张",for:"发送十张",terms:[]), "spoken quantity")
    check(Format.needsHelp("两张进修重构图") && Format.needsHelp("发给设计师的那一批预览照片都已经准备好了"),"route")
    let normal = "她下个月去进修，进修图书馆学和设计。"
    check(Format.proofread(normal,terms:[]) == normal, "education")
    check(Format.proofread("两张金修图和进修重构图",terms:[]) == "两张精修图和精修重构图", "photo")
    log("语境纠错、短句分流、多词学习、中文数量保护通过")
    check(Format.frequentTerms(["DeepSeek DeepSeek DeepSeek"]).isEmpty,"no single sample bias")
    check(Format.frequentTerms(["DeepSeek 好","用 DeepSeek","打开 DeepSeek"]) == ["DeepSeek"],"vocabulary")
    check(Term.automatic("请去正州开会","请去郑州开会", known:[]).first?.written == "郑州","auto learn")
    check(Term.automatic("下午开会","下午散步",known:[]).isEmpty, "not a rewriting")
    check(Term.automatic("去正州开会","去郑州开会吧",known:[]).isEmpty,"not appended")
    check(Term.automatic("金额是三万","金额是四万",known:[]).isEmpty,"not amount")
    check(Term.automatic("发给正州的陈列管","发给郑州的陈列馆",known:[]).count == 2,"two sound matches")
    let originalName="江城申峰设计咨询有限公司",correctName="江城深峰设计咨询有限公司"
    let companyTerms=Term.automatic(originalName+"。",correctName+"。",known:[])
    check(companyTerms.count==1 && companyTerms.first?.heard==originalName && companyTerms.first?.written==correctName,"scoped company term")
    check(Format.normalize("发给"+originalName+"。",companyTerms)=="发给"+correctName+"。","company in a longer sentence")
    check(Format.normalize("江城申峰会和申峰。",companyTerms)=="江城申峰会和申峰。","no short alias")
    check(Term.automatic("江城第一科技有限公司","江城第二科技有限公司",known:[]).isEmpty,"no company renumbering")
    check(Term.removedOnly("那个，帮我看看多余的话。","帮我看看。") && !Term.removedOnly(originalName,correctName),"remove fillers without learning")
    let incoming=[NoTypeWord(word:"陈列馆",note:"陈列管 / 展示空间"),NoTypeWord(word:"郑州",note:"正州"),NoTypeWord(word:"DeepSeek",note:"Deep Seek"),NoTypeWord(word:"测试一",note:"测试二")]
    let imported=NoTypeWord.additions(incoming,keeping:Term.initial)
    check(imported.count==3 && imported.filter(\.hintOnly).count==2 && Format.normalize("陈列管和正州测试二",imported)=="陈列馆和正州测试二","trusted pairs only")
    check(NoTypeWord.additions(incoming,keeping:Term.initial+imported).isEmpty,"idempotent word import")
    check(NoTypeWord.additions(incoming,keeping:[Term(heard:"陈列管",written:"展馆")]).allSatisfy{$0.heard != "陈列管"},"preserve existing rules")
    check(NoTypeWord.additions(incoming+[NoTypeWord(word:"新馆",note:"陈列管")],keeping:[]).allSatisfy{$0.heard != "陈列管"},"ambiguous notes")
    let mic=MicChoice(uid:"fixed",name:"麦克风"),bt=MicChoice(uid:"bt",name:"耳机")
    check(MicChoice.resolve("",choices:[mic,bt],standard:bt)==bt && MicChoice.resolve("fixed",choices:[mic,bt],standard:bt)==mic && MicChoice.resolve("fixed",choices:[bt],standard:bt)==nil,"microphone routing and disconnect")
    // Simulate an external interface delivering stereo PCM, without opening a device.
    let stereo=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:48000,channels:2,interleaved:true)!
    let input=AVAudioPCMBuffer(pcmFormat:stereo,frameCapacity:4800)!
    input.frameLength=4800
    for i in 0..<9600 {input.int16ChannelData![0][i]=Int16(9000*sin(Double(i/2)/21))}
    var devicePacket:CMSampleBuffer?
    var stamp=CMSampleTimingInfo(duration:CMTime(value:1,timescale:48000),presentationTimeStamp:.zero,decodeTimeStamp:.invalid)
    check(CMSampleBufferCreate(allocator:nil,dataBuffer:nil,dataReady:false,makeDataReadyCallback:nil,refcon:nil,formatDescription:stereo.formatDescription,sampleCount:4800,sampleTimingEntryCount:1,sampleTimingArray:&stamp,sampleSizeEntryCount:0,sampleSizeArray:nil,sampleBufferOut:&devicePacket)==noErr,"device packet")
    check(CMSampleBufferSetDataBufferFromAudioBufferList(devicePacket!,blockBufferAllocator:nil,blockBufferMemoryAllocator:nil,flags:0,bufferList:input.audioBufferList)==noErr,"populate packet")
    let fixedFeed=AudioFeed()
    var signal=false
    fixedFeed.onLevel={signal=$0>0.1}
    fixedFeed.ingest(devicePacket!)
    check(signal,"external stereo device PCM converted")
    fixedFeed.stop()
    var profile = VoiceProfile()
    let codex="com.openai.codex", im="com.tencent.xinWeChat"
    let site=WebScope.key("GitHub.com")
    check(site=="web:github.com" && WebScope.key(url:URL(string:"https://github.com/org?x=1")!)==site &&
      WebScope.key("github.com/path")==nil && WebScope.key("a.github.com") != site &&
      WebScope.key("github.com.evil") != site && WebScope.key("a..com")==nil,"exact site")
    let browser=Model(testing:true)
    browser.mode = .tidy
    browser.appID="com.apple.Safari"
    browser.profile.rules[site!]=AppRule(name:"github.com",style:"技术指令",field:"软件开发",localOnly:true)
    browser.resolveSite(browser.appID,key:site)
    check(browser.sessionStyle == .technical && browser.selectedFields == [.code] && browser.localOnly,"web offline")
    browser.appID="com.apple.Safari"
    browser.resolveSite(browser.appID,key:nil)
    check(browser.localOnly,"unavailable domain fallback")
    browser.profile.rules[site!]?.localOnly=false
    browser.profile.rules["com.apple.Safari"]=AppRule(name:"Safari",localOnly:true)
    browser.resolveSite("com.apple.Safari",key:site)
    check(browser.localOnly,"cannot override parent offline")
    browser.close()
    var voice=Taste()
    for i in 1...3 {
      voice.observe("帮我看一下原图","帮我看下原图")
      check(voice.expressed("帮我看一下代码") == (i==3 ? "帮我看下代码":"帮我看一下代码"),"new wording")
    }
    voice.observe("价格是100元","价格是10元")
    check(voice.count==3 && voice.expressed("他说“看一下原图”")=="他说“看一下原图”","protected wording")
    voice.observe("帮我看下日志","帮我看一下日志")
    check(voice.signals.isEmpty,"reverse vote")
    var legacy=Taste()
    legacy.phrasing=["帮我":0,"看一下":3]
    legacy.migrateLegacy()
    check(legacy.expressed("帮我看一下文档")=="帮我看下文档","legacy migration")
    let learner=Model(testing:true)
    learner.mode = .tidy
    learner.protected=true
    learner.profile.analyze=true
    let seed="麻烦帮我核实设计文稿"
    var entry=Entry(id:UUID(),date:Date(),raw:seed,text:seed,ms:1,source:"本机",demo:false,receipt:"已输入",verified:true,appID:codex)
    let edited="帮我核实设计文稿"
    let plan=Expression(from:"麻烦帮我",to:"帮我",count:2)
    check(learner.analysisPayload(entry,plan,edited)=="麻烦帮我 → 帮我","minimal pair")
    entry.localOnly=true
    check(learner.analysisPayload(entry,plan,edited)==nil,"offline correction")
    entry.localOnly=false
    learner.profile.rules[codex]=AppRule(name:"Codex",localOnly:true)
    check(learner.analysisPayload(entry,plan,edited)==nil,"app offline")
    learner.profile.rules=[:]
    entry.verified=false
    learner.entries=[entry]; learner.learnStyle(0,edited)
    check(learner.profile.tastes.isEmpty && learner.analysisPayload(entry,plan,edited)==nil,"unverified")
    for unsafe in ["张小林 → 王小明","资料部 → 设计部","www.site.com","核对 → 核对一下\n历史全文","收入 → 二十万","账户 → 密码"] {
      check(HabitFilter.validatePayload(unsafe)==nil,"filtered")
    }
    let guards=[("请付给他100元","请付给他200元"),("这次不要提交文稿","这次提交文稿"),("帮我核实文档","帮我核实文档再说"),("回复验证码已发","回复密码已发")]
    for (a,b) in guards {check(HabitFilter.changes(a,b).isEmpty,"sensitive or continued")}
    for subject in ["片头","封面","结尾"] {
      let sample="磨砂柔光效果"+subject
      let row=Entry(id:UUID(),date:Date(),raw:sample,text:sample,ms:12,source:"本机",demo:false,receipt:"已输入",verified:true,appID:codex)
      learner.observeSpeech(row)
      try? await Task.sleep(for:.milliseconds(160))
    }
    let familiar=learner.profile.familiar(codex)
    check(!familiar.isEmpty && learner.profile.familiar(im).isEmpty &&
      familiar.contains(where:{learner.profile.hints(codex,terms:[],frequent:[]).contains($0)}),"speech to hints")
    var novel=Taste()
    for s in ["设计图","拍摄单","原文件"] {
      novel.observe("帮我瞅瞅"+s+"，顺带确认交付要求","帮我掌掌眼"+s+"，顺手核实交付要求")
    }
    check(novel.learned.count==2 && novel.expressed("帮我瞅瞅成片")=="帮我掌掌眼成片","two unseen expressions")
    check(novel.expressed("帮我瞅瞅成片",protecting:["瞅瞅"])=="帮我瞅瞅成片","dictionary priority")
    learner.profile.tastes[codex]=novel
    let data=try! JSONEncoder().encode(learner.profile)
    let roundtrip=try! JSONDecoder().decode(VoiceProfile.self,from:data)
    check(roundtrip.apply("帮我瞅瞅成片",app:codex,style:.technical)=="帮我掌掌眼成片","persisted")
    learner.profile.adapt=false
    check(learner.profile.apply("帮我瞅瞅成片",app:codex,style:.technical)=="帮我瞅瞅成片","pause")
    learner.close()
    log("日常听写积累、非预设表达、多处改写、反向纠正、隐私、词典优先、迁移与持久化通过")
    let mixed=MixedSpeech.normalize("用chat gpt 调用 A P I，把 deep seek 的结果提交到 github，用 MeoStudio。",terms:Term.initial,hints:["MeoStudio"])
    check(mixed=="用 ChatGPT 调用 API，把 DeepSeek 的结果提交到 GitHub，用 MeoStudio。","bilingual "+mixed)
    let code="打开 https://github.com/meo/deepseek?ref=ios 和 api@demo.net，保留 my_api 和 "+String(Unicode.Scalar(96))+"codex"+String(Unicode.Scalar(96))
    check(MixedSpeech.normalize(code,terms:Term.initial,hints:[])==code &&
      !Format.safe("打开 https://a.com/API",for:"打开 https://a.com/api",terms:[]),"identifiers")
    log("站点精确匹配、离线继承、表达偏好、中英缩写、网址保护通过")
    check(profile.style(codex,base:.natural) == .technical && profile.style(im,base:.natural) == .chat,"app styles")
    profile.rules[codex]=AppRule(name:"Codex",style:"商务沟通",field:"摄影修图",localOnly:true)
    check(profile.style(codex,base:.natural) == .business && profile.domains(codex)==[.photo],"app priority")
    let privacy = Model(testing:true)
    privacy.profile=profile
    privacy.appID=codex
    privacy.mode = .tidy
    privacy.process("请调整暴光补偿，保留原始文件。")
    check(privacy.latest?.text.contains("曝光补偿") == true && privacy.latest?.cloudMS == nil &&
          privacy.latest?.source=="本机" && privacy.latest?.style=="商务沟通","private app")
    let sample = "明天上午开会。"
    for n in 1...3 {
      let r=Entry(id:UUID(),date:Date(),raw:sample,text:sample,ms:20,source:"本机",demo:false,verified:true,appID:codex)
      privacy.entries = [r]
      privacy.learnStyle(0,"明天上午开会")
      privacy.learnStyle(0,"明天上午开会")
      check(privacy.profile.tastes[codex]?.count == n,"distinct corrections")
      check(privacy.profile.apply(sample,app:codex,style:.business).hasSuffix("。") == (n<3),"style threshold")
    }
    check(privacy.profile.apply(sample,app:im,style:.natural) == sample,"isolated preferences")
    privacy.close()
    profile.fields = [.code,.media]
    profile.jargon = ["meoStudio","GitHub"]
    let hints=profile.hints(im,terms:Term.initial,frequent:["交付清单"])
    check(hints.contains("meoStudio") && hints.contains("口播") && hints.filter{$0=="GitHub"}.count==1,"industry words")
    let source = String(repeating:"摄影师已核对原片，金额是 108 元，不要删除底片。",count:26)
    let pieces=Passage.pieces(source)
    var edits=pieces
    edits[0]=edits[0].replacingOccurrences(of:"已核对",with:"已经核对")
    edits[1]=edits[1].replacingOccurrences(of:"108",with:"80")
    edits[2]=""
    let fallback=Reply(id:UUID(),content:"",finished:true,error:nil,fragments:edits).checked(source,terms:[])
    check(pieces.joined()==source && fallback.rejected==2 && fallback.text==edits[0]+pieces.dropFirst().joined(),"partial fallback")
    check(profile.apply(source,app:im,style:.chat).contains("\n\n"),"paragraphs")
    log("app isolation, style learning, industry hints and individual fallback PASS")
    check(m.shortcut == .grave && m.gesture == .toggle, "key default")
    check(Destination.join("world", before: "a", after: nil) == " world", "join latin")
    check(Destination.join("，继续。", before: "，", after: "后") == "继续", "join punctuation")
    check(Destination.join("明天。", before: nil, after: nil) == "明天。", "join end")
    m.conflict = true
    m.configureActions()
    check(m.replayKey == "⌃⌥⌘V", "coexist with noType")
    m.conflict = false
    m.configureActions()
    let k = KeyListener()
    var calls = [Bool]()
    k.changed = { calls.append($0) }
    check(k.accept(.keyDown, 50, []), "dot")
    check(k.accept(.keyDown, 50, [], repeatKey: true), "repeat")
    check(k.accept(.keyUp, 50, []) && calls == [true, false], "release")
    check(
      !k.accept(.keyDown, 50, .maskShift) && !k.accept(.keyDown, 50, .maskCommand),
      "tilde and switch windows")
    k.shortcut = .ctrl
    _ = k.accept(.flagsChanged, 59, .maskControl)
    check(!k.accept(.keyDown, 8, .maskControl), "copy")
    _ = k.accept(.flagsChanged, 59, [])
    check(calls.count == 2, "no Ctrl chord leakage")
    _ = k.accept(.flagsChanged, 59, .maskControl)
    _ = k.accept(.flagsChanged, 59, [])
    check(calls.count == 4, "Ctrl tap")
    var recorded: Shortcut?
    k.recording = { key, _ in recorded = key }
    _ = k.accept(.keyDown, 2, [.maskAlternate, .maskControl])
    check(recorded?.label == "⌃⌥D" && calls.count == 4, "capture")
    k.recording = nil
    k.shortcut = recorded!
    _ = k.accept(.keyUp, 2, [])
    check(k.accept(.keyDown, 2, [.maskAlternate, .maskControl]), "recorded shortcut")
    _ = k.accept(.keyUp, 2, [])
    check(calls.count == 6, "chord")
    var actions = [VoiceAction]()
    k.invoke = { actions.append($0) }
    for action in VoiceAction.allCases {
      let key = VoiceAction.defaults[action.rawValue]!
      let mask = CGEventFlags(rawValue: key.mask)
      check(k.accept(.keyDown, key.code, mask), "secondary down")
      _ = k.accept(.keyDown, key.code, mask, repeatKey: true)
      _ = k.accept(.keyUp, key.code, mask)
    }
    check(actions == VoiceAction.allCases && calls.count == 6, "secondary shortcuts once")
    k.paused = true
    check(!k.accept(.keyDown, 9, [.maskControl, .maskCommand]), "pause secondary")
    check(Destination.Receipt.unconfirmed.message != "已输入", "no false success")
    m.phrases = [Term(heard: "回复收到", written: "收到。")]
    check(m.expansion("回复 收到。") == "收到。" && m.expansion("请回复收到。") == nil, "whole phrase")
    m.phrases = []
    check(
      !Speaker.accepts([], strict: false) && !Speaker.accepts([0.9, 0.41], strict: false),
      "speaker uncertainty")
    let simulated: [String: Any] = [
      "model": "campplus_sv_zh_en", "dim": 192, "embedding": [Float](repeating: 0.1, count: 192),
    ]
    let valid = try! NoTypePrint.decode(JSONSerialization.data(withJSONObject: simulated))
    check(valid.count == 192 && (try? NoTypePrint.decode(Data("{}".utf8))) == nil, "voice import")
    log("快捷键、组合键、整句口令、声纹导入与拒绝和文字处理保护通过")
    await m.inspect()
    check(m.ready, "missing system assets")
    window.appearance = NSAppearance(named: .aqua)
    if args.contains("--film") {
      window.center()
      window.ignoresMouseEvents = true
      window.orderFrontRegardless()
    } else {
      window.setFrameOrigin(NSPoint(x: -8000, y: 120))
      window.orderBack(nil)
    }
    for _ in 0..<60 where !studio.connected { try? await Task.sleep(for: .milliseconds(100)) }
    check(studio.connected, "UI bridge")
    studio.theme = "浅色"
    await save("welcome", window.contentView!)
    m.microphone = true
    m.access = true
    m.connected = true
    await save("ready", window.contentView!)
    m.trial(true)
    check(m.trialArmed && m.keys.active, "arm sample")
    await save("armed", window.contentView!)
    m.cancel()
    check(!m.trialArmed && !m.keys.active, "disarm sample")
    if args.contains("--film") {
      studio.theme = "深色"
      studio.push(force: true)
      try? await Task.sleep(for: .milliseconds(600))
      let start = clockTime()
      let conf = WKSnapshotConfiguration()
      conf.snapshotWidth = NSNumber(value: 630)
      var frame = 0
      var begun = false
      var voice = false
      var changed = false
      var settings = false
      studio.theme = "深色"
      m.hasVoice = true
      while clockTime() - start < 8.2 {
        let elapsed = clockTime() - start
        if !begun && elapsed > 0.65 {
          begun = true
          m.start(
            manual: true, demoURL: Bundle.main.url(forResource: "sample", withExtension: "wav")!,
            playSound: false)
        }
        if !voice && elapsed > 4.9 {
          voice = true
          m.page = .voice
          m.protected = true
        }
        if !changed && elapsed > 5.9 {
          changed = true
          m.strict = true
        }
        if !settings && elapsed > 7.0 {
          settings = true
          m.page = .settings
        }
        let img = try! await studio.web.takeSnapshot(configuration: conf)
        autoreleasepool {
          let data = NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(
            using: .jpeg, properties: [.compressionFactor: 0.93])!
          try! data.write(
            to: directory.appendingPathComponent(String(format: "frame-%04d.jpg", frame)))
        }
        frame += 1
        let delay = Double(frame) / 20 - (clockTime() - start)
        if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
      }
      log("film frames " + String(frame))
      m.close()
      exit(0)
    }
    let long = String(repeating: "在当前窗口试试一段长句，确认中英文 DeepSeek 和标点正常换行。", count: 6)
    m.preview = long
    m.levels = (0..<35).map { abs(sin(Double($0) * 1.31)) * 0.91 }
    m.phase = .recording
    await save("listening", window.contentView!)
    await save("hud", hud.contentView!)
    m.phase = .idle
    let cases = [("1", "新版"), ("3", "1050"), ("4", "不要"), ("5", "GitHub"),("6","API"),("7","ChatGPT")]
    for (n, token) in cases {
      let file = directory.appendingPathComponent(n + ".wav")
      guard FileManager.default.fileExists(atPath: file.path) else { continue }
      let feed = AudioFeed()
      let speech = Decoder("zh_CN")
      try! await speech.prepare()
      let t0 = clockTime()
      let writer = Task {
        try await Samples.play(file, into: feed)
        return clockTime()
      }
      var interim = false
      let result = try! await speech.decode(feed, words: profile.hints(codex,terms:m.terms,frequent:[])) { _ in
        interim = true
      }
      let end = try! await writer.value
      let final = MixedSpeech.normalize(result,terms:m.terms,hints:profile.jargon)
      if ["5","6","7"].contains(n) {log("mixed raw "+result)}
      log(
        "case \(n) latency \(Int((clockTime()-end)*1000)) ms duration \(Int((end-t0)*1000)) ms \(final)"
      )
      check(interim && final.contains(token), "recognition " + n)
      let row = Entry(
        id: UUID(), date: Date(), raw: result, text: final, ms: Int((clockTime() - end) * 1000),
        source: "本机", demo: false)
      m.entries.insert(row, at: 0)
      m.latest = row
      m.phase = .complete
      m.preview = final
      m.message = "可复制到其他应用"
    }
    let example = Entry(id:UUID(), date:Date(),raw:"这两张金修图请发给设计师",text:"这两张精修图请发给设计师。",ms:932,
      source:"智能整理", demo:false, local:"这两张精修图请发给设计师", candidate:"这两张精修图请发给设计师。",reason:"已采用",cloudMS:740,receipt:"仅预览")
    m.entries.insert(example, at:0)
    m.latest = example
    m.preview = example.text
    await save("result", studio.web)
    for p in [Page.history, .learning, .words, .phrases, .voice, .settings] {
      m.page = p
      await save(p.rawValue, studio.web)
    }
    m.page = .personalize
    await save("personalize",studio.web)
    m.page = .settings
    studio.theme = "深色"
    window.appearance = NSAppearance(named: .darkAqua)
    await save("dark-settings", window.contentView!)
    window.setContentSize(NSSize(width: 884, height: 640))
    m.page = .voice
    m.hasVoice = true
    m.protected = true
    await save("dark-voice", window.contentView!)
    m.page = .home
    await save("dark", window.contentView!)
    if args.contains("--online") {
      let sample = "我们明天去北京，不对，改去郑州。"
      let start = clockTime()
      let reply: Reply = await withCheckedContinuation { cont in
        m.cloud.start(sample, .tidy) { r in if r.finished { cont.resume(returning: r) } }
      }
      log("DeepSeek \(Int((clockTime()-start)*1000)) ms " + (reply.error ?? reply.content))
      check(
        reply.error == nil && reply.content.contains("郑州") && !reply.content.contains("北京")
          && Format.safe(reply.content, for: sample, terms: m.terms), "cloud correction")
    }
    if args.contains("--proof") {
      let test = Model(testing:true)
      test.mode = .tidy
      for (sample, expected) in [
        ("摄影师说这三张金修图已经做好了，请把进修重构图也发给设计师。", "精修"),
        ("摄影师下周去学校进修，课程已经安排好了。", "进修"),
        ("会议记要整理好以后，请发给小组。", "纪要"),
        ("请让设计师把这两张照片的暴光调低一点。", "曝光")
      ] {
        let t = clockTime()
        test.process(sample)
        for _ in 0..<150 where test.phase == .polishing { try? await Task.sleep(for:.milliseconds(40)) }
        let row = test.entries.first
        log("proof \(Int((clockTime()-t)*1000)) ms \(row?.reason ?? "-") \(row?.text ?? "-")")
        check(row?.raw == sample && row?.candidate != nil && row?.source == "智能整理" &&
          row?.text.contains(expected) == true && row?.cloudMS != nil, "proof " + expected)
      }
      test.close()
    }
    if args.contains("--habits") {
      let body="麻烦帮我 → 帮我"
      let req=try! DeepSeek.request(body,.habit,key:"dummy")
      let sent=try! JSONSerialization.jsonObject(with:req.httpBody!) as! [String:Any]
      let messages=sent["messages"] as! [[String:String]]
      check(messages.count==2 && messages.last?["content"]==body && !messages.description.contains("Codex"),"wire")
      let proof=Model(testing:true)
      proof.mode = .tidy
      proof.profile.analyze=true
      proof.stageAnalysis=true
      entry.verified=true
      proof.entries=[entry]
      proof.learnStyle(0,edited)
      for _ in 0..<100 where proof.profile.tastes[codex]?.learned.first?.tone==nil {
        try? await Task.sleep(for:.milliseconds(50))
      }
      let label=proof.profile.tastes[codex]?.learned.first?.tone
      check(label != nil,"background classification")
      log("去敏短语对后台归纳通过 "+(label?.rawValue ?? "-"))
      var style=Taste()
      style.expressions=[
        Expression(from:"麻烦帮我",to:"帮我",tone:.concise),
        Expression(from:"帮忙看一下",to:"看下",tone:.concise),
        Expression(from:"核对一下",to:"核对",tone:.concise)]
      proof.profile.tastes[codex]=style
      let unseen="设计稿完成后请给出意见。"
      let request=try! DeepSeek.request(unseen,.technical,key:"dummy",tone:proof.profile.preference(codex))
      let encoded=String(decoding:request.httpBody!,as:UTF8.self)
      check(encoded.contains(Tone.concise.instruction) && !encoded.contains("麻烦帮我") &&
        !encoded.contains(codex) && proof.profile.preference(im)==nil,"new prompt scope")
      proof.forget(codex,id:style.learned[0].id)
      check(proof.profile.preference(codex)==nil,"retract inferred tone")
      log("不同修改归纳为新句校对偏好、应用隔离、逐项忘记通过")
      proof.close()
    }
    if args.contains("--paragraphs") {
      let sample = (1...14).map { "第\($0)组照片已经完成校对，预算是 \(100+$0) 元，请保留原片，不要提前发布。" }.joined()
      let t = clockTime()
      let reply:Reply = await withCheckedContinuation { cont in
        m.cloud.start(sample,.technical,fields:[.photo]) { r in
          if r.finished { cont.resume(returning:r) }
          else { log("progress " + r.content) }
        }
      }
      let verified=reply.checked(sample,terms:m.terms)
      log("paragraphs \(verified.total) rejected \(verified.rejected) input \(sample.count) output \(verified.text.count) elapsed \(Int((clockTime()-t)*1000)) ms")
      check(verified.total>1 && verified.rejected<verified.total && (1...14).allSatisfy {verified.text.contains("\(100+$0)")},"long cloud proof")
    }
    if args.contains("--voice-actions") {
      for (target, question, expected) in [
        (Target.english, "明天下午开会。", "tomorrow"), (.ask, "只用阿拉伯数字回答，二加三等于几？", "5"),
      ] {
        let reply: Reply = await withCheckedContinuation { cont in
          m.cloud.start(question, target) { r in if r.finished { cont.resume(returning: r) } }
        }
        check(reply.error == nil && reply.content.lowercased().contains(expected), target.rawValue)
        log(target.rawValue + " PASS")
      }
    }
    m.close()
    log("PASS")
    exit(0)
  }
}
