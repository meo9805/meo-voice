import AVFoundation
import AppKit
import Carbon.HIToolbox
import Speech
import SwiftUI

enum Page: String, CaseIterable {
  case home = "听写"
  case history = "最近记录"
  case words = "个人词典"
  case phrases = "快捷短语"
  case voice = "我的声纹"
  case settings = "设置"
  case personalize = "文风与行业"
  case learning = "学习记录"
  var icon: String {
    switch self {
    case .home: return "waveform"
    case .history: return "clock"
    case .words: return "character.book.closed"
    case .phrases: return "text.badge.plus"
    case .voice: return "waveform.badge.mic"
    case .settings: return "slider.horizontal.3"
    case .personalize: return "textformat"
    case .learning: return "leaf"
    }
  }
}
enum Phase { case idle, recording, finishing, polishing, complete, failure }
enum Mode: String, CaseIterable {
  case smart = "智能整理"
  case offline = "本机听写"
  case tidy = "每句整理"
}
struct Entry: Identifiable, Codable {
  let id: UUID
  let date: Date
  let raw: String
  var text: String
  let ms: Int
  let source: String
  let demo: Bool
  var local: String?
  var candidate: String?
  var reason: String?
  var cloudMS: Int?
  var receipt: String?
  var originalOutput: String?
  var verified: Bool?
  var app: String?
  var appID: String?
  var browserID:String?
  var style: String?
  var seconds: Int?
  var parts: Int?
  var localOnly: Bool?
  var learnedStyle: Bool?
  var timing: [String:Int]?
}
@MainActor final class Model: ObservableObject {
  @Published var profile = VoiceProfile() {
    didSet {
      if !testing { prefs.set(try? JSONEncoder().encode(profile),forKey:"voiceProfile15") }
    }
  }
  @Published var appID = ""
  @Published var batchProgress = ""
  @Published var secondsLeft = 900
  private var interrupted = ""
  private var elapsedSpeech = 0
  private var pieceCount = 1
  private var finalized = ""
  var sessionStyle: Writing { profile.style(appID,base:writing) }
  private var browserID:String?
  private var unknownSite=false
  var localOnly:Bool {
    mode == .offline || profile.rules[appID]?.localOnly == true ||
      profile.rules[browserID ?? ""]?.localOnly == true || unknownSite
  }
  func resolveSite(_ browser:String, key:String?) {
    browserID=browser
    unknownSite=key == nil && profile.rules.contains{$0.key.hasPrefix("web:") && $0.value.localOnly}
    if let key,let rule=profile.rules[key] {
      appID=key
      destinationName=rule.name
    }
  }
  var selectedFields:[Field] { profile.domains(appID) }
  var appOptions:[String:String] {
    var names = VoiceProfile.suggested
    for (key,taste) in profile.tastes where names[key]==nil { names[key]=taste.appName ?? key }
    names["local.meo.voice"] = "meo 内听写"
    for (id,rule) in profile.rules { names[id]=rule.name }
    for entry in entries.reversed() {
      if let id = entry.appID, !id.hasPrefix("web:"),let name=entry.app, !name.isEmpty, !id.isEmpty { names[id]=name }
    }
    return names
  }
  private let analyst=Engine()
  private var listeningCounts=[String:[String:Int]]()
  private var spokenTask:Task<Void,Never>?
  func stopAnalysis() { analyst.cancel();analyst.stop() }
  func stopAdapting() {
    analyst.cancel()
    analyst.stop()
    spokenTask?.cancel()
    listeningCounts.removeAll()
    correctionTask?.cancel()
  }
  func forget(_ key:String, id:UUID?=nil) {
    analyst.cancel()
    spokenTask?.cancel()
    correctionTask?.cancel()
    if let id {
      guard var taste=profile.tastes[key],let pair=taste.learned.first(where:{$0.id==id}) else {return}
      taste.expressions=taste.learned.filter{$0.id != id}
      if pair.spoken { listeningCounts[key]?[pair.to]=nil }
      profile.tastes[key]=taste
    } else {
      listeningCounts[key]=nil
      profile.tastes.removeValue(forKey:key)
    }
  }
  func observeSpeech(_ row:Entry) {
    guard profile.adapt, row.verified==true, !row.demo, let key=row.appID, !key.isEmpty,
      row.receipt==Destination.Receipt.confirmed.message, ["本机","智能整理","保留原文"].contains(row.source)
    else {return}
    let text=row.local ?? row.raw
    var prior=listeningCounts[key] ?? [:]
    for word in profile.tastes[key]?.learned ?? [] where word.spoken {prior[word.to]=max(3,prior[word.to] ?? 0)}
    let previous=prior
    spokenTask=Task { [weak self] in
      let (words,repeated)=await Task.detached(priority:.utility) {
        let words=HabitFilter.recurring(text)
        let repeated=words.filter{(previous[$0] ?? 0)>=2 && HabitFilter.candidate($0)}
          .sorted{$0.count != $1.count ? $0.count>$1.count : $0<$1}
        return (words,repeated)
      }.value
      guard !Task.isCancelled,let self,self.profile.adapt,self.protected else {return}
      var counts=self.listeningCounts[key] ?? [:]
      if counts.count>1200 {counts=counts.filter{$0.value>=2}}
      if counts.count>1200 {counts=[:]}
      for word in words {counts[word,default:0]+=1}
      self.listeningCounts[key]=counts
      var taste=self.profile.tastes[key] ?? Taste()
      var list=taste.learned
      var added=[String]()
      for word in repeated where !added.contains(where:{$0.contains(word)}) {
        if let i=list.firstIndex(where:{$0.spoken && $0.to==word}) {
          var p=list.remove(at:i)
          p.count=min(9999,p.count+1)
          list.insert(p,at:0)
        } else {
          list.insert(Expression(from:"",to:word,count:3),at:0)
        }
        added.append(word)
        if added.count==3 {break}
      }
      guard !added.isEmpty else {return}
      taste.appName=row.app ?? taste.appName
      var n=0
      taste.expressions=list.filter{if $0.spoken {n+=1;return n<=32}; return true}
      self.profile.tastes[key]=taste
    }
  }
  func analysisPayload(_ row:Entry, _ pair:Expression, _ edited:String)->String? {
    guard profile.adapt,profile.semantic,mode != .offline,row.localOnly != true,
      row.verified==true,!row.demo,let key=row.appID,
      profile.rules[key]?.localOnly != true,profile.rules[row.browserID ?? ""]?.localOnly != true,
      pair.count>=1,pair.tone==nil, !pair.accepted, !pair.spoken,
      HabitFilter.changes(row.text,edited).contains(where:{$0.from==pair.from && $0.to==pair.to}),
      !HabitFilter.sensitive(row.raw+row.text+edited),
      !HabitFilter.has(row.text+edited,#"[a-zA-Z0-9]"#),
      !(profile.jargon+terms.map(\.written)).contains(where:{!$0.isEmpty && (pair.from.contains($0)||pair.to.contains($0))})
      else {return nil}
    for (text,token) in [(row.text,pair.from),(edited,pair.to)] {
      let clauses=text.components(separatedBy:CharacterSet.punctuationCharacters.union(.newlines))
      guard clauses.contains(where:{$0.contains(token) && $0.filter(\.isLetter).count>=token.count+3}) else {return nil}
    }
    return HabitFilter.outgoing(pair)
  }
  func learnStyle(_ index:Int, _ edited:String) {
    let row=entries[index]
    guard profile.adapt, !row.demo, row.verified == true, row.learnedStyle != true,
      !(row.appID?.hasPrefix("web:") == true && profile.rules[row.appID ?? ""] == nil),
      ["本机","智能整理","保留原文"].contains(row.source), let key=row.appID, !key.isEmpty else { return }
    var taste=profile.tastes[key] ?? Taste()
    let before=taste.count
    if !Term.automatic(row.text,edited,known:terms).isEmpty {return}
    taste.observe(row.text,edited)
    guard before != taste.count else {return}
    taste.appName=row.app ?? taste.appName
    profile.tastes[key]=taste
    entries[index].learnedStyle=true
    guard !testing || (CommandLine.arguments.contains("--check") && CommandLine.arguments.contains("--habits") && stageAnalysis),
      let pair=taste.learned.first, row.text.contains(pair.from),edited.contains(pair.to),
      !edited.contains(pair.from) || pair.to.contains(pair.from),
      let payload=analysisPayload(row,pair,edited) else {return}
    analyst.start(payload,.habit) { [weak self] result in
      guard result.finished,let self else {return}
      self.analyst.stop()
      guard result.error==nil, self.profile.semantic,self.profile.adapt,
        let tone=Tone(rawValue:result.content.trimmingCharacters(in:.whitespacesAndNewlines)),
        var latest=self.profile.tastes[key],var list=latest.expressions,
        let i=list.firstIndex(where:{$0.id==pair.id && $0.count>=pair.count && !$0.accepted}) else {return}
      list[i].tone=tone
      latest.expressions=list
      self.profile.tastes[key]=latest
    }
  }
  var stageAnalysis=false
  @Published var page: Page = .home
  @Published var trialArmed = false
  @Published var destinationName = ""
  @Published var inputDevice = ""
  @Published var micOptions=[MicChoice]()
  @Published var micUID=""
  @Published var micName=""
  private var micStartedAt=0.0
  private var timing=[String:Int]()
  private var writeStartedAt=0.0
  func chooseInput(_ uid:String) {
    guard !testing,!active,!enrolling,uid.isEmpty || micOptions.contains(where:{$0.uid == uid}) else{return}
    micUID=uid
    micName=micOptions.first{$0.uid==uid}?.name ?? ""
    prefs.set(micUID,forKey:"inputUID")
    prefs.set(micName,forKey:"inputName")
    permissions()
  }
  @Published var conflict = false
  @Published var heardSound = false
  private var expiry: Task<Void, Never>?
  var replayKey: String { keys.actions[VoiceAction.paste.rawValue]?.label ?? "" }
  func configureActions() {
    var activeKeys = actions.filter { $0.value != shortcut }
    let name = VoiceAction.paste.rawValue
    if conflict && activeKeys[name] == VoiceAction.defaults[name] {
      let alternate = Shortcut(
        code: 9, mask: CGEventFlags([.maskCommand, .maskControl, .maskAlternate]).rawValue)
      activeKeys[name] =
        (alternate == shortcut || activeKeys.values.contains(alternate)) ? nil : alternate
    }
    keys.actions = activeKeys
  }
  func trial(_ arm: Bool) {
    expiry?.cancel()
    trialArmed = false
    if !active { keys.active = false }
    guard arm, connected, !paused, !active, ready, lang == "zh_CN", !capturing, !enrolling else {
      return
    }
    delayedHide?.cancel()
    phase = .idle
    message = ""
    preview = ""
    trialArmed = true
    keys.active = true
    expiry = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(30)) } catch { return }
      self?.trial(false)
      self?.notify("试写已超时，听写键已恢复")
    }
  }
  @Published var phase: Phase = .idle
  @Published var preview = ""
  @Published var message = ""
  @Published var hint = ""
  @Published var access = false
  @Published var microphone = false
  @Published var connected = false
  @Published var ready = false
  @Published var downloading = false
  @Published var handsFree = false
  @Published var demo = false
  @Published var levels = [Double](repeating: 0, count: 35)
  @Published var entries: [Entry] = [] {
    didSet { refreshVocabulary() }
  }
  @Published var vocabulary = [String]()
  private var vocabularyTask: Task<Void,Never>?
  private func refreshVocabulary() {
    vocabularyTask?.cancel()
    guard autoLearn, protected else { vocabulary = []; return }
    let lines = entries.prefix(24).filter {
      $0.verified == true && ["本机","智能整理","保留原文"].contains($0.source)
    }.map { String($0.text.prefix(240)) }
    guard lines.count >= 3 else { vocabulary = []; return }
    vocabularyTask = Task { [weak self] in
      let words = await Task.detached(priority:.utility) { Format.frequentTerms(lines) }.value
      guard !Task.isCancelled else { return }
      self?.vocabulary = words
    }
  }
  @Published var terms: [Term] = [] {
    didSet {
      if !testing { prefs.set(try? JSONEncoder().encode(terms), forKey: "rules") }
      warm = nil
    }
  }
  @Published var mode: Mode = .smart {
    didSet {
        if !testing && mode != .offline && !Vault.available {
          mode = .offline
          notify("请先在设置的「文字处理」中添加密钥")
        }
      if !testing { prefs.set(mode.rawValue, forKey: "mode") }
      if mode == .offline {
        analyst.cancel()
        analyst.stop()
        cloud.cancel()
        cloud.stop()
      }
    }
  }
  @Published var actions = VoiceAction.defaults {
    didSet {
      configureActions()
      if !testing { prefs.set(try? JSONEncoder().encode(actions), forKey: "voiceActions") }
    }
  }
  @Published var capturingAction: VoiceAction?
  @Published var purpose: VoiceAction?
  @Published var translation = Target.english {
    didSet { if !testing { prefs.set(translation.rawValue, forKey: "translation") } }
  }
  @Published var writingNow = false
  @Published var needsReview = false
  private var delivery: Task<Void, Never>?
  @Published var shortcut = Shortcut.grave { didSet { configureShortcut() } }
  @Published var gesture = GestureMode.toggle { didSet { configureShortcut() } }
  @Published var capturing = false
  @Published var paused = false {
    didSet {
      if paused && trialArmed { trial(false) }
      keys.paused = paused
    }
  }
  @Published var protected = false {
    didSet {
      if !protected {stopAdapting()}
      if !testing {
        prefs.set(protected, forKey: "guard")
        refreshVocabulary()
        if protected { Task { await Speaker.shared.warmUp() } }
      }
    }
  }
  @Published var strict = false { didSet { if !testing { prefs.set(strict, forKey: "strict") } } }
  @Published var writing = Writing.natural {
    didSet { if !testing { prefs.set(writing.rawValue, forKey: "style") } }
  }
  @Published var chime = false { didSet { if !testing { prefs.set(chime, forKey: "sound") } } }
  @Published var liveCaption = true {
    didSet { if !testing { prefs.set(liveCaption, forKey: "caption") } }
  }
  @Published var phrases = [Term]() {
    didSet { if !testing { prefs.set(try? JSONEncoder().encode(phrases), forKey: "phrases") } }
  }
  @Published var enrolling = false
  @Published var checkingVoice = false
  @Published var autoLearn = false {
    didSet {
      if !autoLearn { correctionTask?.cancel() }
      refreshVocabulary()
      if !testing { prefs.set(autoLearn,forKey:"autoLearn") }
    }
  }
  @Published var learnedBatch = [Term]()
  private var correctionTask: Task<Void,Never>?
  private var verified = false
  @Published var hasVoice = false
  @Published var progress = 0.0
  @Published var voiceHint = "" { didSet { if !voiceHint.isEmpty { notify(voiceHint) } } }
  @Published var installing = false
  @Published var modelReady = FileManager.default.fileExists(atPath: Speaker.model.path)
  var enrollment: Task<Void, Never>?
  var enrollmentFeed: AudioFeed?
  @Published var lang = "zh_CN" {
    didSet {
      if !testing { prefs.set(lang, forKey: "lang") }
      ready = false
      warm = nil
      Task { await inspect() }
    }
  }
  @Published var remember = false {
    didSet {
      if !testing {
        prefs.set(remember, forKey: "remember")
        saveHistory()
      }
    }
  }
  @Published var runningSince = Date()
  @Published var latest: Entry?
  let prefs = UserDefaults.standard
  let testing: Bool
  let keys = KeyListener()
  let cloud = Engine()
  var openWindow: (() -> Void)?
  var presentHUD: (() -> Void)?
  var dismissHUD: (() -> Void)?
  var active: Bool { phase == .recording || phase == .finishing || phase == .polishing }
  var keyName: String { shortcut.label }
  var title: String {
    switch phase {
    case .idle: return "准备听写"
    case .recording: return demo ? "正在识别示例" : (handsFree ? "免提听写中" : "正在听")
    case .finishing: return writingNow ? "正在写入" : (protected && !demo ? "正在核验声纹" : "正在收尾")
    case .polishing: if !batchProgress.isEmpty { return "正在校对 " + batchProgress }; return purpose == .ask ? "正在回答" : (purpose == .translate ? "正在翻译" : "正在整理")
    case .complete: return "听写完成"
    case .failure: return "需要留意"
    }
  }
  let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[
    0
  ].appendingPathComponent(
    Bundle.main.bundleIdentifier == "local.meo.voice" ? "MeoVoice" : "MeoVoiceCommunity")
  private var warm: Decoder?
  private var decoder: Decoder?
  private var feed: AudioFeed?
  private var work: Task<Void, Never>?
  private var timeout: Task<Void, Never>?
  private var delayedHide: Task<Void, Never>?
  private var toast: Task<Void, Never>?
  private var target: Destination?
  private var currentId = UUID()
  private var released = 0.0
  private var pressTime: Double?
  private var player: AVAudioPlayer?
  private var sample: Task<Void, Never>?
  private var front = false
  private var lastAudio = 0.0
  private var latestLocal = ""
  private var latestRaw = ""
  private var decision = ""
  private var polishCandidate: String?
  private var requestedAt: Double?
  private var cloudMS: Int?
  init(testing: Bool = false) {
    self.testing = testing
    if !testing, let stored=prefs.data(forKey:"voiceProfile15"),
       var saved=try? JSONDecoder().decode(VoiceProfile.self,from:stored) {
      for key in Array(saved.tastes.keys) {saved.tastes[key]?.migrateLegacy()}
      profile=saved
    }
    if !testing {
      if let data = prefs.data(forKey: "rules"),
        let list = try? JSONDecoder().decode([Term].self, from: data)
      {
        terms = list
      } else {
        terms = Term.initial
      }
      micUID=prefs.string(forKey:"inputUID") ?? ""
      micName=prefs.string(forKey:"inputName") ?? ""
      mode = Mode(rawValue: prefs.string(forKey: "mode") ?? "") ?? .smart
        if !Vault.available { mode = .offline }
      if let data = prefs.data(forKey: "shortcut"),
        let key = try? JSONDecoder().decode(Shortcut.self, from: data), key.valid
      {
        shortcut = key
      }
      gesture = GestureMode(rawValue: prefs.string(forKey: "gesture") ?? "") ?? .toggle
      if let data = prefs.data(forKey: "voiceActions"),
        let saved = try? JSONDecoder().decode([String: Shortcut].self, from: data)
      {
        actions = saved
      }
      if let t = Target(rawValue: prefs.string(forKey: "translation") ?? ""), t.language != nil {
        translation = t
      }
      autoLearn = prefs.bool(forKey:"autoLearn")
      hasVoice = VoiceVault.exists
      protected = prefs.bool(forKey: "guard")
      strict = prefs.bool(forKey: "strict")
      if protected { Task { await Speaker.shared.warmUp() } }
      writing = Writing(rawValue: prefs.string(forKey: "style") ?? "") ?? .natural
      chime = prefs.bool(forKey: "sound")
      liveCaption = prefs.object(forKey: "caption") as? Bool ?? true
      if let data = prefs.data(forKey: "phrases"),
        let list = try? JSONDecoder().decode([Term].self, from: data)
      {
        phrases = list
      }
      lang = prefs.string(forKey: "lang") ?? "zh_CN"
      // Initial hydration must never run the setting's save/delete observer.
      _remember = Published(initialValue:prefs.bool(forKey:"remember"))
      if remember,
        let data = try? Data(contentsOf: directory.appendingPathComponent("Recent.json")),
        let rows = try? JSONDecoder().decode([Entry].self, from: data)
      {
        entries = Array(rows.prefix(50))
      }
    } else {
      terms = Term.initial
    }
    keys.shortcut = shortcut
    keys.mode = gesture
    configureActions()
    keys.invoke = { [weak self] action in DispatchQueue.main.async { self?.perform(action) } }
    keys.changed = { [weak self] pressed in DispatchQueue.main.async { self?.handle(pressed) } }
    keys.escape = { [weak self] in DispatchQueue.main.async { self?.cancel() } }
  }
  func notify(_ text: String) {
    hint = text
    toast?.cancel()
    toast = Task {
      try? await Task.sleep(for: .seconds(2.4))
      if !Task.isCancelled { hint = "" }
    }
  }
  func permissions() {
    if testing { return }
    let noType = !NSRunningApplication.runningApplications(
      withBundleIdentifier: "local.clay.shuoxie"
    ).isEmpty
    if conflict != noType {
      conflict = noType
      configureActions()
    }
    let mic = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    let choices = mic ? MicChoice.available() : []
    if choices != micOptions {micOptions=choices}
    let device = mic ? (MicChoice.resolve(micUID,choices:choices,standard:MicChoice.standard)?.name ?? "未检测到输入设备") : ""
    if inputDevice != device { inputDevice = device }
    let ax = AXIsProcessTrusted()
    if mic != microphone { microphone = mic }
    if ax != access { access = ax }
    if ax { keys.install() } else if keys.listening { keys.remove() }
    if connected != keys.listening { connected = keys.listening }
    if !connected && trialArmed { trial(false) }
    if prefs.bool(forKey: "accessReady") != connected {
      prefs.set(connected, forKey: "accessReady")
    }
    if prefs.bool(forKey: "micReady") != microphone { prefs.set(microphone, forKey: "micReady") }
  }
  func demoStart() {
    if let url = Bundle.main.url(forResource: "sample", withExtension: "wav") {
      start(manual: true, demoURL: url)
    }
  }
  func requestMic() {
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
      AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
        DispatchQueue.main.async { self?.permissions() }
      }
    } else {
      openPrivacy("Microphone")
    }
  }
  func openPrivacy(_ section: String) {
    if section == "Accessibility" && !AXIsProcessTrusted() {
      let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(options)
    }
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + section)
    {
      NSWorkspace.shared.open(url)
    }
  }
  func inspect() async {
    let id = lang
    let ok = await Decoder.installed(id)
    guard id == lang else { return }
    ready = ok
    if ok { prewarm() }
  }
  func prewarm() {
    guard ready, !active, warm == nil else { return }
    let fresh = Decoder(lang)
    warm = fresh
    Task { do { try await fresh.prepare() } catch { if warm === fresh { warm = nil } } }
  }
  func installLanguage() {
    downloading = true
    Task {
      defer { downloading = false }
      do {
        try await Decoder.install(lang)
        await inspect()
      } catch { notify("语言资源下载失败，请检查网络后重试") }
    }
  }
  func handle(_ down: Bool) {
    guard !capturing && !enrolling && (!paused || active) else { return }
    if trialArmed {
      guard down else { return }
      trial(false)
      guard let file = Bundle.main.url(forResource: "sample", withExtension: "wav"),
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid(),
        let d = Destination.read(pid), d.writable, d.range?.length == 0,
        !IsSecureEventInputEnabled()
      else {
        notifyHUD("请先点进可编辑的输入框，再试写")
        return
      }
      start(manual: false, demoURL: file, playSound: false)
      return
    }
    if demo && active {
      if down { cancel() }
      return
    }
    if gesture == .toggle {
      guard down else { return }
      if phase == .recording {
        finish()
      } else if !active {
        start(manual: false)
        handsFree = true
      }
      return
    }
    if down {
      if phase == .recording {
        finish()  // A secondary action can also be stopped with the primary key.
        pressTime = nil
        return
      }
      if active { return }
      pressTime = clockTime()
      start(manual: false)
    } else if let stamp = pressTime {
      pressTime = nil
      guard phase == .recording else { return }
      if gesture == .both && clockTime() - stamp < 0.31 { handsFree = true } else { finish() }
    }
  }
  func perform(_ action: VoiceAction) {
    if trialArmed { trial(false) }
    if phase == .recording && purpose == action {
      finish()
      return
    }
    guard !active, !enrolling, !capturing, !paused else { return }
    if action == .paste {
      correctionTask?.cancel()
      guard let entry = entries.first else {
        notifyHUD("没有可粘贴的听写")
        return
      }
      guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier, pid != getpid(),
        let dest = Destination.read(pid)
      else {
        notifyHUD("请先点进输入框")
        return
      }
      delayedHide?.cancel()
      writingNow = true
      phase = .finishing
      delivery = Task {
        let result = await dest.insert(entry.text)
        guard !Task.isCancelled else { return }
        writingNow = false
        latest = entry
        preview = entry.text
        demo = false
        purpose = nil
        showReceipt(result)
      }
      return
    }
    guard mode != .offline else {
      notifyHUD("本机听写已禁用联网功能")
      return
    }
    start(manual: false, action: action)
    handsFree = true
  }
  private func notifyHUD(_ text: String) {
    delayedHide?.cancel()
    phase = .failure
    message = text
    presentHUD?()
    hideLater(2.8)
  }
  func start(manual: Bool, demoURL: URL? = nil, playSound: Bool = true, action: VoiceAction? = nil)
  {
    guard !active && !enrolling && !capturing else { return }
    permissions()
    if !ready {
      page = .settings
      openWindow?()
      notify("请先准备系统语言资源")
      return
    }
    if trialArmed { trial(false) }
    correctionTask?.cancel()
    verified = false
    purpose = action
    needsReview = false
    heardSound = false
    let isDemo = demoURL != nil
    if !isDemo && !microphone {
      page = .home
      openWindow?()
      requestMic()
      return
    }
    if !isDemo && !testing && inputDevice == "未检测到输入设备" {
      fail(micUID.isEmpty ? "未检测到麦克风，请连接后重试":"选定的麦克风已断开，请在听写页切换")
      return
    }
    if !isDemo && IsSecureEventInputEnabled() {
      fail("安全输入已开启，听写未启动")
      return
    }
    let host = NSWorkspace.shared.frontmostApplication
    let pid = host?.processIdentifier
    front = !manual && pid != nil && pid != getpid()
    appID = front ? (host?.bundleIdentifier ?? "") : "local.meo.voice"
    browserID=nil
    unknownSite=false
    target=nil
    destinationName = front ? host?.localizedName ?? "" : ""
    if !isDemo, front,let pid, WebScope.browsers.contains(appID),profile.rules.keys.contains(where:{$0.hasPrefix("web:")}) {
      target=Destination.read(pid)
      resolveSite(appID,key:target?.webKey())
    }
    if localOnly && action != nil {
      notifyHUD("此应用仅用本机，不能联网提问或翻译")
      return
    }
    batchProgress = ""
    secondsLeft = profile.minutes*60
    interrupted = ""
    elapsedSpeech = 0
    pieceCount = 1
    finalized = ""
    delayedHide?.cancel()
    dismissHUD?()
    demo = isDemo
    handsFree = manual
    preview = ""
    message = ""
    latestLocal = ""
    latestRaw = ""
    decision = ""
    polishCandidate = nil
    requestedAt = nil
    cloudMS = nil
    levels = .init(repeating: 0, count: 35)
    currentId = UUID()
    let id = currentId
    let audio = AudioFeed()
    let guarded = protected && !isDemo
    if guarded { audio.gate = SpeakerGate(strict:strict,output:audio.sink) }
    let speech = warm ?? Decoder(lang)
    warm = nil
    decoder = speech
    feed = audio
    runningSince = Date()
    timing=[:]
    writeStartedAt=0
    micStartedAt=clockTime()
    lastAudio = micStartedAt
    let chosenUID=micUID
    let startingUID = !testing && !isDemo && chosenUID.isEmpty ? MicChoice.standard?.uid : nil
    released = 0
    phase = .recording
    keys.active = true
    audio.onLevel = { [weak self] value in
      DispatchQueue.main.async {
        guard let self, self.currentId == id, self.phase == .recording else { return }
        if self.timing["first"]==nil {self.timing["first"]=Int((clockTime()-self.micStartedAt)*1000)}
        if !self.heardSound && value > 0.08 { self.heardSound = true }
        self.lastAudio = clockTime()
        self.levels = Array(self.levels.dropFirst()) + [value]
      }
    }
    audio.onFailure = { [weak self] in
      DispatchQueue.main.async {
        guard let self, self.currentId == id else { return }
        self.fail("麦克风不可用，请检查系统声音输入")
      }
    }
    let fixture = CommandLine.arguments.contains("--fixture-audio") && !isDemo
    if fixture {
      prefs.set(false, forKey: "fixtureRejected")
      prefs.set(false, forKey: "fixtureWrite")
      guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "local.meo.voice.fixture",
        let file = Bundle.main.url(forResource: "sample", withExtension: "wav")
      else {
        fail("请切回测试文稿")
        return
      }
      sample = Task {
        do { try await Samples.play(file, into: audio, autoFinish: false) } catch {
          if currentId == id { fail("测试中止") }
        }
      }
    } else if !isDemo {
      audio.start(deviceUID:chosenUID)
    }
    if front {
      if let pid, browserID==nil { target = Destination.read(pid) }
      if isDemo
        && (target?.writable != true || target?.range?.length != 0 || IsSecureEventInputEnabled())
      {
        fail("没有可试写的输入框")
        return
      }
      if target?.writable != true { destinationName = "" }
      presentHUD?()
      // Start only the helper. Text is sent after voice verification succeeds.
      if !fixture && !isDemo && !localOnly && (mode == .tidy || action != nil) { cloud.prepare() }
      if chime && !fixture && !isDemo { NSSound(named: "Tink")?.play() }
    }
    let words = isDemo ? [] : profile.hints(appID,terms:terms,frequent:vocabulary)
    work = Task { [self] in
      do {
        let result = try await speech.decode(audio, words: words, committed: { [weak self] text in
          DispatchQueue.main.async {
            if self?.currentId == id { self?.finalized = text }
          }
        }) { [weak self] text in
          DispatchQueue.main.async {
            guard let self, self.currentId == id, self.phase == .recording else { return }
            if !guarded { self.preview = Format.normalize(text, self.demo ? [] : self.terms) }
          }
        }
        guard currentId == id, !Task.isCancelled else { return }
        if released == 0 { released = clockTime() }
        timing["capture"]=max(0,Int((released-micStartedAt)*1000))
        timing["asr"]=max(0,Int((clockTime()-released)*1000))
        self.feed?.stop()
        self.feed = nil
        self.decoder = nil
        timeout?.cancel()
        if guarded {
          setDeadline(id)
          phase = .finishing
          do {
            guard let gate = audio.gate else { throw VoiceError("无法核验声纹") }
            let waitSince=clockTime()
            let report=try await gate.check()
            guard currentId == id, !Task.isCancelled else { return }
            timing["speaker"]=report.workMS
            timing["gate"]=max(0,Int((report.finished-released)*1000))
            timing["asr"]=max(0,Int((waitSince-max(released,report.finished))*1000))
            timing["skipped"]=report.skipped
            timing["overlap"]=report.overlapSamples/16
            timing["kept"]=report.kept
            verified = true
          } catch {
            if currentId == id && !Task.isCancelled {
              if fixture {
                prefs.set((error as? VoiceError)?.message == "没有听清你的声音，请靠近麦克风再说一次", forKey: "fixtureRejected")
              }
              fail((error as? VoiceError)?.message ?? "声纹无法确认，未输入")
            }
            return
          }
          guard currentId == id && !Task.isCancelled else { return }
        }
        timeout?.cancel()
        elapsedSpeech = max(0,Int(Date().timeIntervalSince(runningSince)))
        if !interrupted.isEmpty {
          saveInterrupted(result)
        } else { process(result) }
      } catch {
        if currentId == id && !Task.isCancelled {
          if !guarded && !finalized.isEmpty && !demo {
            interrupted = "识别中断"
            saveInterrupted(finalized)
          } else { fail("识别中断，请检查系统语言资源后重试") }
        }
      }
    }
    if let url = demoURL {
      if playSound {
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
      }
      sample = Task {
        do {
          try await Samples.play(url, into: audio)
          guard currentId == id, phase == .recording else { return }
          released = clockTime()
          phase = .finishing
          setDeadline(id)
        } catch { if currentId == id && !Task.isCancelled { fail("无法读取示例") } }
      }
    } else {
      timeout = Task {
        while !Task.isCancelled && currentId == id && phase == .recording {
          try? await Task.sleep(for: .seconds(1))
          guard !Task.isCancelled, currentId == id, phase == .recording else { return }
          if !testing && !fixture && (chosenUID.isEmpty ? MicChoice.standard?.uid != startingUID : !MicChoice.connected(chosenUID)) {
            interrupted = "麦克风已切换"
            finish()
            return
          }
          if clockTime() - lastAudio > 4 {
            interrupted = "未收到麦克风信号"
            finish()
            return
          }
          secondsLeft = max(0, profile.minutes*60 - Int(Date().timeIntervalSince(runningSince)))
          if secondsLeft <= 0 {
            finish()
            return
          }
        }
      }
    }
  }
  func finish() {
    guard phase == .recording else { return }
    if demo {
      cancel()
      return
    }
    if CommandLine.arguments.contains("--fixture-audio") { sample?.cancel() }
    released = clockTime()
    phase = .finishing
    feed?.stop()
    setDeadline(currentId)
  }
  private func saveInterrupted(_ value:String) {
    guard !value.isEmpty, !protected || verified else { fail(interrupted+"，未写入"); return }
    front=false
    target=nil
    decision=interrupted
    complete(value,value,"未定稿")
    needsReview=true
    message=interrupted+"，已保留文字，未写入"
    page = .home
    presentHUD?()
    hideLater(5)
  }
  private func setDeadline(_ id: UUID) {
    timeout?.cancel()
    timeout = Task {
      let time = Date().timeIntervalSince(runningSince)
      try? await Task.sleep(for: .seconds(min(25,4+Int(time/40))))
      if currentId == id && phase == .finishing && !Task.isCancelled {
        let partial = protected && !verified ? "" : (finalized.isEmpty ? preview : finalized)
        if partial.isEmpty {
          fail("收尾超时，请再试一次")
        } else {
          interrupted = "收尾超时"
          saveInterrupted(partial)
        }
      }
    }
  }
  func process(_ raw: String) {
    latestRaw = raw
    let aliases = selectedFields.flatMap(\.fixes).filter { extra in
      !terms.contains(where:{!$0.hintOnly && ($0.heard == extra.heard || $0.written == extra.heard)})
    }
    let normalized = !demo && profile.bilingual
      ? MixedSpeech.normalize(raw,terms:terms+aliases,hints:profile.jargon+selectedFields.flatMap(\.words))
      : Format.normalize(raw, demo ? [] : terms + aliases)
    let text = demo || purpose != nil ? normalized : Format.proofread(normalized, terms: terms)
    guard !text.isEmpty else {
      fail("没听清，请靠近麦克风再说一次")
      return
    }
    if !demo, let purpose, purpose != .paste {
      let target: Target = purpose == .ask ? .ask : translation
      guard !localOnly else {
        fail("本机听写已禁用联网功能")
        return
      }
      latestLocal = text
      preview = text
      phase = .polishing
      let id = currentId
      requestedAt = clockTime()
      cloud.start(text, target) { [weak self] reply in
        guard let self, self.currentId == id, self.phase == .polishing else { return }
        let out = reply.content.trimmingCharacters(in: .whitespacesAndNewlines)
        if !reply.finished {
          if !out.isEmpty { self.preview = out }
          return
        }
        self.finishRequest()
        if reply.error != nil || out.isEmpty {
          self.decision = "请求失败"
          self.front = false
          self.complete(raw, text, "保留原文")
          self.message = "请求失败，已保留原文"
          self.needsReview = true
          self.dismissHUD?()
          self.page = .home
          self.openWindow?()
          return
        }
        if purpose == .ask { self.front = false }
        self.complete(raw, out, purpose.rawValue)
        if purpose == .ask {
          self.message = "回答已生成，未写入其他应用"
          self.dismissHUD?()
          self.page = .home
          self.openWindow?()
        }
      }
      return
    }
    if !demo, let phrase = expansion(raw) ?? expansion(text) {
      complete(raw, phrase, "快捷短语")
      return
    }
    latestLocal = text
    preview = text
    let corrected = normalized != text
    let help = !localOnly && (mode == .tidy || (mode == .smart && (corrected || Format.needsHelp(normalized))))
    guard help, !demo else {
      decision = corrected ? "本机纠错" : (localOnly ? "本机听写" : "短句直出")
      complete(raw, text, "本机")
      return
    }
    phase = .polishing
    let id = currentId
    requestedAt = clockTime()
    pieceCount = Passage.pieces(text).count
    batchProgress = pieceCount > 1 ? "0/\(pieceCount)" : ""
    cloud.start(text,sessionStyle.target,fields:selectedFields,tone:profile.preference(appID)) { [weak self] reply in
      guard let self, self.currentId == id, self.phase == .polishing else { return }
      if !reply.finished { self.batchProgress = reply.content; return }
      self.finishRequest()
      let protectedWords = (self.profile.jargon+self.profile.preferredWords(self.appID)).map { Term(heard:$0,written:$0) }
      let checked = reply.checked(text,terms:self.terms+protectedWords)
      let ok = checked.rejected < checked.total
      let out = checked.text
      if let error = reply.error {
        self.decision = error.contains("超时") ? "请求超时" :
          error.contains("余额") ? "余额不足" : error.contains("密钥") ? "密钥不可用" :
          error.contains("频繁") ? "请求过于频繁" : "请求失败"
      } else {
        self.polishCandidate = reply.fragments == nil ? (reply.content.isEmpty ? nil : reply.content) : checked.text
        self.decision = checked.total > 1
          ? "\(checked.total) 段 · \(checked.rejected) 段沿用本机文字"
          : (ok ? (text == out ? "校对无改动" : "已采用") : "未通过内容校验")
      }
      self.complete(raw, ok ? out : text, ok ? "智能整理" : "保留原文")
    }
  }
  private func finishRequest() {
    if let started = requestedAt { cloudMS = max(0, Int((clockTime()-started)*1000)) }
    requestedAt = nil
  }
  func takeLocal() {
    if phase == .polishing && purpose == nil {
      cloud.cancel()
      finishRequest()
      decision = "已跳过整理"
      complete(latestRaw, latestLocal, "本机")
    }
  }
  func complete(_ raw: String, _ value: String, _ source: String) {
    let text = !demo && purpose == nil && ["本机","保留原文","智能整理"].contains(source)
      ? profile.apply(value,app:appID,style:sessionStyle,terms:terms) : value
    if front {
      let id = currentId
      timeout?.cancel()
      phase = .finishing
      writingNow = true
      writeStartedAt=clockTime()
      delivery = Task { [weak self, target] in
        let output =
          self?.purpose == nil && self?.demo == false && source != "快捷短语"
          ? target?.stitched(text) ?? text : text
        let status = await target?.insert(output) ?? .changed
        guard let self, !Task.isCancelled, self.currentId == id else { return }
        self.record(raw, text, source, status)
        if status == .confirmed, self.verified, self.purpose == nil, source != "快捷短语",
          (self.autoLearn || self.profile.adapt), let target, let item = self.latest, !item.demo, output == text {
          self.observeCorrection(target,item)
        }
      }
    } else {
      record(raw, text, source, nil)
    }
  }
  private func record(
    _ raw: String, _ text: String, _ source: String, _ receipt: Destination.Receipt?
  ) {
    let inserted = receipt == .confirmed
    let elapsed = max(0, Int((clockTime() - released) * 1000))
    if CommandLine.arguments.contains("--fixture-audio") {
      prefs.set(inserted, forKey: "fixtureWrite")
      prefs.set(elapsed, forKey: "fixtureLatency")
    }
    if writeStartedAt>0 {timing["write"]=max(0,Int((clockTime()-writeStartedAt)*1000))}
    var item = Entry(
      id: UUID(), date: Date(), raw: raw, text: text, ms: elapsed, source: source, demo: demo,
      local: latestLocal.isEmpty ? nil : latestLocal, candidate: polishCandidate,
      reason: decision.isEmpty ? nil : decision, cloudMS: cloudMS,
      receipt: receipt?.message ?? "仅预览", verified:verified, app:destinationName.isEmpty ? nil : destinationName,
      appID:appID,browserID:browserID,style:purpose == nil ? sessionStyle.rawValue : nil,seconds:elapsedSpeech,parts:pieceCount,localOnly:localOnly)
    item.timing=timing
    reset()
    latest = item
    preview = text
    if chime && !demo && (!front || inserted) && !CommandLine.arguments.contains("--fixture-audio")
    {
      NSSound(named: "Pop")?.play()
    }
    if !demo {
      entries.insert(item, at: 0)
      observeSpeech(item)
      entries = Array(entries.prefix(50))
      saveHistory()
    }
    phase = .complete
    message = demo ? "示例转写完成" : "可复制到其他应用"
    if let receipt { showReceipt(receipt) }
    prewarm()
  }
  private func showReceipt(_ result: Destination.Receipt) {
    phase = .complete
    needsReview = result != .confirmed
    message = result.message
    if !needsReview, let row=latest,(row.parts ?? 1)>1 && row.source == "智能整理" {
      message += " · " + (row.reason ?? "")
    }
    if !needsReview && latest?.source == "保留原文" {
      message += " · " + (latest?.reason ?? "未整理") + "，用了本机结果"
    }
    if needsReview {
      page = .home
      if demo {
        message += " · 试写结束"
        presentHUD?()
        hideLater(4)
        return
      }
      if let key = keys.actions[VoiceAction.paste.rawValue] {
        message += " · " + key.label + " 重贴"
      } else {
        message += " · 到听写页复制"
      }
    }
    presentHUD?()
    hideLater(needsReview ? 5 : (latest?.source == "保留原文" ? 3 : 0.8))
  }
  private func reset() {
    writingNow = false
    delivery?.cancel()
    delivery = nil
    currentId = UUID()
    keys.active = false
    pressTime = nil
    feed?.stop()
    feed = nil
    if let d = decoder { Task { await d.cancel() } }
    decoder = nil
    work?.cancel()
    work = nil
    timeout?.cancel()
    sample?.cancel()
    player?.stop()
    player = nil
    cloud.cancel()
    target = nil
    finalized = ""
  }
  func cancel() {
    if trialArmed {
      trial(false)
      return
    }
    guard active && !writingNow else { return }
    reset()
    phase = .idle
    message = ""
    preview = ""
    demo = false
    dismissHUD?()
    prewarm()
  }
  func fail(_ text: String) {
    reset()
    needsReview = false
    preview = ""
    phase = .failure
    message = text
    if front {
      presentHUD?()
      hideLater(2.8)
    }
    prewarm()
  }
  private func hideLater(_ seconds: Double) {
    delayedHide?.cancel()
    delayedHide = Task {
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { dismissHUD?() }
    }
  }
  func copy(_ text: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(text, forType: .string)
    notify("已复制")
  }
  func saveHistory() {
    if testing { return }
    let file = directory.appendingPathComponent("Recent.json")
    if !remember {
      try? FileManager.default.removeItem(at: file)
      return
    }
    do {
      try FileManager.default.createDirectory(
        at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
      try JSONEncoder().encode(entries).write(to: file, options: .atomic)
      try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    } catch { notify("无法保存本地记录") }
  }
  func save(_ term: Term) {
    terms.removeAll {
      $0.id == term.id || (!term.hintOnly && $0.heard.caseInsensitiveCompare(term.heard) == .orderedSame)
    }
    terms.insert(term, at: 0)
    notify("已记住「" + term.written + "」")
  }
  func observeCorrection(_ destination: Destination, _ entry: Entry) {
    correctionTask?.cancel()
    guard autoLearn || profile.adapt, entry.text.count <= 512,
      let (initial,total) = destination.trackedSpan(entry.text.utf16.count,total:nil),
      initial == entry.text else { return }
    correctionTask = Task { [weak self] in
      var previous = initial
      var steady = 0
      let until = clockTime() + 30
      while clockTime() < until {
        do { try await Task.sleep(for:.milliseconds(300)) } catch { return }
        guard let self, !Task.isCancelled, (self.autoLearn || self.profile.adapt), !self.active, !self.enrolling,
          !self.paused, self.protected, self.latest?.id == entry.id,
          let idx = self.entries.firstIndex(where:{$0.id == entry.id}), self.entries[idx].text == initial,
          NSWorkspace.shared.frontmostApplication?.processIdentifier == destination.pid else { return }
        guard let text = self.profile.adapt ? destination.trackedEdit(initial.utf16.count,total:total)
          : destination.trackedSpan(initial.utf16.count,total:total)?.0 else {
          if !destination.stillFocused { return }
          steady = 0
          continue
        }
        steady = previous == text ? steady + 1 : 0
        previous = text
        // Never turn a deletion pause into a style preference. Keep watching
        // the same span so a later replacement via an IME still counts.
        guard text != initial, steady == 3, !Term.removedOnly(initial,text) else {continue}
        self.learnStyle(idx,text)
        if self.entries[idx].learnedStyle == true {
          self.entries[idx].originalOutput = initial
          self.entries[idx].text = text
          self.latest = self.entries[idx]
          self.preview = text
          self.saveHistory()
          return
        }
        guard self.autoLearn else {return}
        let pairs = Term.automatic(initial,text,known:self.terms)
        guard !pairs.isEmpty else { continue }
        self.terms.insert(contentsOf:pairs,at:0)
        self.learnedBatch = pairs
        self.entries[idx].originalOutput = initial
        self.entries[idx].text = text
        self.latest = self.entries[idx]
        self.preview = text
        self.saveHistory()
        self.delayedHide?.cancel()
        self.message = "已学会「" + pairs[0].written + "」" + (pairs.count > 1 ? "等 \(pairs.count) 个词" : "")
        self.needsReview = false
        self.presentHUD?()
        self.hideLater(5)
        return
      }
    }
  }
  func undoLearning() {
    let ids = Set(learnedBatch.map(\.id))
    terms.removeAll { ids.contains($0.id) && $0.learned == true }
    learnedBatch = []
    if message.hasPrefix("已学会") {
      dismissHUD?()
      message = "已撤销学习"
    }
    notify("已移除刚学的词，输入框不变")
  }
  func clear() {
    spokenTask?.cancel()
    listeningCounts.removeAll()
    correctionTask?.cancel()
    entries = []
    latest = nil
    preview = ""
    message = ""
    phase = .idle
    saveHistory()
  }
  func close() {
    stopAdapting()
    correctionTask?.cancel()
    vocabularyTask?.cancel()
    trial(false)
    stopEnrollment()
    reset()
    keys.remove()
    cloud.stop()
  }
}
