import AppKit
import SwiftUI

enum Writing: String, CaseIterable {
  case natural = "自然口吻"
  case chat = "聊天短句"
  case list = "分点记录"
  case technical = "技术指令"
  case business = "商务沟通"
  var target: Target {
    switch self {
    case .natural: .tidy
    case .chat: .chat
    case .list: .list
    case .technical: .technical
    case .business: .business
    }
  }
}
extension Model {
  func configureShortcut() {
    configureActions()
    keys.shortcut = shortcut
    keys.mode = gesture
    keys.resetKey()
    if !testing {
      prefs.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut")
      prefs.set(gesture.rawValue, forKey: "gesture")
    }
  }
  func captureKey(_ action: VoiceAction? = nil) {
    guard !active && !enrolling && connected else { return }
    capturingAction = action
    capturing = true
    keys.resetKey()
    keys.recording = { [weak self] key, cancelled in
      DispatchQueue.main.async {
        guard let self, self.capturing else { return }
        if cancelled {
          self.stopCapture()
          return
        }
        guard let key else {
          self.notify("请用修饰键加字母，或单独按 Ctrl、Fn、·、功能键")
          return
        }
        self.stopCapture()
        if let action {
          guard key.mask != 0, key != self.shortcut,
            !self.actions.contains(where: {
              $0.key != action.rawValue && $0.value == key
            })
          else {
            self.notify("请换一组未占用的组合键")
            return
          }
          self.actions[action.rawValue] = key
        } else {
          guard !self.actions.values.contains(key) else {
            self.notify("该组合键已用于其他操作")
            return
          }
          self.shortcut = key
        }
        self.notify("听写键已设为 " + key.label)
      }
    }
  }
  func stopCapture() {
    keys.recording = nil
    capturingAction = nil
    capturing = false
  }
  func fetchModel() {
    installing = true
    Task {
      defer { installing = false }
      do {
        try await Speaker.shared.install()
        modelReady = true
        voiceHint = "模型已就绪，点击下方按钮开始录入。"
      } catch { voiceHint = "未能取得已校验的模型，请检查网络后重试。" }
    }
  }
  func stopEnrollment() {
    checkingVoice = false
    enrolling = false
    enrollment?.cancel()
    enrollment = nil
    enrollmentFeed?.stop()
    enrollmentFeed = nil
    progress = 0
    levels = Array(repeating: 0, count: 35)
  }
  func enrollVoice(checkOnly:Bool = false) {
    guard !testing && !active && !enrolling && !capturing else { return }
    guard microphone else {
      requestMic()
      return
    }
    guard modelReady, !checkOnly || hasVoice else { return }
    permissions()
    guard inputDevice != "未检测到输入设备" else {voiceHint="请先选择可用的麦克风";return}
    let chosenUID=micUID
    checkingVoice = checkOnly
    let feed = AudioFeed()
    let audio = VoiceBuffer()
    if checkOnly { feed.gate = SpeakerGate(strict:strict,output:feed.sink) }
    else { feed.voice = audio }
    enrollmentFeed = feed
    enrolling = true
    voiceHint = ""
    feed.onLevel = { [weak self, weak feed] level in
      DispatchQueue.main.async {
        guard let self, let feed, self.enrollmentFeed === feed else { return }
        self.levels = Array(self.levels.dropFirst()) + [level]
      }
    }
    feed.onFailure = { [weak self, weak feed] in
      DispatchQueue.main.async {
        guard let self, let feed, self.enrollmentFeed === feed else { return }
        self.stopEnrollment()
        self.voiceHint = "未能读取麦克风，请检查输入设备。"
      }
    }
    enrollment = Task {
      let drain = Task { for await _ in feed.stream {} }
      defer { drain.cancel() }
      feed.start(deviceUID:chosenUID)
      let ticks = checkOnly ? 45 : 80
      for i in 1...ticks {
        do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        if i%10==0 && !chosenUID.isEmpty && !MicChoice.connected(chosenUID) {stopEnrollment();voiceHint="麦克风已断开";return}
        progress = Double(i) / Double(ticks)
      }
      feed.stop()
      await drain.value
      guard !Task.isCancelled else { return }
      do {
        if checkOnly {
          guard let gate = feed.gate else { throw VoiceError("无法读取声纹") }
          let report=try await gate.check()
          try Task.checkCancellation()
          voiceHint = report.skipped>0 || report.overlapSamples>0 ? "已识别你的声音，已跳过不确定的片段" : "匹配通过 · 当前麦克风和声纹可用"
          stopEnrollment()
          return
        }
        let ref = try await Speaker.shared.enroll(audio.take())
        try Task.checkCancellation()
        try VoiceVault.save(JSONEncoder().encode(ref))
        hasVoice = true
        protected = true
        voiceHint = "已开启声纹过滤。试说一句，检查是否能正常输入。"
      } catch {
        guard !Task.isCancelled else { return }
        voiceHint = (error as? VoiceError)?.message ?? (checkOnly ? "声纹未通过，请再试一次" : "声纹未保存，请重试")
      }
      stopEnrollment()
    }
  }
  func removeVoice() {
    guard !active && !enrolling else { return }
    do {
      try VoiceVault.delete()
      protected = false
      hasVoice = false
      voiceHint = "声纹已从本机删除。"
    } catch { voiceHint = "未能删除，请重试。" }
  }
  func delete(_ row: Entry) {
    guard !active else { return }
    entries.removeAll { $0.id == row.id }
    if latest?.id == row.id {
      latest = nil
      preview = ""
      phase = .idle
      message = ""
    }
    saveHistory()
  }
  static func trigger(_ s: String) -> String {
    s.lowercased().components(
      separatedBy: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
    ).joined()
  }
  func expansion(_ text: String) -> String? {
    let key = Self.trigger(text)
    return phrases.first { !key.isEmpty && Self.trigger($0.heard) == key }?.written
  }
}
