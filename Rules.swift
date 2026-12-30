import Foundation

struct Term: Codable, Identifiable, Equatable {
  var id = UUID()
  var heard: String
  var written: String
  var learned: Bool?
  var imported: Bool?
  var hintOnly: Bool { heard.isEmpty }
  static let initial = [
    Term(heard: "DepC", written: "DeepSeek"),
    Term(heard: "Deep Seek", written: "DeepSeek"),
    Term(heard: "Jathop", written: "GitHub"),
    Term(heard: "Git Hub", written: "GitHub"),
    Term(heard: "Hiplass", written: "Typeless"),
    Term(heard: "米欧翻译", written: "meo翻译"),
    Term(heard: "米欧语音输入", written: "meo 语音输入"),
  ]
  // Ignore pure removal of words even when punctuation or whitespace also changed.
  static func removedOnly(_ old:String,_ new:String)->Bool {
    let a=old.filter{$0.isLetter || $0.isNumber}, b=new.filter{$0.isLetter || $0.isNumber}
    guard a.count>b.count else{return false}
    var rest=b[...]
    for c in a where rest.first==c {rest.removeFirst()}
    return rest.isEmpty
  }
  // Keep a corporate name intact: a correction inside a province name must never
  // become a free-standing replacement of the province, or of a single Han glyph.
  private static func organization(_ old:String,_ new:String)->Term? {
    guard old.count==new.count,old.count<=512,
      let re=try? NSRegularExpression(pattern:#"\p{Han}{2,32}?(?:有限责任公司|股份有限公司|有限公司|集团公司)"#) else{return nil}
    let range=NSRange(new.startIndex...,in:new)
    for hit in re.matches(in:new,range:range) {
      guard let r=Range(hit.range,in:new),let before=Range(hit.range,in:old) else{continue}
      var lhs=String(old[before]),rhs=String(new[r])
      for verb in ["请转给","请发给","公司名称是","公司全称是","公司是","发给","转给","来自","我在","叫做","联系"] where lhs.hasPrefix(verb) && rhs.hasPrefix(verb) {
        lhs.removeFirst(verb.count);rhs.removeFirst(verb.count);break
      }
      guard (6...36).contains(rhs.count),lhs.count==rhs.count,
        lhs.range(of:#"^\p{Han}+(?:有限公司|有限责任公司|集团公司)$"#,options:.regularExpression) != nil,
        zip(lhs,rhs).filter({$0 != $1}).count==1,
        old.replacingOccurrences(of:lhs,with:rhs)==new else{continue}
      return Term(heard:lhs,written:rhs)
    }
    return nil
  }
  // Group consecutive edits. Never turn a single Han character into a global rule.
  static func suggestions(_ old: String, _ new: String) -> [Term] {
    guard old != new, old.count <= 512, new.count <= 512, !removedOnly(old,new) else { return [] }
    if let company=organization(old,new){return [company]}
    let a = Array(old), b = Array(new)
    var words = [Range<Int>]()
    new.enumerateSubstrings(in: new.startIndex..<new.endIndex,options:.byWords) { _, range, _, _ in
      let start = new.distance(from:new.startIndex,to:range.lowerBound)
      let end = new.distance(from:new.startIndex,to:range.upperBound)
      if (2...12).contains(end-start) { words.append(start..<end) }
    }
    let changes = b.difference(from: a)
    guard changes.count <= 96 else { return [] }
    var removed = Set<Int>(), added = Set<Int>()
    for change in changes {
      switch change {
      case let .remove(i, _, _): removed.insert(i)
      case let .insert(j, _, _): added.insert(j)
      }
    }
    var i = 0, j = 0, pairs = [Term]()
    func han(_ c: Character) -> Bool { String(c).range(of: #"^\p{Han}$"#, options: .regularExpression) != nil }
    while i < a.count || j < b.count {
      if !removed.contains(i), !added.contains(j) { i += 1; j += 1; continue }
      let left = i, right = j
      while removed.contains(i) { i += 1 }
      while added.contains(j) { j += 1 }
      guard i > left, j > right else { continue }
      var x = String(a[left..<i]), y = String(b[right..<j])
      if ["他","她","它","你","我","您","是","不","没","无","有"].contains(x) ||
         ["他","她","它","你","我","您","是","不","没","无","有"].contains(y) { continue }
      if let word = words.first(where: { $0.contains(right) && $0.contains(j-1) }),
        left >= right-word.lowerBound, i+word.upperBound-j <= a.count,
        a[(left-right+word.lowerBound)..<left].elementsEqual(b[word.lowerBound..<right]),
        a[i..<(i+word.upperBound-j)].elementsEqual(b[j..<word.upperBound]) {
        x = String(a[(left-right+word.lowerBound)..<(i+word.upperBound-j)])
        y = String(b[word])
      }
      if x.count == 1 || y.count == 1 {
        if i < a.count, j < b.count, !removed.contains(i), !added.contains(j), a[i] == b[j], han(a[i]) {
          x.append(a[i]); y.append(b[j])
        } else if left > 0, right > 0, a[left-1] == b[right-1], han(a[left-1]) {
          x = String(a[left-1]) + x; y = String(b[right-1]) + y
        } else { continue }
      }
      // Keep the object in ambiguous photo phrases instead of teaching 进修 → 精修 everywhere.
      if ["进修","金修","精休","精秀"].contains(x), y == "精修" {
        let suffix = ["重构图","照片","原图","图","人像","成片","底片","大图"].first {
          a[left...].starts(with: x + $0) && b[right...].starts(with: y + $0)
        }
        guard let suffix else { continue }
        x += suffix; y += suffix
      }
      let valid = #"^[\p{Han}A-Za-z]{2,20}$"#
      guard [x,y].allSatisfy({ $0.range(of: valid, options:.regularExpression) != nil }),
        x != y, !pairs.contains(where: { $0.heard == x && $0.written == y }) else { continue }
      pairs.append(Term(heard: x, written: y))
    }
    return Array(pairs.filter { p in
      !pairs.contains(where: { $0.heard == p.heard && $0.written != p.written })
    }.prefix(6))
  }
  // Only learn small, stable, same-sounding replacements. Rewrites and continuation are ignored.
  static func automatic(_ old: String, _ new: String, known: [Term]) -> [Term] {
    guard old != new, old.count == new.count, (3...512).contains(old.count),
      zip(old,new).filter({$0 != $1}).count <= min(5,max(1,old.count/3)),
      Format.safe(new,for:old,terms:known) else { return [] }
    func sound(_ value:String) -> String? {
      value.applyingTransform(.mandarinToLatin, reverse:false)?
        .folding(options:.diacriticInsensitive,locale:Locale(identifier:"zh_CN"))
        .lowercased().replacingOccurrences(of:#"(in|en|an)g\b"#,with:"$1",options:.regularExpression)
        .replacingOccurrences(of:#"\b([zcs])h"#,with:"$1",options:.regularExpression)
    }
    if let name=organization(old,new) {
      guard !known.contains(where:{$0.heard==name.heard || $0.written==name.heard}),
        let (a,b)=zip(name.heard,name.written).first(where:{$0 != $1}),
        ![a,b].contains(where:{"一二三四五六七八九十百千万亿零〇两第东西南北新老大小".contains($0)}),
        let l=sound(String(a)),let r=sound(String(b)),min(l.count,r.count)>=2,
        l==r || l+"n"==r || r+"n"==l || l+"ng"==r || r+"ng"==l else{return []}
      return [Term(heard:name.heard,written:name.written,learned:true)]
    }
    let eligible = suggestions(old,new).filter { t in
      guard !known.contains(where: { $0.heard == t.heard || $0.written == t.heard }),
        t.heard.range(of:#"^\p{Han}{2,8}$"#, options:.regularExpression) != nil,
        t.written.range(of:#"^\p{Han}{2,8}$"#, options:.regularExpression) != nil,
        let lhs = sound(t.heard), let rhs = sound(t.written), lhs == rhs else { return false }
      return true
    }
    guard !eligible.isEmpty, eligible.count <= 3,
      eligible.reduce(old, { $0.replacingOccurrences(of:$1.heard,with:$1.written) }) == new
    else { return [] }
    return eligible.map { Term(heard:$0.heard,written:$0.written,learned:true) }
  }
}

enum MixedSpeech {
  static let core = ["DeepSeek","GitHub","Codex","ChatGPT","Claude","OpenAI","noType","Typeless","API","UI","UX","macOS","iOS","Windows"]
  static let groups = ["Chat GPT":"ChatGPT","Open AI":"OpenAI","Deep Seek":"DeepSeek","Git Hub":"GitHub","Type Script":"TypeScript","Java Script":"JavaScript","Swift UI":"SwiftUI","Web View":"WebView","Mac OS":"macOS","VS Code":"VS Code","I OS":"iOS","Code X":"Codex"]
  static let protected = #"(?i)(?:[a-z][a-z0-9+.-]*://|www\.)[a-z0-9:/?&=+._~#%@-]+|[a-z0-9._%+-]+@[a-z0-9.-]+|\x60[^\x60\n]*\x60|(?:[a-z0-9_-]+[./])[a-z0-9_./-]+"#
  static func identifiers(_ text:String) -> [String] {
    guard let re=try? NSRegularExpression(pattern:protected) else {return []}
    let ns=text as NSString
    return re.matches(in:text,range:NSRange(location:0,length:ns.length)).map{ns.substring(with:$0.range)}
  }
  static func normalize(_ input:String, terms:[Term], hints:[String]) -> String {
    guard input.range(of:#"[a-zA-Z]"#,options:.regularExpression) != nil,
          input.range(of:#"\p{Han}"#,options:.regularExpression) != nil else {return Format.normalize(input,terms)}
    var forms=groups
    for word in core + ["AI","SDK","SQL","CRM","JSON","HTML","PDF","GPT","VSCode","TypeScript","SwiftUI","JavaScript","WebView","OAuth","Android","Photoshop","Lightroom"] + hints {
      guard word.range(of:#"^[A-Za-z][A-Za-z0-9]{1,29}$"#,options:.regularExpression) != nil,
        word.contains(where:{$0.isUppercase}) else {continue}
      forms[word]=word
      if word.count<=5 && word.uppercased()==word {forms[word.map(String.init).joined(separator:" ")]=word}
    }
    var known=Set(terms.map{$0.heard.lowercased()})
    var rules=terms
    for term in terms where !term.hintOnly && term.written.allSatisfy({$0.isASCII && $0.isLetter}) && !term.written.isEmpty {
      if known.insert(term.written.lowercased()).inserted {rules.append(Term(heard:term.written,written:term.written))}
    }
    for key in forms.keys.sorted() where known.insert(key.lowercased()).inserted {
      rules.append(Term(heard:key,written:forms[key]!))
    }
    // Keep URLs, paths, mailboxes, inline code and case-sensitive IDs verbatim.
    let ns=input as NSString
    let re=try! NSRegularExpression(pattern:protected)
    var masked=input
    let tokens=re.matches(in:input,range:NSRange(location:0,length:ns.length))
    guard !input.contains("\u{E001}") else {return input}
    for (index,t) in tokens.enumerated().reversed() {
      masked=(masked as NSString).replacingCharacters(in:t.range,with:"\u{E001}\(index)\u{E001}")
    }
    if !terms.contains(where:{$0.heard.lowercased().contains("chatgp") || $0.written.lowercased().contains("chatgpe")}) {
      masked=masked.replacingOccurrences(of:#"(?i)(用|让|打开|询问|接入|调用|交给)\s*chat\s*gp[e迪](?=\s*(整理|生成|翻译|写|总结|处理|校对|回答|改写|的|接口|模型))"#,with:"$1ChatGPT",options:.regularExpression)
    }
    var text=Format.normalize(masked,rules)
    for (index,t) in tokens.enumerated() {
      text=text.replacingOccurrences(of:"\u{E001}\(index)\u{E001}",with:ns.substring(with:t.range))
    }
    return text
  }
}

enum Format {
  // Soft hints for the next on-device transcription. Repetitions in one utterance count once.
  static func frequentTerms(_ lines:[String]) -> [String] {
    var counts = [String:Int]()
    for line in lines {
      var seen = Set<String>()
      line.enumerateSubstrings(in:line.startIndex..<line.endIndex,options:.byWords) { word,_,_,_ in
        guard let word, word.range(of:#"^(?:\p{Han}{3,7}|[A-Z][A-Za-z]{2,20})$"#,options:.regularExpression) != nil else { return }
        seen.insert(word)
      }
      for word in seen { counts[word,default:0] += 1 }
    }
    return Array(counts.filter { $0.value >= 3 }.keys.sorted {
      counts[$0] == counts[$1] ? $0 < $1 : counts[$0]! > counts[$1]!
    }.prefix(16))
  }
  static func normalize(_ raw: String, _ terms: [Term]) -> String {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
      .replacingOccurrences(of: #"[ \t]+(?=[，。！？；：、])"#, with: "", options: .regularExpression)
      .replacingOccurrences(
        of: #"(?<=[，。！？、]) +(?=\p{Han})"#, with: "", options: .regularExpression)
    let sorted = terms.filter { !$0.heard.isEmpty }.sorted { $0.heard.count > $1.heard.count }
    if !sorted.isEmpty {
      let pieces = sorted.map { term in
        let literal = NSRegularExpression.escapedPattern(for: term.heard)
        let head = term.heard.first?.isASCII == true ? "(?<![A-Za-z0-9_])" : ""
        let tail = term.heard.last?.isASCII == true ? "(?![A-Za-z0-9_])" : ""
        return head + literal + tail
      }
      if let regex = try? NSRegularExpression(
        pattern: pieces.joined(separator: "|"), options: .caseInsensitive)
      {
        let s = text as NSString
        let out = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(location: 0, length: s.length))
          .reversed()
        {
          if let rule = sorted.first(where: {
            $0.heard.caseInsensitiveCompare(s.substring(with: match.range)) == .orderedSame
          }) {
            out.replaceCharacters(in: match.range, with: rule.written)
          }
        }
        text = out as String
      }
    }
    text = text.replacingOccurrences(
      of: #"(?<=\p{Han})(?=[A-Za-z])|(?<=[A-Za-z])(?=\p{Han})"#, with: " ",
      options: .regularExpression)
    return text.replacingOccurrences(of: "meo 翻译", with: "meo翻译")
  }
  // Only disambiguate complete phrases with strong context. Never replace 进修 in isolation.
  static let contextual: [(String, String)] = [
    (#"(?:金修|精休|精秀|进修)(?=原图|重构图|照片|人像(?!摄影)|成片|大图|底片|图(?!书|形|像处理|片处理))"#, "精修"),
    (#"(?<=智能)就错(?=功能|结合|系统|模型|模式|，|。|$)"#, "纠错"),
    (#"(?<=同音字)(?:静音字|近因字|近阴字)"#, "近音字"),
    (#"(?<=同音字、)(?:静音字|近因字|近阴字)"#, "近音字"),
    (#"(?<=软件)开原(?=项目|协议|代码)"#, "开源"),
    (#"(?<=代码)合并请球"#, "合并请求"),
    (#"(?<=语音)输人(?=法|框|软件)"#, "输入"),
    (#"(?<=会议)记要(?=发给|整理|文档)"#, "纪要")
  ]
  static func proofread(_ text: String, terms: [Term]) -> String {
    guard text.count <= 4000 else { return text }
    var output = text
    for (pattern, word) in contextual {
      let result = output.replacingOccurrences(of: pattern, with: word, options: .regularExpression)
      if result != output && !terms.contains(where: { !$0.hintOnly && output.contains($0.written) && !result.contains($0.written) }) {
        output = result
      }
    }
    return output
  }
  static func needsHelp(_ text: String) -> Bool {
    guard text.count > 3 else { return false }
    return text.count >= 16
      || (text.count >= 8 && text.range(of: #"\p{Han}.*[a-zA-Z0-9，,、]"#, options: .regularExpression) != nil)
      || contextual.contains(where: { text.range(of: $0.0, options: .regularExpression) != nil })
      || ["不对", "改口", "我是说", "说错了", "我的意思是", "呃", "嗯嗯", "那个那个", "第一，", "第二，", "不，改", "重新说"]
        .contains(where: text.contains)
      || text.range(of: #"([\p{Han}]{2,6})[，, ]?\1"#, options: .regularExpression) != nil
  }
  static func matches(_ pattern: String, _ text: String) -> [String] {
    guard let re = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else {
      return []
    }
    let s = text as NSString
    return re.matches(in: text, range: NSRange(location: 0, length: s.length)).map {
      s.substring(with: $0.range).lowercased()
    }
  }
  static func safe(_ candidate: String, for original: String, terms: [Term]) -> Bool {
    let text = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
    guard MixedSpeech.identifiers(original)==MixedSpeech.identifiers(text) else { return false }
    guard !text.isEmpty, text.count <= original.count * 2 + 10, text.count * 3 >= original.count
    else { return false }
    for rule in [
      #"\d+(?:[.:\-]\d+)*%?"#, #"[A-Za-z][A-Za-z0-9._+-]*"#,
      #"不要|不含|不准|不许|不能|未经|未能|不再|禁止|别发|不需要|没有|尚未|不可以|不是|不做|不发|无须|无需|不得|不必|取消|拒绝|暂不|不|没|未"#,
    ] {
      let a = matches(rule, original.replacingOccurrences(of: "不对", with: ""))
      let b = matches(rule, text.replacingOccurrences(of: "不对", with: ""))
      if a != b { return false }
    }
    // Keep spoken quantities with their units, including Chinese numerals.
    let quantity = #"[零〇一二两三四五六七八九十百千万亿]+(?:张|个|次|天|年|月|日|点|份|元|条|台|套|件|小时|分钟|秒|万|亿)"#
    if matches(quantity, original) != matches(quantity, text) { return false }
    // A value with the wrong unit is not the same amount.
    let measure = #"\d+(?:\.\d+)?\s*(?:万亿|万元|亿元|毫秒|分钟|小时|公斤|千克|公里|厘米|毫米|平方米|百分比|元|块|角|分|秒|折|万|亿|吨|米|克|天|周|月|年|张|份|台|个|次|%|％)"#
    func amounts(_ value:String) -> [String] {
      matches(measure,value).map { $0.filter{!$0.isWhitespace}.replacingOccurrences(of:"％",with:"%") }
    }
    if amounts(original) != amounts(text) { return false }
    for item in terms where !item.hintOnly && original.contains(item.written) && !text.contains(item.written) {
      return false
    }
    let a = Set(original.filter { $0.isLetter })
    let b = Set(text.filter { $0.isLetter })
    return b.subtracting(a).count <= max(3, a.count / 4)
  }
}
