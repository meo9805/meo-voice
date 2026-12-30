import Foundation

// App identifiers and learned habits stay on device. Only the chosen writing style
// and public industry labels can travel with a proofreading request.
enum Field: String, CaseIterable, Codable {
  case photo = "摄影修图"
  case media = "短视频直播"
  case code = "软件开发"
  case product = "产品设计"
  case sales = "销售运营"
  case people = "招聘人事"
  case finance = "财务商务"
  case teaching = "教育培训"
  var words: [String] {
    let text: String
    switch self {
    case .photo:
      text =
        "精修图 精修 重构图 底片 原片 原图 小样 样片 成片 调色 曝光 过曝 白平衡 高光 饱和度 蒙版 锐化 景深 人像 Lightroom Photoshop RAW 108MP"
    case .media:
      text = "口播 分镜 运镜 混剪 场控 直播间 短剧 达人 投流 投产比 完播率 转化率 千川 星图 抖音 小红书 选题 脚本 起号 复盘 GMV ROI MCN"
    case .code:
      text =
        "Codex Claude DeepSeek GitHub SwiftUI TypeScript Python JavaScript WebView API JSON OAuth SQL 代码库 合并请求 回滚 重构 接口 前端 后端 缓存 提交 部署"
    case .product: text = "交互 动效 组件 线框图 原型 设计稿 图标 布局 验收 需求 文案 迭代 看板 用户体验 可用性 Figma UI UX PRD"
    case .sales: text = "销售漏斗 线索 转化 复购 客单价 跟进 私域 企微 企业微信 回款 获客 成交 续费 售后 触达 留资 商机 客户关系管理 CRM SaaS"
    case .people: text = "入职 试用期 转正 社保 公积金 面试 岗位 职级 背调 薪酬 绩效 候选人 人事 招聘 离职 劳动合同 HRBP"
    case .finance: text = "增值税 进项税 销项税 应收 应付 发票 税率 对账 结算 成本 毛利 报销 凭证 净利润 不含税 现金流 预算"
    case .teaching: text = "教研 课件 课程大纲 学员 讲义 课时 排课 班主任 公开课 直播课 课后作业 结课 培训 实训 招生 职业技能"
    }
    return text.split(separator: " ").map(String.init)
  }
  var fixes: [Term] {
    let pairs: [(String, String)]
    switch self {
    case .photo: pairs = [("暴光补偿", "曝光补偿"), ("白平横", "白平衡"), ("人像磨批", "人像磨皮")]
    case .media: pairs = [("完播绿", "完播率"), ("千穿投流", "千川投流"), ("口波稿", "口播稿")]
    case .code: pairs = [("合并请球", "合并请求"), ("代码从构", "代码重构"), ("前端组建库", "前端组件库")]
    case .product: pairs = [("交互原形", "交互原型"), ("设计搞", "设计稿")]
    case .sales: pairs = [("客单架", "客单价"), ("获客成奔", "获客成本")]
    case .people: pairs = [("试用其", "试用期"), ("公积今", "公积金")]
    case .finance: pairs = [("增值睡", "增值税"), ("进项睡", "进项税")]
    case .teaching: pairs = [("课程大刚", "课程大纲"), ("课后作页", "课后作业")]
    }
    return pairs.map { Term(heard: $0.0, written: $0.1) }
  }
}

struct AppRule: Codable {
  var name: String
  var style = ""
  var field = ""
  var localOnly = false
}
struct Taste: Codable {
  var expressions:[Expression]?
  var appName:String?
  var phrasing:[String:Int]?
  // v1.6 persisted only the left side of each vote. Recover it once, on upgrade.
  mutating func migrateLegacy() {
    guard let prior=phrasing else {return}
    let legacy=["请帮我":"帮我","麻烦你":"请你","我们":"咱们","看一下":"看下","确认一下":"确认下",
      "检查一下":"检查下","处理一下":"处理下","调整一下":"调整下","整理一下":"整理下",
      "发给我":"发我","稍等一下":"稍等","谢谢你":"谢谢"]
    var list=learned
    for (word,score) in prior where score != 0 {
      guard let other=legacy[word] else {continue}
      list.append(Expression(from:score>0 ? word:other,to:score>0 ? other:word,count:abs(score)))
    }
    expressions=list
    phrasing=nil
  }
  var end = 0
  var paragraphs = 0
  var lists = 0
  var count = 0
  static func bounded(_ n: Int) -> Int { max(-5, min(5, n)) }
  static func dot(_ text: String) -> Bool { text.hasSuffix("。") || text.hasSuffix(".") }
  static func bullet(_ text: String) -> Bool {
    text.split(separator: "\n").filter { $0.hasPrefix("- ") || $0.hasPrefix("• ") }.count >= 2
  }
  mutating func observe(_ old: String, _ new: String) {
    let a = old.trimmingCharacters(in: .whitespacesAndNewlines)
    let b = new.trimmingCharacters(in: .whitespacesAndNewlines)
    let pairs=HabitFilter.changes(a,b)
    if !pairs.isEmpty {
      let original=count
      for pair in pairs {self.vote(pair)}
      count=original+1
      return
    }
    guard a != b, !b.isEmpty, a.count <= 2000,
      a.filter({ $0.isLetter || $0.isNumber }) == b.filter({ $0.isLetter || $0.isNumber })
    else { return }
    func vote(_ before: Bool, _ after: Bool) -> Int { before == after ? 0 : (after ? 1 : -1) }
    let p = vote(a.contains("\n"), b.contains("\n"))
    let l = vote(Self.bullet(a), Self.bullet(b))
    let d = vote(Self.dot(a), Self.dot(b))
    guard p != 0 || l != 0 || d != 0 else { return }
    paragraphs = Self.bounded(paragraphs + p)
    lists = Self.bounded(lists + l)
    end = Self.bounded(end + d)
    count += 1
  }
  var signals: [String] {
    var out = [String]()
    if let tone {out.append("偏好"+tone.rawValue)}
    let live=learned.filter{$0.active && !$0.spoken}
    if !live.isEmpty {out.append("\(live.count) 条表达")}
    let words=learned.filter{$0.spoken}.count
    if words>0 {out.append("\(words) 个常说短语")}
    if abs(end) >= 3 { out.append(end < 0 ? "短句不用句号" : "短句保留句号") }
    if abs(paragraphs) >= 3 { out.append(paragraphs < 0 ? "紧凑段落" : "按句分段") }
    if abs(lists) >= 3 { out.append(lists < 0 ? "连续叙述" : "多项分点") }
    return out
  }
}
struct VoiceProfile: Codable {
  var analyze:Bool?
  var mixed: Bool?
  var semantic:Bool {
    return analyze ?? false
  }
  func preference(_ key:String) -> Tone? {
    adapt && semantic ? tastes[key]?.tone : nil
  }
  func familiar(_ key:String)->[String] {
    guard adapt,let taste=tastes[key] else{return []}
    return taste.learned.filter{$0.active}.map(\.to)
  }
  func preferredWords(_ key:String)->[String] {
    guard adapt,let taste=tastes[key] else{return []}
    return taste.learned.filter{$0.active && !$0.spoken}.map(\.to)
  }
  var bilingual:Bool {mixed ?? true}
  var adapt = true
  var byApp = true
  var autoParagraphs = true
  var minutes = 15
  var fields = [Field]()
  var jargon = [String]()
  var rules = [String: AppRule]()
  var tastes = [String: Taste]()
  static let suggested = [
    "com.openai.codex": "Codex", "com.microsoft.VSCode": "Visual Studio Code",
    "com.tencent.xinWeChat": "微信", "com.apple.MobileSMS": "信息",
    "com.alibaba.DingTalkMac": "钉钉", "com.apple.mail": "邮件", "com.apple.Notes": "备忘录",
    "com.apple.TextEdit": "文本编辑",
  ]
  static func preset(_ id: String) -> Writing? {
    switch id {
    case "com.openai.codex", "com.microsoft.VSCode", "com.apple.dt.Xcode": return .technical
    case "com.tencent.xinWeChat", "com.apple.MobileSMS", "com.tinyspeck.slackmacgap": return .chat
    case "com.apple.mail", "com.microsoft.Outlook": return .business
    default: return nil
    }
  }
  func domains(_ app: String) -> [Field] {
    if let key = rules[app]?.field {
      if key == "无" { return [] }
      if let field = Field(rawValue: key) { return [field] }
    }
    return fields
  }
  func style(_ app: String, base: Writing) -> Writing {
    if let raw = rules[app]?.style {
      if raw == "全局" { return base }
      if let choice = Writing(rawValue: raw) { return choice }
    }
    if adapt && (tastes[app]?.lists ?? 0) >= 3 { return .list }
    if adapt && (tastes[app]?.lists ?? 0) <= -3 && base == .list { return .natural }
    return (byApp && base == .natural ? Self.preset(app) : nil) ?? base
  }
  func hints(_ app: String, terms: [Term], frequent: [String]) -> [String] {
    let packs = domains(app).map(\.words)
    let fieldWords = (0..<24).flatMap { n in packs.compactMap { n < $0.count ? $0[n] : nil } }
    var seen = Set<String>()
    let personal=terms.filter{$0.imported != true}.map(\.written)
    let imported=terms.filter{$0.imported == true}.map(\.written)
    var all = Array(personal.prefix(40))
    all += jargon.prefix(32)
    all += familiar(app).prefix(16)
    all += frequent.prefix(12)
    if bilingual { all += MixedSpeech.core }
    all += fieldWords
    all += personal.dropFirst(40)
    // Reserve room for rotating local hints without crowding out personal terms.
    if !imported.isEmpty {
      let start=Int(Date().timeIntervalSince1970/30)*31 % imported.count
      let rotated=Array(imported[start...])+Array(imported[..<start])
      all.insert(contentsOf:rotated,at:min(84,all.count))
    }
    all += jargon.dropFirst(32)
    return Array(all.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }.prefix(128))
  }
  func apply(_ input: String, app: String, style: Writing, terms:[Term]=[]) -> String {
    let taste = adapt ? tastes[app] : nil
    var text = taste?.expressed(input,protecting:jargon+terms.filter{!$0.hintOnly}.map(\.written)) ?? input
    if text.count <= 80 && !text.contains("\n") {
      if ((taste?.end ?? 0) <= -3 || (style == .chat && (taste?.end ?? 0) < 3))
        && text.hasSuffix("。") && text.count > 1
      {
        text.removeLast()
      }
      if (taste?.end ?? 0) >= 3, let last = text.last, last.isLetter && !last.isASCII {
        text.append("。")
      }
    }
    if autoParagraphs && !text.contains("\n") && (taste?.paragraphs ?? 0) > -3 {
      let width = (taste?.paragraphs ?? 0) >= 3 ? 42 : 126
      if text.count > width + 30 {
        text = Passage.blocks(text, width: width).joined(separator: "\n\n")
      }
    }
    return text
  }
}

enum Passage {
  // Preserve each character exactly once, even with no ASR punctuation.
  static func blocks(_ text: String, width: Int) -> [String] {
    var parts = [String]()
    var current = ""
    var length = 0
    for ch in text {
      current.append(ch)
      length += 1
      if ch == "\n" || (length >= width && "。！？；!?".contains(ch))
        || (length >= width * 2 && "，,".contains(ch))
      {
        parts.append(current)
        length = 0
        current = ""
      }
    }
    if !current.isEmpty { parts.append(current) }
    return parts
  }
  static func pieces(_ text: String) -> [String] {
    guard text.count > 260 else { return [text] }
    var parts = [String]()
    var start = text.startIndex
    while start < text.endIndex {
      let edge = text.index(start, offsetBy: 260, limitedBy: text.endIndex) ?? text.endIndex
      if edge == text.endIndex {
        parts.append(String(text[start...]))
        break
      }
      let lower = text.index(start, offsetBy: 125)
      let window = text[lower..<edge]
      let cut =
        window.lastIndex(where: { "。？！；!?\n".contains($0) })
        ?? window.lastIndex(where: { "，, ".contains($0) })
      var stop = cut.map { text.index(after: $0) } ?? edge
      while stop < text.endIndex, text[stop].isASCII && !text[stop].isWhitespace,
        text[text.index(before: stop)].isASCII && !text[text.index(before: stop)].isWhitespace
      {
        stop = text.index(after: stop)
      }
      parts.append(String(text[start..<stop]))
      start = stop
    }
    return parts
  }
}
