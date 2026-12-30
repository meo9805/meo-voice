import AVFoundation
import Accelerate
import AppKit
import Speech

struct VoiceError: LocalizedError {
  let message: String
  init(_ s: String) { message = s }
  var errorDescription: String? { message }
}
func clockTime() -> Double { ProcessInfo.processInfo.systemUptime }

struct MicChoice:Equatable {
  let uid:String
  let name:String
  static func available() -> [MicChoice] {
    let session=AVCaptureDevice.DiscoverySession(deviceTypes:[.microphone,.external],mediaType:.audio,position:.unspecified)
    return session.devices.filter{$0.isConnected && $0.hasMediaType(.audio)}.map{MicChoice(uid:$0.uniqueID,name:$0.localizedName)}
  }
  static func resolve(_ uid:String, choices:[MicChoice], standard:MicChoice?) -> MicChoice? {
    uid.isEmpty ? standard : choices.first{$0.uid == uid}
  }
  static var standard:MicChoice? {
    AVCaptureDevice.default(for:.audio).map{MicChoice(uid:$0.uniqueID,name:$0.localizedName)}
  }
  static func connected(_ uid:String)->Bool {
    guard let device=AVCaptureDevice(uniqueID:uid) else{return false}
    return device.isConnected && device.hasMediaType(.audio)
  }
}

// A synchronous input tap never waits for the recognizer or for a UI redraw.
final class AudioFeed: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
  static let format = AVAudioFormat(
    commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: false)!
  let stream: AsyncStream<AnalyzerInput>
  let sink: AsyncStream<AnalyzerInput>.Continuation
  var onLevel: ((Double) -> Void)?
  var gate: SpeakerGate?
  var voice: VoiceBuffer?
  var onFailure: (() -> Void)?
  private var tick = 0.0
  private var converter: AVAudioConverter?
  private var engine: AVAudioEngine?
  private let capture = DispatchQueue(label: "meo.voice.microphone", qos: .userInitiated)
  private var session:AVCaptureSession?
  private var failureObserver:NSObjectProtocol?
  override init() {
    (stream, sink) = AsyncStream.makeStream(
      of: AnalyzerInput.self, bufferingPolicy: .bufferingNewest(360))
  }
  // An explicitly selected input is a private capture session, independent of system output.
  private func startPinned(_ uid:String) throws {
    guard let device=AVCaptureDevice(uniqueID:uid),device.isConnected,device.hasMediaType(.audio)
      else {throw VoiceError("选定的麦克风已断开")}
    let input=try AVCaptureDeviceInput(device:device)
    let output=AVCaptureAudioDataOutput()
    let session=AVCaptureSession()
    guard session.canAddInput(input) else {throw VoiceError("无法连接麦克风")}
    session.addInput(input)
    guard session.canAddOutput(output) else {throw VoiceError("无法接收音频")}
    session.addOutput(output)
    output.setSampleBufferDelegate(self,queue:capture)
    self.session=session
    failureObserver=NotificationCenter.default.addObserver(forName:AVCaptureSession.runtimeErrorNotification,object:session,queue:nil){[weak self] _ in
      self?.onFailure?()
    }
    session.startRunning()
    guard session.isRunning else {throw VoiceError("无法启动选定的麦克风")}
  }
  func captureOutput(_ output:AVCaptureOutput,didOutput sample:CMSampleBuffer,from connection:AVCaptureConnection) {
    guard session != nil else{return}
    ingest(sample)
  }
  func ingest(_ sample:CMSampleBuffer) {
    let frames=CMSampleBufferGetNumSamples(sample)
    guard frames > 0, frames <= 192000, let desc=CMSampleBufferGetFormatDescription(sample),
      let format=AVAudioFormat(cmAudioFormatDescription:desc) as AVAudioFormat?,format.sampleRate>0,
      let buffer=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(frames))
      else{onFailure?();return}
    buffer.frameLength=AVAudioFrameCount(frames)
    guard CMSampleBufferCopyPCMDataIntoAudioBufferList(sample,at:0,frameCount:Int32(frames),into:buffer.mutableAudioBufferList)==noErr
      else{onFailure?();return}
    if converter?.inputFormat != format {converter=AVAudioConverter(from:format,to:Self.format)}
    guard converter != nil else{onFailure?();return}
    convert(buffer)
  }
  func start(deviceUID:String = "") {
    capture.async { [weak self] in
      guard let self else { return }
      if !deviceUID.isEmpty {
        do {try startPinned(deviceUID)} catch { onFailure?(); stop() }
        return
      }
      let e = AVAudioEngine()
      let node = e.inputNode
      let input = node.outputFormat(forBus: 0)
      guard input.sampleRate > 0, input.channelCount > 0,
        let c = AVAudioConverter(from: input, to: Self.format)
      else {
        self.onFailure?()
        self.sink.finish()
        return
      }
      self.engine = e
      self.converter = c
      node.installTap(
        onBus: 0, bufferSize: AVAudioFrameCount(input.sampleRate * 0.035), format: input
      ) { [weak self] buffer, _ in
        self?.convert(buffer)
      }
      do {
        e.prepare()
        try e.start()
      } catch {
        self.onFailure?()
        self.stop()
      }
    }
  }
  private func convert(_ input: AVAudioPCMBuffer) {
    let count = Int(ceil(Double(input.frameLength) * 16000 / input.format.sampleRate)) + 64
    guard let c = converter,
      let pcm = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: AVAudioFrameCount(count))
    else { return }
    var supplied = false
    var error: NSError?
    let status = c.convert(to: pcm, error: &error) { _, status in
      if supplied {
        status.pointee = .noDataNow
        return nil
      }
      supplied = true
      status.pointee = .haveData
      return input
    }
    if status == .error {
      onFailure?()
      return
    }
    if pcm.frameLength > 0 { accept(pcm) }
  }
  static func emit(_ samples:[Float],to output:AsyncStream<AnalyzerInput>.Continuation) throws {
    for offset in stride(from:0,to:samples.count,by:3200) {
      let n=min(3200,samples.count-offset)
      guard let block=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(n)),
        let dst=block.int16ChannelData?[0] else {throw VoiceError("无法准备语音片段")}
      for i in 0..<n {dst[i]=Int16(clamping:Int(samples[offset+i]*32768))}
      block.frameLength=AVAudioFrameCount(n)
      guard case .enqueued=output.yield(AnalyzerInput(buffer:block)) else{throw VoiceError("语音处理已中断")}
    }
  }
  func accept(_ pcm: AVAudioPCMBuffer) {
    voice?.append(pcm)
    // In protected mode the segmenter is the ONLY producer of analyzer input.
    if let gate {gate.append(pcm)}
    else if case .dropped = sink.yield(AnalyzerInput(buffer: pcm)) {
      onFailure?()
      return
    }
    let now = clockTime()
    guard now - tick > 0.033, let data = pcm.int16ChannelData?[0] else { return }
    tick = now
    var energy = 0.0
    for i in stride(from: 0, to: Int(pcm.frameLength), by: 4) {
      let v = Double(data[i]) / 32768
      energy += v * v
    }
    let rms = sqrt(energy * 4 / Double(max(1, pcm.frameLength)))
    onLevel?(min(1, max(0, (20 * log10(max(rms, 0.00001)) + 60) / 47)))
  }
  func stop() {
    capture.async { [self] in
      if let observer=failureObserver{NotificationCenter.default.removeObserver(observer);failureObserver=nil}
      if let session {
        self.session=nil
        for out in session.outputs {(out as? AVCaptureAudioDataOutput)?.setSampleBufferDelegate(nil,queue:nil)}
        session.stopRunning()
      }
      if let e = engine {
        e.inputNode.removeTap(onBus: 0)
        e.stop()
        engine = nil
      }
      if let gate {gate.finish()} else {sink.finish()}
    }
  }
}

final class Decoder: @unchecked Sendable {
  let t: SpeechTranscriber
  let analyzer: SpeechAnalyzer
  let locale: String
  init(_ lang: String) {
    locale = lang
    let module = SpeechTranscriber(
      locale: Locale(identifier: lang), preset: .progressiveTranscription)
    t = module
    analyzer = SpeechAnalyzer(modules: [module])
  }
  func prepare() async throws { try await analyzer.prepareToAnalyze(in: AudioFeed.format) }
  func cancel() async { await analyzer.cancelAndFinishNow() }
  func decode(_ feed: AudioFeed, words: [String], committed: @escaping (String)->Void = {_ in}, update: @escaping (String) -> Void) async throws
    -> String
  {
    let context = AnalysisContext()
    context.contextualStrings[.general] = words
    try await analyzer.setContext(context)
    // A recognizer fed an entirely empty sequence may never finish its results.
    // Wait for a verified buffer, or return to the gate for its rejection reason.
    if let gate=feed.gate {
      var ready=gate.hasAudio.makeAsyncIterator()
      guard await ready.next()==true else {await cancel();return ""}
    }
    let reading = Task<String, Error> {
      var fixed = ""
      for try await result in self.t.results {
        try Task.checkCancellation()
        let part = String(result.text.characters)
        let line = fixed + part
        if result.isFinal { fixed = line; committed(fixed) }
        update(line)
      }
      return fixed.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    do {
      _ = try await analyzer.analyzeSequence(feed.stream)
      try Task.checkCancellation()
      try await analyzer.finalizeAndFinishThroughEndOfInput()
      return try await reading.value
    } catch {
      reading.cancel()
      await cancel()
      throw error
    }
  }
  static func installed(_ code: String) async -> Bool {
    await SpeechTranscriber.installedLocales.contains { $0.identifier == code }
  }
  static func install(_ code: String) async throws {
    let module = SpeechTranscriber(
      locale: Locale(identifier: code), preset: .progressiveTranscription)
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
      try await request.downloadAndInstall()
    }
  }
}

enum Samples {
  // Local QA and the first-run tutorial exercise the same path as the microphone.
  static func play(_ url: URL, into feed: AudioFeed, rate: Double = 1, autoFinish: Bool = true)
    async throws
  {
    let file = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: false)
    guard file.processingFormat.sampleRate == 16000 && file.processingFormat.channelCount == 1
    else { throw VoiceError("示例音频格式不正确") }
    defer { if autoFinish { feed.stop() } }
    let start = clockTime()
    while file.framePosition < file.length {
      try Task.checkCancellation()
      let b = AVAudioPCMBuffer(pcmFormat: AudioFeed.format, frameCapacity: 640)!
      try file.read(into: b, frameCount: 640)
      let wait = start + Double(file.framePosition) / 16000 / rate - clockTime()
      if wait > 0 { try await Task.sleep(nanoseconds: UInt64(wait * 1e9)) }
      feed.accept(b)
    }
  }
}
