import Foundation
import NaturalLanguage

// Only these abstract signals, never free-form model instructions, can affect proofreading.
enum Tone: String, Codable, CaseIterable, Sendable {
  case concise = "精简", conversational = "口语", courteous = "礼貌", formal = "书面"
  case equivalent = "同义", uncertain = "存疑"
  var instruction:String {
    switch self {
    case .concise: return "偏好简洁直说，去掉冗余套话，不能概括或删除事实。"
    case .conversational: return "偏好自然口语，保留说话人的语气词和习惯用语。"
    case .courteous: return "偏好礼貌的请求语气，保留原来的客气措辞。"
    case .formal: return "偏好清晰的书面表达，保持原意和语气强度。"
    default: return ""
    }
  }
}

struct Expression: Codable, Identifiable {
  var id = UUID()
  var from:String
  var to:String
  var count=1
  var opening=false
  var tone:Tone?
  var accepted=false
  var active:Bool { accepted || (count>=3 && tone != .uncertain) }
  var spoken:Bool { from.isEmpty }
}

enum HabitFilter {
  static func has(_ text:String,_ pattern:String) -> Bool {
    text.range(of:pattern,options:[.regularExpression,.caseInsensitive]) != nil
  }
  static func sensitive(_ s:String)->Bool {
    has(s,#"(?:验证码|口令|密码|密钥|账号|银行|身份证|住址|地址|姓名|联系人|手机|电话|收款|转账|邮箱|订单号|患者|病历|token|secret|password|api\s*key|https?://|@|\d{5})"#)
  }
  static func candidate(_ s:String)->Bool {
    guard has(s,#"^\p{Han}{2,12}$"#), !sensitive(s),
      !has(s,#"[零〇两三四五六七八九十百千万亿年月日点时秒元块不没无未否别禁莫勿]|取消|拒绝|同意|批准|同名|删除|支付|允许|必须|可以|应该|明天|今天|昨天|下周|上线|发送|公开|私密|公司|医院|学校|先生|女士|老师"#)
    else {return false}
    let tagger=NLTagger(tagSchemes:[.nameType])
    tagger.string=s
    let range=s.startIndex..<s.endIndex
    tagger.setLanguage(.simplifiedChinese,range:range)
    var ok=true
    tagger.enumerateTags(in:range,unit:.word,scheme:.nameType,options:[.joinNames]) { tag,_ in
      if tag == .personalName || tag == .placeName || tag == .organizationName {ok=false}
      return ok
    }
    return ok
  }
  // A closed vocabulary at the network boundary only. Unknown/local terms stay local.
  static let neutral = Set("麻烦 辛苦 请 请问 帮 帮忙 帮助 替 给 让 我 你 您 咱们 我们 你们 大家 能否 能 不能 可否 能够 方便 如果 有空 抽空 抽个空 劳烦 劳驾 尽快 赶紧 抓紧 马上 立刻 尽早 稍后 等会 晚点 回头 再 先 来 去 都 也 直接 简单 具体 详细 大概 大致 大约 认真 仔细 稍微 大体 马虎 重新 一下 一遍 一眼 一点 一会 一起 一块 一定 一个 下 遍 个 次 点 小 拿 做 弄 说 说说 讲 讲讲 瞧 瞧瞧 看 看看 查 查查 检查 查看 确认 核对 核实 复核 复查 校对 校验 审核 浏览 读 过 跑 测 测试 验证 评估 试 试试 对齐 讨论 商量 聊 聊聊 沟通 同步 交流 联系 对接 整理 归纳 总结 梳理 汇总 调整 修改 改 改改 优化 完善 处理 解决 跟进 落实 搞定 安排 回复 回 反馈 告诉 通知 说明 了解 补充 发 传 提供 谢谢 感谢 多谢 感激 好 好的 行 可以 收到 明白 清楚 知道 现在 目前 当前 这个 这边 为了 把 将 在 和 跟 与 到 的 地 得 了 呢 呀 啊 啦 吧 哈 哦 吗 就 是 怎么 如何 为什么 啥 什么".split(separator:" ").map(String.init))
  static func generic(_ s:String)->Bool {
    guard candidate(s) else {return false}
    let chars=Array(s)
    var reachable=Array(repeating:false,count:chars.count+1)
    reachable[0]=true
    for i in chars.indices where reachable[i] {
      for j in i+1...min(chars.count,i+4) where neutral.contains(String(chars[i..<j])) {reachable[j]=true}
    }
    return reachable[chars.count]
  }
  static func outgoing(_ pair:Expression)->String? {
    guard !pair.spoken, generic(pair.from), generic(pair.to) else {return nil}
    return pair.from+" → "+pair.to
  }
  static func validatePayload(_ text:String)->String? {
    let parts=text.components(separatedBy:" → ")
    guard parts.count==2, parts[0] != parts[1] else {return nil}
    return outgoing(Expression(from:parts[0],to:parts[1]))
  }

  // Diff only a local fragment. Extend a deletion or insertion to a usable phrase;
  // never learn a continuation at the end of an input field.
  static func changes(_ source:String,_ target:String) -> [Expression] {
    guard source.count<=2000, target.count<=2000, !sensitive(source), !sensitive(target),
      !has(source+target,#"[\x60「」“”‘’《》"\\/@]"#) else {return []}
    let boundaries=CharacterSet(charactersIn:"，,。！？；;!?\n")
    let left=source.components(separatedBy:boundaries).filter{!$0.isEmpty}
    let right=target.components(separatedBy:boundaries).filter{!$0.isEmpty}
    guard left.count==right.count, left.count>1 else {
      return change(source,target).map{[$0]} ?? []
    }
    var result=[Expression]()
    for i in left.indices where left[i] != right[i] {
      if var item=change(left[i],right[i]), !result.contains(where:{$0.from==item.from || $0.to==item.from}) {
        item.opening = item.opening && i==0
        result.append(item)
      }
    }
    return Array(result.prefix(3))
  }
  static func change(_ source:String,_ target:String) -> Expression? {
    guard source != target, source.count<=640,target.count<=640,
      !sensitive(source),!sensitive(target),
      !has(source+target,#"[\x60「」“”‘’《》"\\/@]"#) else {return nil}
    let trim=CharacterSet(charactersIn:" \n\t。，,！!？?")
    let a=Array(source.trimmingCharacters(in:trim)), b=Array(target.trimmingCharacters(in:trim))
    guard a != b, min(a.count,b.count)>=4 else {return nil}
    var start=0, end=a.count, other=b.count
    while start<min(end,other),a[start]==b[start] {start+=1}
    if start==end || start==other {return nil}
    while end>start, other>start, a[end-1]==b[other-1] {end-=1;other-=1}
    if end-start>12 || other-start>12 {return nil}
    if min(end,other)-start<2 {
      if start>0 {start-=1}
      while min(end,other)-start<2, end<a.count {end+=1;other+=1}
      while min(end,other)-start<2, start>0 {start-=1}
    }
    let x=String(a[start..<end]),y=String(b[start..<other])
    guard start+a.count-end>=2, candidate(x),candidate(y), x != y,
      String(a).components(separatedBy:x).count==2 else {return nil}
    return Expression(from:x,to:y,opening:start==0)
  }

  static func recurring(_ text:String) -> Set<String> {
    guard !sensitive(text),text.count>=5 else {return []}
    let part=String(text.prefix(300))
    let tokenizer=NLTokenizer(unit:.word)
    tokenizer.setLanguage(.simplifiedChinese)
    tokenizer.string=part
    var prior:[Range<String.Index>]=[], result=Set<String>()
    tokenizer.enumerateTokens(in:part.startIndex..<part.endIndex){range,_ in
      if prior.last?.upperBound != range.lowerBound {prior=[]}
      prior.append(range)
      if prior.count>3 {prior.removeFirst()}
      for word in prior {
        let s=String(part[word.lowerBound..<range.upperBound])
        if (3...8).contains(s.count), s.count+2<=part.count,
          has(s,#"^\p{Han}+$"#),!has(s,#"^[的了是在和这那过个]|[的了是在和这那个]$"#) {result.insert(s)}
      }
      return result.count<90
    }
    return result
  }
}

extension Taste {
  var learned:[Expression] {expressions ?? []}
  var tone:Tone? {
    let classified=learned.filter{!$0.spoken}.compactMap(\.tone).filter{!$0.instruction.isEmpty}
    let counts=Dictionary(grouping:classified,by:{$0}).mapValues(\.count)
    guard let top=counts.values.max(),top>=3,counts.values.filter({$0==top}).count==1 else{return nil}
    return counts.first{$0.value==top}?.key
  }
  mutating func vote(_ next:Expression) {
    var list=learned
    var pair=next
    if let i=list.firstIndex(where:{$0.from==next.from && $0.to==next.to}) {
      pair=list.remove(at:i)
      pair.count=min(5,pair.count+1)
      pair.opening=pair.opening && next.opening
    } else if let i=list.firstIndex(where:{$0.to==next.from && $0.from==next.to}) {
      // A correction of our own output immediately suspends the old choice.
      pair=list.remove(at:i)
      pair.count=min(2,pair.count-1)
      pair.accepted=false
      pair.tone=nil
      if pair.count==0 {expressions=list;count+=1;return}
    }
    for i in list.indices where !list[i].spoken && list[i].from==next.from {
      list[i].count=min(list[i].count,2)
      list[i].accepted=false
    }
    list.insert(pair,at:0)
    expressions=Array(list.prefix(120))
    count+=1
  }
  func expressed(_ input:String, protecting:[String]=[]) -> String {
    guard input.count<=4000, !HabitFilter.sensitive(input),
      !HabitFilter.has(input,#"[\x60「」“”‘’《》"\\/@]|不要|禁止|不能|无需|别再|不得"#) else {return input}
    let rules=learned.filter{!$0.spoken && $0.active}.sorted{$0.from.count>$1.from.count}
    var edits:[(Range<String.Index>,String)]=[]
    for p in rules {
      guard let r=input.range(of:p.from), !input.contains(p.to) || p.from.contains(p.to),
        !p.opening || r.lowerBound==input.startIndex,
        input.range(of:p.from,range:r.upperBound..<input.endIndex)==nil,
        !edits.contains(where:{$0.0.overlaps(r)}) else {continue}
      if r.lowerBound>input.startIndex, "不无非别没未".contains(input[input.index(before:r.lowerBound)]) {continue}
      if r.upperBound<input.endIndex, "们午周月年班载级面方游".contains(input[r.upperBound]),p.from.hasSuffix("下") {continue}
      edits.append((r,p.to))
    }
    guard !edits.isEmpty else {return input}
    var out=input
    for (range,word) in edits.sorted(by:{$0.0.lowerBound>$1.0.lowerBound}) {
      out.replaceSubrange(range,with:word)
    }
    guard !protecting.contains(where:{!$0.isEmpty && input.contains($0) && !out.contains($0)}) else {return input}
    return out
  }
}
