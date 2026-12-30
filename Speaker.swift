import AVFoundation
import CryptoKit
import Foundation
import Security
import Speech

enum VoiceVault {
  static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "org.meovoice.desktop")
        + ".speaker", kSecAttrAccount as String: "local-speaker",
    ]
  }
  static var exists: Bool { SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess }
  static func read() -> Data? {
    var q = query
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess else { return nil }
    return item as? Data
  }
  static func save(_ data: Data) throws {
    let attr = [kSecValueData as String: data]
    let status = SecItemUpdate(query as CFDictionary, attr as CFDictionary)
    if status == errSecSuccess { return }
    var q = query
    q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    q[kSecValueData as String] = data
    guard status == errSecItemNotFound, SecItemAdd(q as CFDictionary, nil) == errSecSuccess else {
      throw VoiceError("无法保存声纹，请检查本机钥匙串。")
    }
  }
  static func delete() throws {
    let status = SecItemDelete(query as CFDictionary)
    guard status == errSecSuccess || status == errSecItemNotFound else { throw VoiceError("删除失败") }
  }
}

// All matching stays on this serial executor. No raw audio is persisted.
actor Speaker {
  static let shared = Speaker()
  private var segmenter:UnsafeMutablePointer<MeoTurns>?
  deinit {meoCloseTurns(segmenter)}
  static let folder = FileManager.default.urls(
    for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(
      Bundle.main.bundleIdentifier ?? "org.meovoice.desktop")
  static let model =
    Bundle.main.url(forResource: "voice", withExtension: "onnx")
    ?? folder.appendingPathComponent("voice.onnx")

  static let expected = "53cab20ba8f2eb2f6e2d89ecc18e88ef3222169b61b4419cbc13666744a4574b"
  static func authentic(_ data: Data) -> Bool {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == expected
  }
  static func store(_ data: Data, _ file: URL) throws {
    let fm = FileManager.default
    try fm.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path)
    try data.write(to: file, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    var v = URLResourceValues()
    v.isExcludedFromBackup = true
    var dst = file
    try? dst.setResourceValues(v)
  }
  func install() async throws {
    let url = URL(
      string:
        "https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/3dspeaker_speech_campplus_sv_zh_en_16k-common_advanced.onnx"
    )!
    let (file, response) = try await URLSession.shared.download(from: url)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw VoiceError("模型下载失败") }
    let data = try Data(contentsOf: file)
    guard Self.authentic(data) else { throw VoiceError("模型校验失败") }
    try Self.store(data, Self.model)
  }
  private var extractor: OpaquePointer?
  func prepare() throws -> OpaquePointer {
    if let extractor { return extractor }
    guard let data = try? Data(contentsOf: Self.model), Self.authentic(data) else {
      throw VoiceError("请重新下载声纹模型")
    }
    let p = Self.model.path.withCString { path in
      "cpu".withCString { provider in
        var config = SherpaOnnxSpeakerEmbeddingExtractorConfig(
          model: path, num_threads: 2, debug: 0, provider: provider)
        return SherpaOnnxCreateSpeakerEmbeddingExtractor(&config)
      }
    }
    guard let p else { throw VoiceError("声纹模型加载失败") }
    extractor = p
    return p
  }
  func warmUp() { _ = try? prepare() }
  func vector(_ audio: [Float]) throws -> [Float] {
    let ex = try prepare()
    guard let stream = SherpaOnnxSpeakerEmbeddingExtractorCreateStream(ex) else {
      throw VoiceError("声纹分析失败")
    }
    defer { SherpaOnnxDestroyOnlineStream(stream) }
    SherpaOnnxOnlineStreamAcceptWaveform(stream, 16000, audio, Int32(audio.count))
    SherpaOnnxOnlineStreamInputFinished(stream)
    guard SherpaOnnxSpeakerEmbeddingExtractorIsReady(ex, stream) != 0,
      let v = SherpaOnnxSpeakerEmbeddingExtractorComputeEmbedding(ex, stream)
    else { throw VoiceError("声音太短，请多说几秒") }
    defer { SherpaOnnxSpeakerEmbeddingExtractorDestroyEmbedding(v) }
    let raw = Array(
      UnsafeBufferPointer(start: v, count: Int(SherpaOnnxSpeakerEmbeddingExtractorDim(ex))))
    return try Self.normalized(raw)
  }
  static func normalized(_ raw: [Float]) throws -> [Float] {
    let length = sqrt(raw.reduce(Float(0)) { $0 + $1 * $1 })
    guard raw.count == 192, length.isFinite, length > 0.001 else { throw VoiceError("无效声纹，请重新录入") }
    return raw.map { $0 / length }
  }
  static func similarity(_ a: [Float], _ b: [Float]) -> Float {
    zip(a, b).reduce(Float(0)) { $0 + $1.0 * $1.1 }
  }

  // 20 ms frames, skip silence, keep short transitions. Check overlapping windows.
  func windows(_ raw: [Float], enrolling: Bool) throws -> [[Float]] {
    let frames = stride(from: 0, to: raw.count - 319, by: 320).map { start in
      raw[start..<start + 320].reduce(Float(0)) { $0 + $1 * $1 } / 320
    }
    let threshold = max(0.000006, (frames.max() ?? 0) * 0.001)
    let voiced = frames.indices.filter { frames[$0] >= threshold }
    guard voiced.count >= (enrolling ? 150 : 42) else {
      throw VoiceError(enrolling ? "有效声音太短，请连续朗读整段" : "声音太短或太轻，未输入")
    }
    var samples = [Float]()
    for i in frames.indices
    where frames[max(0, i - 2)...min(i + 2, frames.count - 1)].contains(where: { $0 >= threshold })
    {
      samples.append(contentsOf: raw[i * 320..<(i + 1) * 320])
    }
    let width = min(32000, samples.count)
    let count = max(1, Int(ceil(Double(samples.count - width) / 16000)) + 1)
    var vectors = [[Float]]()
    for i in 0..<count {
      try Task.checkCancellation()
      let start = (samples.count - width) * i / max(1, count - 1)
      vectors.append(try vector(Array(samples[start..<start + width])))
    }
    return vectors
  }
  func enroll(_ samples: [Float]) throws -> [Float] {
    let vs = try windows(samples, enrolling: true)
    let center = try Self.normalized(
      vs.reduce([Float](repeating: 0, count: 192)) { zip($0, $1).map(+) })
    guard vs.allSatisfy({ Self.similarity($0, center) >= 0.60 }) else {
      throw VoiceError("声音不一致，请在安静环境重新录入")
    }
    return center
  }
  #if SPEAKER_TEST
  func scores(_ samples: [Float], _ profile: [Float]) throws -> [Float] {
    var split = SpeakerFrames()
    return try split.add(samples, finish: true).map { Self.similarity(try vector($0),profile) }
  }
  #endif
  static func accepts(_ scores: [Float], strict: Bool) -> Bool {
    guard !scores.isEmpty, scores.allSatisfy({ $0.isFinite && $0 >= (strict ? 0.56 : 0.45) }) else {
      return false
    }
    return scores.reduce(0, +) / Float(scores.count) >= (strict ? 0.62 : 0.50)
  }
}

#if SPEAKER_TEST
// Baseline used only by the comparison harness for the previous all-or-nothing policy.
struct SpeakerFrames {
  private var remainder = [Float]()
  private var samples = [Float]()
  private var added = 0
  private var first = true
  private var loud = 0
  private var hang = 0
  mutating func add(_ pcm: [Float], finish: Bool = false) throws -> [[Float]] {
    var windows = [[Float]]()
    remainder.append(contentsOf: pcm)
    let count = remainder.count / 320
    for i in 0..<count {
      let frame = remainder[i * 320..<(i + 1) * 320]
      if frame.reduce(Float(0), { $0 + $1 * $1 }) > 0.00192 {
        hang = 4
        loud += 1
      }
      guard hang > 0 else { continue }
      hang -= 1
      samples.append(contentsOf: frame)
      added += 320
      if samples.count == 51200 {
        windows.append(samples)
        samples = Array(samples.suffix(25600))
        added = 0
        first = false
      }
    }
    remainder.removeFirst(count * 320)
    if finish {
      guard loud >= 30 else { throw VoiceError("有效声音不足，请靠近麦克风多说几个字") }
      if first || added > 0 { windows.append(samples) }
    }
    return windows
  }
  func accepts(_ scores:[Float], strict:Bool) -> Bool {
    if loud < 42 {
      return !strict && scores.count == 1 && scores[0].isFinite && scores[0] >= 0.68
    }
    return Speaker.accepts(scores,strict:strict)
  }
}

// Per-utterance corroboration only. Never update the enrolled identity.
struct SpeakerEvidence {
  private var foreign=false
  private var lastEdge=[Float]()
  mutating func inspect(_ chunk:[Float],reference:[Float]) async throws -> Float {
    let extractor=Speaker.shared
    let vector=try await extractor.vector(chunk)
    // A short turn at either edge may be diluted by the overlapping main window.
    if scores.isEmpty && chunk.count > 32000 {
      let start=try await extractor.vector(Array(chunk.prefix(28800)))
      if Speaker.similarity(start,reference)<0.25 { foreign=true }
    }
    lastEdge=chunk.count > 32000 ? Array(chunk.suffix(28800)) : []
    add(vector,reference:reference)
    return Speaker.similarity(vector,reference)
  }
  mutating func finishEdges(_ reference:[Float]) async throws {
    if !lastEdge.isEmpty {
      let end=try await Speaker.shared.vector(lastEdge)
      if Speaker.similarity(end,reference)<0.25 {foreign=true}
      lastEdge=[]
    }
  }
  private var anchor = [Float](repeating:0,count:192)
  private var anchors = 0
  private var borderline = [[Float]]()
  private var scores = [Float]()
  private var blocked = false
  mutating func add(_ vector:[Float], reference:[Float]) {
    let score = Speaker.similarity(vector,reference)
    scores.append(score)
    guard score.isFinite,score >= 0.35 else { blocked=true; return }
    if score >= 0.65 {
      anchor = zip(anchor,vector).map(+)
      anchors += 1
    } else if score < 0.45 && borderline.count < 3 {
      borderline.append(vector)
    }
  }
  func accepts(_ frames:SpeakerFrames, strict:Bool) -> Bool {
    guard !foreign else {return false}
    if frames.accepts(scores, strict:strict) { return true }
    guard !strict, !blocked, anchors >= 2, !borderline.isEmpty, borderline.count <= 2,
      scores.reduce(0,+) >= 0.55 * Float(scores.count),
      let center = try? Speaker.normalized(anchor)
    else {return false}
    return borderline.allSatisfy {Speaker.similarity($0,center) >= 0.60}
  }
  var shortUncertain:Bool {scores.count == 1 && (scores.first ?? 0) >= 0.45}
}

#endif

// Speaker labels last only for one analysis window. Match each solo turn against
// the enrolled reference, never against the preceding voice or an absolute label.
struct TurnReport {
  var kept=0, skipped=0, overlapSamples=0
  var workMS=0, finished=0.0
}

extension Speaker {
  private func labels(_ pcm:[Float],strict:Bool) throws -> [Int] {
    if segmenter==nil {
      guard let path=Bundle.main.path(forResource:"turns",ofType:"onnx"),
            let engine=meoOpenTurns(path) else {throw VoiceError("无法载入说话人分段模型")}
      segmenter=engine
    }
    let input=pcm.count<16000 ? pcm+[Float](repeating:0,count:16000-pcm.count) : pcm
    var out=[Float](repeating:0,count:7*600)
    let n=Int(meoSegment(segmenter,input,Int32(input.count),&out,4200))
    guard n>0 else {throw VoiceError("无法判断说话人，请重试")}
    return try (0..<n).map { frame in
      let base=frame*7
      let scores=out[base..<(base+7)]
      guard scores.allSatisfy(\.isFinite),let best=scores.indices.max(by:{out[$0]<out[$1]})
        else {throw VoiceError("无法判断说话人，请重试")}
      // Powerset: silence, three solo speakers, then the three overlapping pairs.
      let overlap=exp(out[base+4])+exp(out[base+5])+exp(out[base+6])
      if best-base>=4 || overlap >= (strict ? 0.26 : 0.38) {return -1}
      return best-base
    }
  }

  struct Turn {
    var id:Int, start:Int, end:Int
  }
  func filter(_ pcm:[Float],emit:Range<Int>,reference:[Float],strict:Bool) throws -> (audio:[Range<Int>],skipped:Int,overlap:Int) {
    guard !emit.isEmpty,pcm.count>=9600 else{return ([],0,0)}
    let states=try labels(pcm,strict:strict)
    var turns=[Turn]()
    // Frame centers are 495 samples from the left edge, with a 270 sample hop.
    for (i,id) in states.enumerated() where id != 0 {
      let start=i==0 ? 0 : 360+i*270
      if start>=pcm.count {break}
      let end=min(pcm.count,i==states.count-1 ? pcm.count : 630+i*270)
      if let last=turns.last,last.id==id,start-last.end <= (id<0 ? 540 : 5600) {
        turns[turns.count-1].end=end
      } else {turns.append(Turn(id:id,start:start,end:end))}
    }
    var result=[Range<Int>](), skipped=0, overlap=0
    for (i,t) in turns.enumerated() {
      try Task.checkCancellation()
      let range=t.start..<t.end
      guard range.overlaps(emit) else{continue}
      if t.id<0 {overlap+=range.clamped(to:emit).count;continue}
      let before=i==0 ? 0 : turns[i-1].end
      let after=i+1==turns.count ? pcm.count : turns[i+1].start
      let nearLeft=i>0 && t.start-before<1280
      let nearRight=i+1<turns.count && after-t.end<1280
      // Never extend into an adjacent speaker or into an uncertain overlap.
      let a=nearLeft ? t.start+480 : max(before,t.start-1280)
      let b=nearRight ? t.end-480 : min(after,t.end+1280)
      guard range.count>=9600,b>a else {skipped+=1;continue}
      let pieces=max(1,(range.count+47999)/48000)
      for j in 0..<pieces {
        let left=a+(b-a)*j/pieces,right=a+(b-a)*(j+1)/pieces
        let owned=(left..<right).clamped(to:emit)
        guard !owned.isEmpty else {continue}
        let voice=Array(pcm[max(t.start,left)..<min(t.end,right)])
        let score=Self.similarity(try vector(voice),reference)
        let threshold:Float=voice.count<13440 ? (strict ? 0.78 : 0.68) : (strict ? 0.62 : 0.50)
        guard score.isFinite,score>=threshold else {skipped+=1;continue}
        result.append(owned)
      }
    }
    return (result,skipped,overlap)
  }
}

// Bound memory on long dictations. Re-evaluate with context on both sides of
// the boundary, committing each source sample at most once.
struct TurnStream {
  let reference:[Float]
  let strict:Bool
  private var audio=[Float]()
  private var offset=0, cursor=0
  private var last:Int?
  private(set) var report=TurnReport()
  init(reference:[Float],strict:Bool) {self.reference=reference;self.strict=strict}
  mutating func push(_ samples:[Float],finish:Bool=false,send:([Float])throws->Void) async throws {
    audio+=samples
    while audio.count-cursor>=96000 || (finish && cursor<audio.count) {
      try Task.checkCancellation()
      let start=clockTime()
      let bound=min(audio.count,cursor+96000)
      let end=finish && bound==audio.count ? bound : cursor+64000
      let part=try await Speaker.shared.filter(Array(audio.prefix(bound)),emit:cursor..<end,reference:reference,strict:strict)
      report.skipped+=part.skipped
      report.overlapSamples+=part.overlap
      for range in part.audio {
        try Task.checkCancellation()
        let gap=last.map{offset+range.lowerBound-$0} ?? 0
        if last==nil || gap>0 {report.kept+=1}
        if gap>0 {try send([Float](repeating:0,count:min(4800,gap)))}
        try send(Array(audio[range]))
        last=offset+range.upperBound
      }
      let discard=max(0,end-32000)
      audio.removeFirst(discard)
      offset+=discard
      cursor=end-discard
      report.workMS+=Int((clockTime()-start)*1000)
    }
    if finish {report.finished=clockTime()}
  }
}

final class SpeakerGate: @unchecked Sendable {
  private let sink: AsyncThrowingStream<[Float], Error>.Continuation
  private let task: Task<TurnReport, Error>
  let hasAudio:AsyncStream<Bool>
  init(strict:Bool, output:AsyncStream<AnalyzerInput>.Continuation) {
    let (stream, continuation)=AsyncThrowingStream.makeStream(of:[Float].self,bufferingPolicy:.bufferingOldest(240))
    sink=continuation
    let (ready,signal)=AsyncStream.makeStream(of:Bool.self,bufferingPolicy:.bufferingOldest(1))
    hasAudio=ready
    task=Task.detached(priority:.userInitiated) {
      defer {signal.finish();output.finish()}
      func deliver(_ chunk:[Float]) throws {
        try AudioFeed.emit(chunk,to:output)
        signal.yield(true)
        signal.finish()
      }
      #if SPEAKER_TEST
      let data=try await SpeakerTest.reference()
      #else
      guard let bytes=VoiceVault.read(),let data=try? JSONDecoder().decode([Float].self,from:bytes)
        else {throw VoiceError("无法读取本机声纹，未输入")}
      #endif
      var filter=TurnStream(reference:try Speaker.normalized(data),strict:strict)
      for try await block in stream {
        try Task.checkCancellation()
        try await filter.push(block,send:deliver)
      }
      try Task.checkCancellation()
      try await filter.push([],finish:true,send:deliver)
      guard filter.report.kept>0 else {throw VoiceError("没有听清你的声音，请靠近麦克风再说一次")}
      return filter.report
    }
  }
  func append(_ pcm: AVAudioPCMBuffer) {
    guard let ptr = pcm.int16ChannelData?[0] else {
      sink.finish(throwing: VoiceError("声纹输入异常"))
      return
    }
    let samples = UnsafeBufferPointer(start: ptr, count: Int(pcm.frameLength)).map {
      Float($0) / 32768
    }
    if case .dropped = sink.yield(samples) {sink.finish(throwing:VoiceError("声纹分段中断，请重试"))}
  }
  func finish() {sink.finish()}
  func check() async throws -> TurnReport {try await task.value}
  deinit {task.cancel(); sink.finish()}
}

final class VoiceBuffer: @unchecked Sendable {
  private let lock = NSLock()
  private var data = [Float]()
  func append(_ pcm: AVAudioPCMBuffer) {
    guard let samples = pcm.int16ChannelData?[0] else { return }
    lock.withLock { for i in 0..<Int(pcm.frameLength) { data.append(Float(samples[i]) / 32768) } }
  }
  func take() -> [Float] {
    lock.withLock {
      defer { data = [] }
      return data
    }
  }
}
