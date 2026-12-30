import Foundation

struct NoTypePrint: Decodable {
  let model: String
  let dim: Int
  let embedding: [Float]
  static var file: URL {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("ShuoXie/voiceprint.json")
  }
  static func read(_ url: URL) throws -> [Float] {
    let info = try url.resourceValues(forKeys: [
      .fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey,
    ])
    guard info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize,
      size < 65536
    else { throw VoiceError("声纹文件格式不正确") }
    return try decode(Data(contentsOf: url))
  }
  static func decode(_ data: Data) throws -> [Float] {
    guard let p = try? JSONDecoder().decode(Self.self, from: data), p.model == "campplus_sv_zh_en",
      p.dim == 192
    else { throw VoiceError("不兼容的声纹，需要 CAM++ 192 维格式") }
    return try Speaker.normalized(p.embedding)
  }
}

// Read only the word list. Notes are untrusted, not necessarily misrecognitions.
struct NoTypeWord:Decodable {
  let word:String
  let note:String?
  static var file:URL {
    FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]
      .appendingPathComponent("ShuoXie/dictionary.json")
  }
  static func read(keeping existing:[Term]) throws -> [Term] {
    let info=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
    guard info.isRegularFile==true,info.isSymbolicLink==false,let size=info.fileSize,size<=4_000_000
      else{throw VoiceError("无法读取词典")}
    let list=try JSONDecoder().decode([Self].self,from:Data(contentsOf:file))
    guard list.count<=10000 else{throw VoiceError("词典过大")}
    return additions(list,keeping:existing)
  }
  static func trusted(_ heard:String,_ word:String)->Bool {
    // Do not turn an explanation, a short ambiguous word or a number into a rule.
    guard heard != word, (3...24).contains(heard.count), (2...24).contains(word.count) else{return false}
    if heard.range(of:#"^[a-zA-Z]+(?:[ -][a-zA-Z]+)+$"#,options:.regularExpression) != nil {
      return heard.filter(\.isLetter).lowercased()==word.lowercased() && word.count>=3
    }
    guard heard.count==word.count,
      [heard,word].allSatisfy({$0.range(of:#"^\p{Han}+$"#,options:.regularExpression) != nil}),
      zip(heard,word).filter({$0 != $1}).count==1,
      let (a,b)=zip(heard,word).first(where:{$0 != $1}),
      ![a,b].contains(where:{"不没无非是否有未勿别他她它一二三四五六七八九十百千万亿零两第东西南北大小".contains($0)})
    else{return false}
    func sound(_ text:String)->String? {
      text.applyingTransform(.mandarinToLatin,reverse:false)?
        .folding(options:.diacriticInsensitive,locale:Locale(identifier:"zh_CN"))
    }
    guard let lhs=sound(heard) else{return false}
    return lhs==sound(word)
  }
  static func additions(_ rows:[Self],keeping existing:[Term])->[Term] {
    var blocked=Set(existing.flatMap{[$0.heard.lowercased(),$0.written.lowercased()]})
    var seen=Set(existing.map{$0.written.lowercased()})
    var owners=[String:Set<String>]()
    let items=rows.compactMap{row -> (String,[String])? in
      let word=row.word.trimmingCharacters(in:.whitespacesAndNewlines)
      guard (1...100).contains(word.count),word.rangeOfCharacter(from:.controlCharacters)==nil else{return nil}
      blocked.insert(word.lowercased())
      let parts=(row.note ?? "").components(separatedBy:CharacterSet(charactersIn:"/、,，;；\n"))
        .map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty}
      for x in parts {owners[x.lowercased(),default:[]].insert(word.lowercased())}
      return (word,parts)
    }
    var additions=[Term]()
    for (word,parts) in items where seen.insert(word.lowercased()).inserted {
      let previous=additions.count
      for x in parts where !blocked.contains(x.lowercased()) && owners[x.lowercased()]?.count==1 && trusted(x,word) {
        guard !existing.contains(where:{!$0.heard.isEmpty && x.localizedCaseInsensitiveContains($0.heard) || $0.written.localizedCaseInsensitiveContains(x)}) else{continue}
        blocked.insert(x.lowercased())
        additions.append(Term(heard:x,written:word,imported:true))
      }
      if additions.count==previous {additions.append(Term(heard:"",written:word,imported:true))}
    }
    return additions
  }
}
