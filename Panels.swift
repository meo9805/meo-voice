import AppKit
import SwiftUI

struct Wave: View {
  let values: [Double]
  let live: Bool
  let compact: Bool
  var body: some View {
    Canvas { ctx, s in
      for (i, v) in values.enumerated() {
        let h = max(3, v * s.height)
        let x = (Double(i) + 0.5) * s.width / Double(values.count)
        ctx.fill(
          Path(
            roundedRect: CGRect(x: x - 1.2, y: (s.height - h) / 2, width: 2.4, height: h),
            cornerRadius: 1.2), with: .color(Color(red: 1, green: 0.49, blue: 0.36)))
      }
    }
  }
}
struct Bubble: View {
  @Environment(\.accessibilityReduceMotion) var reduce
  @ObservedObject var m: Model
  var body: some View {
    let alert = m.phase == .failure || m.needsReview
    VStack(spacing: 7) {
      if m.active && !m.writingNow {
        HStack(spacing: 5) {
          if m.protected && !m.demo { Image(systemName: "lock.shield.fill").foregroundStyle(.mint) }
          Text(
            m.demo
              ? "试写样本"
              : m.purpose?.rawValue ?? (m.destinationName.isEmpty ? "未定位输入框 · 仅保留结果" : "听写"))
          if !m.destinationName.isEmpty && m.purpose != .ask {
            Image(systemName: "arrow.right")
            Text(m.destinationName).lineLimit(1).truncationMode(.middle)
            if !m.demo && m.purpose == nil {
              Text("· " + (m.localOnly ? "仅本机" : m.sessionStyle.rawValue)).foregroundStyle(.secondary)
            }
          }
        }.font(.system(size: 11.5, weight: .medium)).foregroundStyle(.white.opacity(0.88))
      }
      if m.liveCaption && m.active && !m.preview.isEmpty && !m.protected && !m.demo {
        Text(m.preview).font(.system(size: 14)).lineLimit(2).lineSpacing(3).truncationMode(.head)
          .frame(maxWidth: 316, alignment: .leading).padding(.vertical, 2)
      }
      HStack(spacing: 10) {
        if m.active {
          if !m.writingNow {
            Button(action: m.cancel) {
              Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                .frame(width: 25, height: 25).background(.white.opacity(0.13), in: Circle())
            }.help("取消 · Esc")
          }
          if m.phase == .recording {
            Wave(values: m.levels, live: true, compact: true).frame(width: 115, height: 21)
            TimelineView(.periodic(from: m.runningSince, by: 1)) { tick in
              let n = max(0, Int(tick.date.timeIntervalSince(m.runningSince)))
              Text(m.secondsLeft<=60 ? "余 \(m.secondsLeft) 秒" : !m.heardSound && n >= 2 ? "声音太轻" : String(format: "%d:%02d", n / 60, n % 60))
                .foregroundStyle(m.secondsLeft<=60 ? Color.orange : Color.white)
                .monospacedDigit().font(.system(size: 12, weight: .medium))
            }
            if !m.demo {
              Button(action: m.finish) {
                Image(systemName: "checkmark").font(.system(size: 12, weight: .bold))
                  .foregroundStyle(.black)
                  .frame(width: 25, height: 25).background(.white, in: Circle())
              }.help("完成")
            }
          } else {
            ProgressView().controlSize(.small).colorScheme(.dark)
            Text(m.title)
            if m.phase == .polishing && m.purpose == nil {
              Button("用原文", action: m.takeLocal).foregroundStyle(.orange)
            }
          }
        } else {
          Image(systemName: alert ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
            .foregroundStyle(alert ? Color.orange : Color.mint)
          Text(m.message).fixedSize(horizontal: false, vertical: true).lineLimit(2)
          if m.phase == .complete && m.message.hasPrefix("已学会") && !m.learnedBatch.isEmpty {
            Button("撤销", action:m.undoLearning).foregroundStyle(.mint)
          }
          if m.phase == .complete && m.needsReview && !m.preview.isEmpty {
            Button("复制") {
              m.copy(m.preview)
              m.dismissHUD?()
            }.foregroundStyle(.mint)
          }
        }
      }
    }
    .font(.system(size: 13, weight: .medium))
    .padding(.horizontal, m.active ? 12 : 17).padding(.vertical, 10)
    .background(.black.opacity(0.93), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    .overlay(
      RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.17))
    )
    .foregroundStyle(.white).buttonStyle(.plain)
    .shadow(color: .black.opacity(0.2), radius: 9, y: 4)
    .animation(reduce ? nil : .spring(response: 0.24, dampingFraction: 0.94), value: m.phase)
    .frame(width: 398, height: 138, alignment: .bottom).padding(.bottom, 14)
  }
}
