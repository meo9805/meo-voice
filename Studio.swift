import AppKit
import Combine
import WebKit
import UniformTypeIdentifiers

@MainActor final class Studio: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
  let m: Model
  let web: WKWebView
  private var watch: AnyCancellable?
  private var last = ""
  private var levels = [Double]()
  private var recheck: UUID?
  var connected = false
  var onReady: (() -> Void)?
  var theme = "跟随系统"
  var saved = false
  var guide=false
  var checkUpdate:(()->Void)?
  var updatePreference:((Bool?)->Bool)?
  init(_ model: Model) {
    m = model
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    let view = WKWebView(frame: .init(x: 0, y: 0, width: 970, height: 690), configuration: config)
    web = view
    super.init()
      saved = !m.testing && Vault.available
    guide = !m.testing && !m.prefs.bool(forKey:"setupCompleted")
    if !m.testing { theme = m.prefs.string(forKey: "appearance") ?? theme }
    view.navigationDelegate = self
    view.underPageBackgroundColor = .windowBackgroundColor
    config.userContentController.add(self, name: "studio")
    let source = try! String(
      contentsOf: Bundle.main.url(forResource: "studio", withExtension: "html")!, encoding: .utf8)
    view.loadHTMLString(source, baseURL: nil)
    watch = m.objectWillChange.throttle(
      for: .milliseconds(28), scheduler: DispatchQueue.main, latest: true
    ).sink { [weak self] _ in DispatchQueue.main.async { self?.push() } }
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor a: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    decisionHandler(
      a.targetFrame?.isMainFrame == true && a.request.url?.absoluteString == "about:blank"
        ? .allow : .cancel)
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    connected = false
    if let url = Bundle.main.url(forResource: "studio", withExtension: "html"),
      let source = try? String(contentsOf: url, encoding: .utf8)
    {
      web.loadHTMLString(source, baseURL: nil)
    }
  }
  func send(_ d: [String: Any]) {
    guard connected else { return }
    web.callAsyncJavaScript(
      "window.receive(data)", arguments: ["data": d], in: nil, in: .page, completionHandler: nil)
  }
  func push(force: Bool = false) {
    guard connected else { return }
    if (m.active || m.mode == .offline), recheck != nil {
      recheck = nil
      if m.phase == .recording { m.cloud.cancel() }
    }
    if m.levels != levels || force {
      levels = m.levels
      send(["levels": levels])
    }
    let basic: [String: Any] = [
      "page": m.page.rawValue, "phase": String(describing: m.phase), "active": m.active,
      "start": m.runningSince.timeIntervalSince1970 * 1000, "key": m.keyName,
      "gesture": m.gesture.rawValue, "mode": m.mode.rawValue, "lang": m.lang,
      "writing": m.writing.rawValue, "ready": m.ready, "connected": m.connected,
      "microphone": m.microphone, "hint": m.hint, "title": m.title, "message": m.message,
      "preview": m.preview, "remember": m.remember, "hasVoice": m.hasVoice,
      "protected": m.protected, "strict": m.strict, "progress": m.progress,
      "enrolling": m.enrolling, "modelReady": m.modelReady, "installing": m.installing,
      "downloading": m.downloading, "liveCaption": m.liveCaption, "chime": m.chime,
      "paused": m.paused, "demo": m.demo, "capturing": m.capturing, "theme": theme, "saved": saved,
    ]
    var locals = basic
    locals["setup"]=guide
    locals["version"]=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? ""
    locals["updateChecks"]=updatePreference?(nil) ?? false
    locals["checkingVoice"] = m.checkingVoice
    locals["voiceHint"] = m.voiceHint
    locals["vocabulary"] = m.vocabulary
    locals["autoLearn"] = m.autoLearn
    locals["learnedWords"] = m.learnedBatch.map(\.written)
    locals["learnedIDs"] = m.terms.filter { $0.learned == true }.map { $0.id.uuidString }
    locals["latestID"] = m.latest?.id.uuidString ?? ""
    locals["currentStyle"] = m.sessionStyle.rawValue
    locals["secondsLeft"] = m.secondsLeft
    locals["localOnly"] = m.localOnly
    locals["inputDevice"] = m.inputDevice
    locals["micUID"] = m.micUID
    locals["micName"] = m.micName
    locals["micOptions"] = m.micOptions.map{["uid":$0.uid,"name":$0.name]}
    locals["trialArmed"] = m.trialArmed
    locals["destinationName"] = m.destinationName
    locals["conflict"] = m.conflict
    locals["purpose"] = m.purpose?.rawValue ?? ""
    locals["writingNow"] = m.writingNow
    locals["needsReview"] = m.needsReview
    locals["translation"] = m.translation.rawValue
    locals["actions"] = m.keys.actions.mapValues { $0.label }
    locals["capturingAction"] = m.capturingAction?.rawValue ?? ""
    let signature =
      String(describing: m.phase) + "|" + m.preview + "|" + m.hint + "|" + String(m.progress) + "|"
      + m.title + "|" + String(m.secondsLeft)
    if !force && last == signature && m.active { return }
    last = signature
    func words(_ list: [Term]) -> [[String: String]] {
      list.map { ["id": $0.id.uuidString, "heard": $0.heard, "written": $0.written, "origin": $0.imported==true ? "noType" : ""] }
    }
    if !m.active || force {
      let data = try? JSONEncoder().encode(m.profile)
      if let data, let v = try? JSONSerialization.jsonObject(with:data) {
        locals["profile"] = v
      }
      locals["fields"] = Field.allCases.map { ["name":$0.rawValue, "words":$0.words] as [String:Any] }
      locals["semantic"]=m.profile.semantic
      locals["appChoices"] = m.appOptions.map { id,name -> [String:Any] in
        let taste = m.profile.tastes[id] ?? Taste()
        return ["id":id,"name":name,"effective":m.profile.style(id,base:m.writing).rawValue,
                "count":taste.count,"signals":taste.signals,
                "learned":taste.learned.map{ e -> [String:Any] in
                  ["id":e.id.uuidString,"from":e.from,"to":e.to,"count":e.count,"active":e.active,
                   "tone":e.tone?.rawValue ?? "","accepted":e.accepted]
                }]
      }.sorted { ($0["name"] as? String ?? "") < ($1["name"] as? String ?? "") }
      let imported=m.terms.filter{$0.imported==true}
      locals["canImportWords"]=FileManager.default.fileExists(atPath:NoTypeWord.file.path)
      locals["importedCount"]=Set(imported.map(\.written)).count
      locals["importedRules"]=imported.filter{!$0.hintOnly}.count
      locals["terms"] = words(m.terms)
      locals["phrases"] = words(m.phrases)
      locals["entries"] = m.entries.map { e -> [String: Any] in
        [
          "id": e.id.uuidString, "text": e.text, "raw": e.raw,
          "date": e.date.timeIntervalSince1970 * 1000, "ms": e.ms, "source": e.source,
          "local": e.local ?? "", "candidate": e.candidate ?? "", "reason": e.reason ?? "",
          "cloudMS": e.cloudMS ?? -1, "receipt": e.receipt ?? "",
          "appID":e.appID ?? "", "style": e.style ?? "", "seconds":e.seconds ?? 0,
          "timing":e.timing ?? [:], "parts":e.parts ?? 1, "localOnly":e.localOnly ?? false,
          "originalOutput": e.originalOutput ?? "", "verified": e.verified ?? false, "app": e.app ?? "",
        ]
      }
    }
    send(locals)
  }
  func userContentController(
    _ userContentController: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard message.frameInfo.isMainFrame, message.webView === web,
      let d = message.body as? [String: Any], let a = d["action"] as? String
    else { return }
    if a=="dragBackground" {
      (web.window as? VoiceWindow)?.dragBackground()
      return
    }
    if a == "ready" {
      connected = true
      push(force: true)
      onReady?()
      return
    }
    let p = d["value"] as? [String: Any] ?? [:]
    let value = d["value"] as? String ?? ""
    let id = UUID(uuidString: p["id"] as? String ?? "") ?? UUID()
    let x = p["heard"] as? String ?? ""
    let y = p["written"] as? String ?? ""
    defer { push(force: true) }
    if m.trialArmed && a != "trial" && a != "copy" { m.trial(false) }
    switch a {
    case "setup":
      if m.active || m.enrolling { return }
      guide=value=="open"
      if !guide && !m.testing {m.prefs.set(true,forKey:"setupCompleted")}
      if value=="home" {m.page = .home}
    case "keyWebsite": NSWorkspace.shared.open(URL(string:"https://platform.deepseek.com/api_keys")!)
    case "project": NSWorkspace.shared.open(URL(string:"https://github.com/meo9805/meo-voice")!)
    case "checkUpdate":checkUpdate?()
    case "updateChecks":
      if let enabled=d["value"] as? Bool { _=updatePreference?(enabled) }
    case "trial": m.trial(!m.trialArmed)
    case "page":
      if let page = Page(rawValue: value) {
        guide=false
        m.stopCapture()
        if m.enrolling { m.stopEnrollment() }
        m.page = page
      }
    case "finish": m.finish()
    case "take": m.takeLocal()
    case "cancel": m.cancel()
    case "abort": m.stopEnrollment()
    case "copy": m.copy(value)
    case "suggest":
      guard let row = m.entries.first(where: { $0.id == id }) else { return }
      let pairs = Term.suggestions(row.text, y).map { ["heard": $0.heard, "written": $0.written] }
      send(["suggestions": pairs, "forID": row.id.uuidString, "forText": y])
      return
    default:
      guard !m.active && !m.enrolling else { return }
      switch a {
      case "pref":
        let v = p["value"] as? String ?? ""
        let b = p["value"] as? Bool ?? false
        switch p["field"] as? String {
        case "micUID": m.chooseInput(v)
        case "key": if let k = Shortcut.quick.first(where: { $0.label == v }) { m.shortcut = k }
        case "gesture": if let g = GestureMode(rawValue: v) { m.gesture = g }
        case "translation": if let t = Target(rawValue: v), t.language != nil { m.translation = t }
        case "mode": if let mode = Mode(rawValue: v) { m.mode = mode }
        case "writing": if let w = Writing(rawValue: v) { m.writing = w }
        case "adapt":
          if !b {m.stopAdapting()}
          m.profile.adapt = b
        case "semantic":
          if !b {m.stopAnalysis()}
          m.profile.analyze=b
        case "mixed": m.profile.mixed = b
        case "byApp": m.profile.byApp = b
        case "autoParagraphs": m.profile.autoParagraphs = b
        case "minutes": if let count=Int(v),[5,10,15,25].contains(count) { m.profile.minutes=count }
        case "lang": if ["zh_CN", "en_US", "zh_TW"].contains(v) { m.lang = v }
        case "protected": if m.hasVoice || !b { m.protected = b }
        case "strict": m.strict = b
        case "autoLearn": m.autoLearn = b
        case "liveCaption": m.liveCaption = b
        case "chime": m.chime = b
        case "remember": m.remember = b
        case "theme":
          theme = v
          if !m.testing { m.prefs.set(v, forKey: "appearance") }
        default: break
        }
      case "addSite":
        guard let key=WebScope.key(value) else {m.notify("请填写完整域名，如 github.com");return}
        if m.profile.rules[key]==nil {
          m.profile.rules[key]=AppRule(name:String(key.dropFirst(4)))
        }
        send(["selectApp":key])
      case "removeSite":
        guard value.hasPrefix("web:") else {return}
        m.profile.rules.removeValue(forKey:value)
        m.forget(value)
        send(["selectApp":"com.openai.codex"])
      case "pickApp":
        guard !m.testing else { return }
        let dialog = NSOpenPanel()
        dialog.directoryURL=URL(fileURLWithPath:"/Applications")
        dialog.allowedContentTypes=[.applicationBundle]
        dialog.allowsMultipleSelection=false
        dialog.prompt="添加应用"
        dialog.begin { [weak self] response in
          guard let self, response == .OK, let url=dialog.url, let bundle=Bundle(url:url),
            let id=bundle.bundleIdentifier, !id.isEmpty else {return}
          if self.m.profile.rules[id] == nil {
            self.m.profile.rules[id]=AppRule(name:url.deletingPathExtension().lastPathComponent)
          }
          self.send(["selectApp":id])
        }
      case "appRule":
        guard let key=p["app"] as? String,let name=m.appOptions[key],
              let style=p["style"] as? String, let field=p["field"] as? String,
              style.isEmpty || style=="全局" || Writing(rawValue:style) != nil,
              field.isEmpty || field=="无" || Field(rawValue:field) != nil else {return}
        if p["localOnly"] as? Bool == true {m.stopAnalysis()}
        m.profile.rules[key]=AppRule(name:name,style:style,field:field,localOnly:p["localOnly"] as? Bool == true)
      case "forgetExpression","acceptExpression":
        guard let key=p["app"] as? String, var taste=m.profile.tastes[key],
          var list=taste.expressions,let i=list.firstIndex(where:{$0.id==id}) else {return}
        if a=="forgetExpression" {
          m.forget(key,id:id)
          m.notify("已忘记这条偏好")
        } else if m.profile.adapt && !list[i].spoken {
          let old=list[i].from
          for j in list.indices where list[j].from==old {
            list[j].accepted=j==i
            if i != j {list[j].count=min(list[j].count,2)}
          }
          taste.expressions=list
          m.profile.tastes[key]=taste
          m.notify("将在这个应用中沿用")
        }
      case "forgetStyle":
        m.forget(value)
        m.notify("已重置这款应用的学习记录")
      case "togglePack":
        if let field=Field(rawValue:value) {
          if m.profile.fields.contains(field) { m.profile.fields.removeAll{$0==field} }
          else { m.profile.fields.append(field) }
        }
      case "jargon":
        var seen=Set<String>()
        let entries=value.components(separatedBy:CharacterSet(charactersIn:",，、;\n；"))
          .map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty && seen.insert($0.lowercased()).inserted}
        guard entries.count<=32,entries.allSatisfy({$0.count<=40}) else {m.notify("最多 32 个词，每个不超过 40 字");return}
        m.profile.jargon=entries
        m.notify("行业词已保存")
      case "recheck":
        guard m.mode != .offline, let row = m.entries.first(where: { $0.id == id }),
          row.localOnly != true, m.profile.rules[row.appID ?? ""]?.localOnly != true,
          m.profile.rules[row.browserID ?? ""]?.localOnly != true,
          ["本机","保留原文","智能整理"].contains(row.source), row.verified != nil else {
          send(["reviewID":id.uuidString,"error":"此记录暂不能校对"])
          return
        }
        let input = row.local ?? row.text
        let start = clockTime()
        recheck = id
        let key = row.appID ?? ""
        let style = m.profile.style(key,base:m.writing)
        m.cloud.start(input,style.target,fields:m.profile.domains(key),tone:m.profile.preference(key)) { [weak self] reply in
          guard let self, reply.finished, self.recheck == id, !self.m.active else { return }
          self.recheck = nil
          let words=(self.m.profile.jargon+self.m.profile.preferredWords(key)).map{Term(heard:$0,written:$0)}
          let result=reply.checked(input,terms:self.m.terms+words)
          let text=self.m.profile.apply(result.text,app:key,style:style,terms:self.m.terms)
          let safe=result.rejected<result.total
          self.send(["reviewID":id.uuidString,"recheckText":safe ? text : "",
            "error":reply.error ?? (safe ? "" : "数量、语义或术语校验未通过"),
            "recheckMS":Int((clockTime()-start)*1000)])
        }
      case "cancelRecheck":
        if recheck == id {
          recheck = nil
          m.cloud.cancel()
        }
      case "pause": m.paused.toggle()
      case "demo": m.demoStart()
      case "start": m.start(manual: true)
      case "mic": m.requestMic()
      case "sound":
        if let link = URL(string:"x-apple.systempreferences:com.apple.Sound-Settings.extension?input") { NSWorkspace.shared.open(link) }
      case "access": m.openPrivacy("Accessibility")
      case "language": if !m.downloading { m.installLanguage() }
      case "capture": m.captureKey(VoiceAction(rawValue: value))
      case "disableAction":
        if let action = VoiceAction(rawValue: value) {
          m.stopCapture()
          m.actions.removeValue(forKey: action.rawValue)
        }
      case "cancelKey": m.stopCapture()
      case "enroll": m.enrollVoice()
      case "verifyVoice": m.enrollVoice(checkOnly:true)
      case "undoLearn": m.undoLearning()
      case "remove":
        if !m.testing {
          m.removeVoice()
          m.notify(m.voiceHint)
        }
      case "fetch": if !m.installing { m.fetchModel() }
      case "importTerms":
        guard !m.testing,!m.active,!m.enrolling else{return}
        do {
          let items=try NoTypeWord.read(keeping:m.terms)
          if !items.isEmpty {m.terms += items}
          m.notify(items.isEmpty ? "词典已是最新" : "已导入 \(Set(items.map(\.written)).count) 个词")
        } catch {m.notify("无法读取本机 noType 词典")}
      case "undoImport":
        guard !m.testing,!m.active,!m.enrolling else{return}
        m.terms.removeAll{$0.imported==true}
        m.notify("已撤销导入，保留手动编辑的词条")
      case "import":
        guard !m.testing && !m.hasVoice else { return }
        do {
          try VoiceVault.save(JSONEncoder().encode(NoTypePrint.read(NoTypePrint.file)))
          m.hasVoice = true
          m.protected = true
          m.notify("声纹已导入，已开启过滤")
        } catch { m.notify("没有找到兼容的本机声纹") }
      case "clear": m.clear()
      case "forget": m.remember = false
      case "term":
        if (!x.isEmpty || m.terms.contains(where:{$0.id==id && $0.hintOnly})) && !y.isEmpty && x.count <= 50 && y.count <= 100 {
          m.save(Term(id: id, heard: x, written: y))
        }
      case "phrase":
        let key = Model.trigger(x)
        guard
          !key.isEmpty && !y.isEmpty && y.count <= 2000
            && !m.phrases.contains(where: { $0.id != id && Model.trigger($0.heard) == key })
        else {
          m.notify("口令重复或无效")
          return
        }
        m.phrases.removeAll { $0.id == id }
        m.phrases.insert(Term(id: id, heard: x, written: y), at: 0)
      case "delete":
        switch p["target"] as? String {
        case "edit": if let item = m.entries.first(where: { $0.id == id }) { m.delete(item) }
        case "term": m.terms.removeAll { $0.id == id }
        case "phrase": m.phrases.removeAll { $0.id == id }
        default: break
        }
      case "edit":
        if let j = m.entries.firstIndex(where: { $0.id == id }), !y.isEmpty {
          let choices = p["learnPairs"] as? [[String: String]] ?? []
          let valid = Term.suggestions(m.entries[j].text, y).filter { pair in
            choices.contains { $0["heard"] == pair.heard && $0["written"] == pair.written }
          }
          for pair in valid { m.save(pair) }
          if m.entries[j].originalOutput == nil && y != m.entries[j].text {
            m.entries[j].originalOutput = m.entries[j].text
          }
          if valid.isEmpty && !Term.removedOnly(m.entries[j].text,y) {m.learnStyle(j,y)}
          m.entries[j].text = y
          m.saveHistory()
          m.copy(y)
          if !valid.isEmpty { m.notify("已复制，记住了 \(valid.count) 个词") }
          if m.latest?.id == id {
            m.latest?.text = y
            m.preview = y
          }
        }
        case "key", "unkey":
          guard !m.testing else { return }
          if Vault.save(a == "key" ? y : "") {
            saved = Vault.available
            if !saved { m.mode = .offline }
            m.notify(saved ? "已保存密钥" : "已移除密钥")
          } else {
            m.notify("钥匙串写入失败")
          }
      default: break
      }
    }
  }
}
