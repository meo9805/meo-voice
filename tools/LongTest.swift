import AVFoundation

@main struct LongTest {
  static func main() async throws {
    let path = URL(fileURLWithPath: CommandLine.arguments[1])
    let file = try AVAudioFile(forReading: path)
    let duration = Double(file.length) / file.processingFormat.sampleRate
    let feed = AudioFeed()
    let decoder = Decoder("zh_CN")
    try await decoder.prepare()
    let rate = Double(CommandLine.arguments[2]) ?? 1
    let expected = Int(CommandLine.arguments[3]) ?? 20
    let start = clockTime()
    var interrupted = false
    feed.onFailure = { interrupted = true }
    let writer = Task {
      try await Samples.play(path, into: feed, rate: rate)
      return clockTime()
    }
    var segments = 0
    let result = try await decoder.decode(
      feed, words: ["陈列馆", "精修图", "交付时间"], committed: { _ in segments += 1 }
    ) { _ in }
    let end = try await writer.value
    let counts = ["项目启动", "中期检查", "最后验收"].map { result.components(separatedBy: $0).count - 1 }
    let repeats = result.components(separatedBy: "设计师").count - 1
    print(
      "audio seconds", Int(duration), "rate", rate, "elapsed", Int(clockTime() - start),
      "finish ms", Int((clockTime() - end) * 1000))
    print(
      "segments", segments, "characters", result.count, "markers", counts, "repeated design brief",
      repeats, "buffer dropped", interrupted)
    try result.write(
      to: path.deletingPathExtension().appendingPathExtension("txt"), atomically: true,
      encoding: .utf8)
    guard duration > 300, !interrupted, counts == [1, 1, 1], repeats == expected else { exit(1) }
    print("PASS")
  }
}
