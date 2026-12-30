import AVFoundation
import Foundation

@main struct SpeakerTest {
  static func sample(_ name: String) throws -> [Float] {
    let f = try AVAudioFile(
      forReading: URL(fileURLWithPath: ".build/qa/" + name + ".wav"),
      commonFormat: .pcmFormatFloat32, interleaved: false)
    let b = AVAudioPCMBuffer(
      pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
    try f.read(into: b)
    return Array(UnsafeBufferPointer(start: b.floatChannelData![0], count: Int(b.frameLength)))
  }
  static func reference() async throws -> [Float] {
    try await Speaker.shared.enroll(sample("3")+sample("4"))
  }
  static func main() async throws {
    let s = Speaker.shared
    let ref = try await s.enroll(sample("3") + sample("4"))
    let own=try sample("1"), other=try sample("other")
    for (label,pcm,expected) in [
      ("normal",own,true),("correction",try sample("2"),true),("mixed language",try sample("5"),true),
      ("other",other,false),("mixed speaker",own+other,false),("tail",own+own+own+other,false),
      ("mid",own+own+other+own+own,false),("lead",other+own+own+own,false),
      ("short",Array(own.prefix(13120)),true),("short other",Array(other.prefix(13120)),false)
    ] {
      var splitter=SpeakerFrames(), evidence=SpeakerEvidence()
      for start in stride(from:0,to:pcm.count,by:560) {
        let end=min(start+560,pcm.count)
        for chunk in try splitter.add(Array(pcm[start..<end]),finish:end==pcm.count) {
          _ = try await evidence.inspect(chunk,reference:ref)
        }
      }
      try await evidence.finishEdges(ref)
      let pass=evidence.accepts(splitter,strict:false)
      print(label,pass)
      if pass != expected {exit(1)}
      if !expected || label=="short" {if evidence.accepts(splitter,strict:true) {print("strict rejected test failed", label);exit(1)}}
    }
    do {
      _ = try await s.scores([], ref)
      fatalError()
    } catch {}
    do {
      _ = try await s.scores([Float](repeating: 0, count: 48000), ref)
      fatalError()
    } catch {}
    let guest=try sample("guest"), after=try sample("after")
    let second=try sample("second"), lineSample=try sample("testline")
    let pause=[Float](repeating:0,count:6400)
    let mixed=zip(own,guest).map {($0+$1)*0.5}
    var failures=0
    for (name,audio) in [
      ("clean",own),("guest",guest),("sameTextOther",other),("second",second),("office",second+pause+lineSample),("lead",guest+pause+own),
      ("tail",own+pause+guest),("middle",own+pause+guest+pause+after),
      ("switch",own+guest+after),("overlap",own+pause+mixed+pause+after),
      ("allMixed",mixed),("long",own+pause+own+pause+guest+pause+after+pause+after)
    ] {
      var pipeline=TurnStream(reference:ref,strict:false)
      var kept=[Float]()
      for i in stride(from:0,to:audio.count,by:640) {
        try await pipeline.push(Array(audio[i..<min(i+640,audio.count)])){kept+=$0}
      }
      try await pipeline.push([],finish:true){kept+=$0}
      let report=pipeline.report
      var line=""
      if !kept.isEmpty {
        let feed=AudioFeed()
        try AudioFeed.emit(kept,to:feed.sink)
        feed.sink.finish()
        line=try await Decoder("zh_CN").decode(feed,words:[]){_ in}
      }
      print(name,"kept ms",kept.count/16,"skipped",report.skipped,"overlap ms",report.overlapSamples/16,"work",report.workMS,line)
      fflush(stdout)
      if line.contains("外卖") || line.contains("前台") || line.contains("通知") {failures+=1}
      if ["guest","allMixed","second","sameTextOther"].contains(name) {
        if !kept.isEmpty {failures+=1}
      } else if name=="office" {if !line.contains("效果") || line.contains("找你"){failures+=1}}
      else if !line.contains("新版") || (["middle","switch","overlap","long"].contains(name) && !line.contains("效果")) {failures+=1}
    }
    // Production AudioFeed, gate, ASR and stream termination. No microphone or user keychain.
    for (onlyGuest,source) in [(true,guest),(false,own+pause+guest+pause+after)] {
      let feed=AudioFeed()
      let gate=SpeakerGate(strict:false,output:feed.sink)
      feed.gate=gate
      let decoding=Task {try await Decoder("zh_CN").decode(feed,words:[]){_ in}}
      for i in stride(from:0,to:source.count,by:1600) {
        let n=min(1600,source.count-i)
        let buf=AVAudioPCMBuffer(pcmFormat:AudioFeed.format,frameCapacity:AVAudioFrameCount(n))!
        buf.frameLength=AVAudioFrameCount(n)
        for j in 0..<n {buf.int16ChannelData![0][j]=Int16(clamping:Int(source[i+j]*32768))}
        feed.accept(buf)
        if !onlyGuest {try await Task.sleep(for:.milliseconds(100))}
      }
      let stopped=clockTime()
      feed.stop()
      print("closing filtered stream",onlyGuest);fflush(stdout)
      let line=try await decoding.value
      let matched=try? await gate.check()
      print("feed",onlyGuest ? "other":"alternating","stop ms",Int((clockTime()-stopped)*1000),line)
      fflush(stdout)
      if onlyGuest {
        if matched != nil || !line.isEmpty {failures+=1}
      } else if matched==nil || !line.contains("新版") || !line.contains("效果") || line.contains("外卖") || line.contains("前台") {failures+=1}
    }
    guard failures==0 else {print("turn failures",failures);exit(1)}
    print("PASS")
  }
}
