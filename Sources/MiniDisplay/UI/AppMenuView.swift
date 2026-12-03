import QuartzCore
import SwiftUI

// MARK: - Main Popover Menu View
struct AppMenuView: View {
  @ObservedObject var manager: DisplayManager
  @ObservedObject var hotKeys = InputSourceHotKeyManager.shared
  @State private var showShortcuts = false

  var body: some View {
    VStack(spacing: 0) {
      // Top Header
      HStack {
        Image(systemName: "display.2")
          .foregroundColor(.accentColor)
        Text("MiniDisplay")
          .font(.system(size: 13, weight: .semibold))
        Spacer()
        Button(action: { showShortcuts.toggle() }) {
          Image(systemName: "keyboard")
            .font(.system(size: 12))
            .foregroundColor(showShortcuts ? .accentColor : .primary)
        }
        .buttonStyle(.borderless)
        .help("配置输入源全局快捷键")

        Button(action: { manager.reloadDisplays() }) {
          Image(systemName: "arrow.clockwise")
            .font(.system(size: 12))
        }
        .buttonStyle(.borderless)
        .help("重新扫描显示器与 DDC 服务")
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 10)

      Divider()

      // Display Cards List (auto-sizes popover dynamically when Input Source / Shortcuts expand)
      VStack(spacing: 12) {
        if showShortcuts {
          InputSourceShortcutsCard(hotKeys: hotKeys)
        }

        ForEach(manager.displays) { display in
          DisplayCardView(display: display)
        }
      }
      .padding(12)
    }
    .frame(width: 340)
    .fixedSize(horizontal: true, vertical: true)
  }
}

// MARK: - Per-Display Card
struct DisplayCardView: View {
  @ObservedObject var display: DisplayItem
  @ObservedObject var hotKeys = InputSourceHotKeyManager.shared
  @State private var resolutionListExpanded = false
  @State private var refreshRateExpanded = false
  @State private var inputSourceExpanded = false

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      // Card Header
      HStack(spacing: 8) {
        Image(systemName: display.isBuiltIn ? "laptopcomputer" : "display")
          .font(.system(size: 15, weight: .medium))
          .foregroundColor(.accentColor)
        VStack(alignment: .leading, spacing: 2) {
          Text(display.name)
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
          HStack(spacing: 6) {
            if let mode = display.currentMode {
              Text(mode.fullLabel)
                .font(.system(size: 10))
                .foregroundColor(.secondary)
            }
            if display.ddcController != nil {
              Text("DDC")
                .font(.system(size: 9, weight: .bold))
                .padding(.horizontal, 4)
                .padding(.vertical, 1)
                .background(Color.green.opacity(0.18))
                .foregroundColor(.green)
                .cornerRadius(3)
            }
          }
        }
        Spacer()
      }

      // 1. Brightness (Control Center Pill Slider)
      VStack(alignment: .leading, spacing: 5) {
        HStack {
          Text("亮度")
            .font(.system(size: 12, weight: .medium))
          Spacer()
          Text(display.brightnessController.backend.rawValue)
            .font(.system(size: 9))
            .foregroundColor(.secondary)
        }
        ControlCenterSlider(
          value: Binding(
            get: { display.brightness },
            set: { display.applyBrightness($0) }
          ),
          icon: "sun.max.fill",
          leftText: "\(Int((display.brightness * 100).rounded()))%",
          rightText: nil,
          autoFlipValue: true
        )
      }

      // 2. Volume (Control Center Pill Slider — no System/DDC toggle)
      VStack(alignment: .leading, spacing: 5) {
        Text("音量")
          .font(.system(size: 12, weight: .medium))
        ControlCenterSlider(
          value: Binding(
            get: { display.isMuted ? 0 : display.volume },
            set: { display.applyVolume($0) }
          ),
          icon: display.isMuted ? "speaker.slash" : "speaker",
          leftText: display.isMuted ? "静音" : "\(Int((display.volume * 100).rounded()))%",
          rightText: nil,
          autoFlipValue: true,
          onIconTap: { display.toggleMute() }
        )
      }

      // 3. Resolution (Control Center Pill Slider) + 4. HiDPI Toggle
      VStack(alignment: .leading, spacing: 6) {
        HStack {
          Text("分辨率")
            .font(.system(size: 12, weight: .medium))
          Spacer()
          Toggle(
            "HiDPI",
            isOn: Binding(
              get: { display.isHiDPI },
              set: { display.toggleHiDPI($0) }
            )
          )
          .toggleStyle(.switch)
          .controlSize(.mini)
        }

        if display.sliderModes.count > 1 {
          let maxIdx = Double(display.sliderModes.count - 1)
          let clampedIdx = max(0, min(display.sliderModes.count - 1, Int(display.sliderIndex.rounded())))
          let previewMode = display.sliderModes[clampedIdx]
          let ratio = maxIdx > 0 ? display.sliderIndex / maxIdx : 1.0
          let baseW = previewMode.isHiDPI ? Double(display.nativePixelWidth) / 2.0 : Double(display.nativePixelWidth)
          let previewPct = baseW > 0 ? max(1, Int((Double(previewMode.width) / baseW * 100.0).rounded())) : 100
          let pctText = "\(previewPct)%"
          let resText = "\(previewMode.width)x\(previewMode.height)"
          ControlCenterSlider(
            value: Binding(
              get: { ratio },
              set: { newRatio in
                // Preview smoothly during drag; only apply CGS mode on mouse release
                display.sliderIndex = newRatio * maxIdx
              }
            ),
            icon: "rectangle.stack",
            leftText: ratio >= 0.25 ? pctText : nil,
            rightText: resText,
            autoFlipValue: false,
            onDragEnd: { finalRatio in
              let idx = (finalRatio * maxIdx).rounded()
              display.applyResolutionAtSliderIndex(idx)
            }
          )
        }

        // Expandable resolution list (dotted-circle / star selection style, instant expand)
        VStack(spacing: 4) {
          Button(action: { resolutionListExpanded.toggle() }) {
            HStack(spacing: 10) {
              ZStack {
                Circle()
                  .fill(Color.primary.opacity(0.14))
                  .frame(width: 26, height: 26)
                Image(systemName: "aspectratio")
                  .font(.system(size: 12, weight: .medium))
                  .foregroundColor(.primary)
              }

              Text("分辨率")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.primary)

              Spacer()

              if let cur = display.currentMode {
                Text(verbatim: "\(cur.width)x\(cur.height)")
                  .font(.system(size: 11, design: .monospaced))
                  .foregroundColor(.secondary)
              }

              Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .rotationEffect(.degrees(resolutionListExpanded ? 90 : 0))
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
          }
          .buttonStyle(.plain)

          if resolutionListExpanded {
            let descendingModes = Array(display.sliderModes.reversed())
            let listContent = VStack(spacing: 4) {
              ForEach(descendingModes) { mode in
                let isSelected = mode.width == display.currentMode?.width && mode.height == display.currentMode?.height
                Button(action: { display.applyMode(mode) }) {
                  HStack(spacing: 10) {
                    ZStack {
                      if isSelected {
                        Circle()
                          .fill(Color.accentColor)
                          .frame(width: 24, height: 24)
                        Image(systemName: "star.circle.fill")
                          .font(.system(size: 18, weight: .medium))
                          .symbolRenderingMode(.palette)
                          .foregroundStyle(Color.accentColor, Color.white)
                      } else {
                        Circle()
                          .fill(Color.primary.opacity(0.14))
                          .frame(width: 24, height: 24)
                        Image(systemName: "circle.dotted")
                          .font(.system(size: 14, weight: .medium))
                          .foregroundColor(Color.primary.opacity(0.75))
                      }
                    }

                    Text(verbatim: "\(mode.width)x\(mode.height)")
                      .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                      .foregroundColor(.primary)

                    Spacer()
                  }
                  .padding(.horizontal, 6)
                  .padding(.vertical, 3)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }

            if descendingModes.count <= 14 {
              listContent
                .padding(.leading, 8)
                .padding(.top, 4)
            } else {
              SmoothScrollView {
                listContent
                  .padding(.trailing, 6)
              }
              .frame(height: 300)
              .padding(.leading, 8)
              .padding(.top, 4)
            }
          }
        }
      }

      // 5. Refresh Rate (Control Center expandable row, zero-jank instant expand)
      if !display.refreshRateModes.isEmpty {
        VStack(spacing: 4) {
          Button(action: { refreshRateExpanded.toggle() }) {
            HStack(spacing: 10) {
              ZStack {
                Circle()
                  .fill(Color.primary.opacity(0.14))
                  .frame(width: 26, height: 26)
                Image(systemName: "gauge.with.dots.needle.67percent")
                  .font(.system(size: 12, weight: .medium))
                  .foregroundColor(.primary)
              }

              Text("刷新率")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.primary)

              Spacer()

              if let hz = display.currentMode?.refreshRate, hz > 0 {
                Text(verbatim: "\(hz) Hz")
                  .font(.system(size: 11, design: .monospaced))
                  .foregroundColor(.secondary)
              }

              Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .rotationEffect(.degrees(refreshRateExpanded ? 90 : 0))
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
          }
          .buttonStyle(.plain)

          if refreshRateExpanded {
            VStack(spacing: 4) {
              ForEach(display.refreshRateModes) { mode in
                let isSelected = display.currentMode?.refreshRate == mode.refreshRate
                Button(action: { display.applyMode(mode) }) {
                  HStack(spacing: 10) {
                    ZStack {
                      Circle()
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.14))
                        .frame(width: 24, height: 24)
                      Image(systemName: "bolt.horizontal.fill")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(isSelected ? .white : .primary)
                    }
                    Text(verbatim: "\(mode.refreshRate) Hz")
                      .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                      .foregroundColor(.primary)
                    Spacer()
                    if isSelected {
                      Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.accentColor)
                    }
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 4)
                  .background(isSelected ? Color.accentColor.opacity(0.12) : Color.clear)
                  .cornerRadius(6)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.leading, 12)
            .padding(.top, 4)
          }
        }
      }

      // 6. Input Source (Control Center expandable row, zero-jank instant expand)
      if display.ddcController != nil {
        VStack(spacing: 4) {
          Button(action: { inputSourceExpanded.toggle() }) {
            HStack(spacing: 10) {
              ZStack {
                Circle()
                  .fill(Color.primary.opacity(0.14))
                  .frame(width: 26, height: 26)
                Image(systemName: "list.bullet.below.rectangle")
                  .font(.system(size: 12, weight: .medium))
                  .foregroundColor(.primary)
              }

              Text("输入源")
                .font(.system(size: 13, weight: .regular))
                .foregroundColor(.primary)

              Spacer()

              Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.secondary)
                .rotationEffect(.degrees(inputSourceExpanded ? 90 : 0))
            }
            .contentShape(Rectangle())
            .padding(.vertical, 2)
          }
          .buttonStyle(.plain)

          if inputSourceExpanded {
            VStack(spacing: 4) {
              ForEach(hotKeys.visibleSources) { src in
                let isSelected = display.selectedInputSource == src
                Button(action: { display.switchInputSource(src) }) {
                  HStack(spacing: 10) {
                    ZStack {
                      Circle()
                        .fill(isSelected ? Color.accentColor : Color.primary.opacity(0.14))
                        .frame(width: 24, height: 24)
                      InputPortIcon(source: src)
                        .foregroundColor(isSelected ? .white : .primary)
                    }
                    Text(src.label.components(separatedBy: " (").first ?? src.label)
                      .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                      .foregroundColor(.primary)
                    Spacer()
                    if isSelected {
                      Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.accentColor)
                    }
                  }
                  .padding(.horizontal, 8)
                  .padding(.vertical, 4)
                  .background(
                    isSelected
                      ? Color.accentColor.opacity(0.12)
                      : Color.clear
                  )
                  .cornerRadius(6)
                  .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
              }
            }
            .padding(.leading, 12)
            .padding(.top, 4)
          }
        }
      }

      if let msg = display.statusMessage {
        Text(msg)
          .font(.system(size: 10))
          .foregroundColor(.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .padding(10)
    .background(Color(NSColor.controlBackgroundColor))
    .cornerRadius(8)
    .overlay(
      RoundedRectangle(cornerRadius: 8)
        .stroke(Color(NSColor.separatorColor).opacity(0.6), lineWidth: 0.5)
    )
  }
}

// MARK: - Native AppKit Smooth & Damped ScrollView (eliminates stepped mouse-wheel stutter at 160Hz)
private final class DampedNSScrollView: NSScrollView {
  private var targetY: CGFloat = 0

  override func scrollWheel(with event: NSEvent) {
    // Trackpad precise scrolling already runs at native 120/160Hz; damp it slightly for gentler speed
    if event.hasPreciseScrollingDeltas {
      let currentY = contentView.bounds.origin.y
      let maxY = max(0, (documentView?.frame.height ?? 0) - contentView.bounds.height)
      let nextY = max(0, min(maxY, currentY - event.scrollingDeltaY * 0.65))
      contentView.scroll(to: NSPoint(x: 0, y: nextY))
      reflectScrolledClipView(contentView)
      return
    }

    // Stepped physical mouse wheel: gently damp distance and interpolate smoothly with GPU CoreAnimation
    let maxY = max(0, (documentView?.frame.height ?? 0) - contentView.bounds.height)
    let base = targetY == 0 && contentView.bounds.origin.y > 0 ? contentView.bounds.origin.y : targetY
    let step = -event.scrollingDeltaY * 14.0
    targetY = max(0, min(maxY, base + step))

    NSAnimationContext.runAnimationGroup { ctx in
      ctx.duration = 0.14
      ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
      ctx.allowsImplicitAnimation = true
      contentView.animator().setBoundsOrigin(NSPoint(x: 0, y: targetY))
    }
    reflectScrolledClipView(contentView)
  }
}

private final class FlippedDocumentView: NSView {
  override var isFlipped: Bool { true }
}

struct SmoothScrollView<Content: View>: NSViewRepresentable {
  let content: () -> Content

  init(@ViewBuilder content: @escaping () -> Content) {
    self.content = content
  }

  func makeNSView(context: Context) -> NSScrollView {
    let scrollView = DampedNSScrollView()
    scrollView.drawsBackground = false
    scrollView.hasVerticalScroller = true
    scrollView.autohidesScrollers = true
    scrollView.scrollerStyle = .overlay
    scrollView.wantsLayer = true

    let docView = FlippedDocumentView()
    docView.translatesAutoresizingMaskIntoConstraints = false

    let hosting = NSHostingView(rootView: content())
    hosting.translatesAutoresizingMaskIntoConstraints = false
    docView.addSubview(hosting)

    NSLayoutConstraint.activate([
      hosting.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
      hosting.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
      hosting.topAnchor.constraint(equalTo: docView.topAnchor),
      hosting.bottomAnchor.constraint(equalTo: docView.bottomAnchor),
    ])

    scrollView.documentView = docView
    NSLayoutConstraint.activate([
      docView.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
      docView.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
      docView.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
    ])
    return scrollView
  }

  func updateNSView(_ scrollView: NSScrollView, context: Context) {
    if let docView = scrollView.documentView,
       let hosting = docView.subviews.first as? NSHostingView<Content> {
      hosting.rootView = content()
    }
  }
}

// MARK: - Custom Port Vector Icons (HDMI / DisplayPort / USB-C)
struct InputPortIcon: View {
  let source: DDCInputSource

  var body: some View {
    switch source {
    case .hdmi1, .hdmi2:
      HDMIPortShape()
        .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
        .frame(width: 13, height: 8)
    case .displayPort1, .displayPort2:
      DPPortShape()
        .stroke(style: StrokeStyle(lineWidth: 1.25, lineCap: .round, lineJoin: .round))
        .frame(width: 13, height: 8)
    case .usbC:
      ZStack {
        Capsule()
          .stroke(lineWidth: 1.25)
          .frame(width: 13, height: 6)
        Rectangle()
          .frame(width: 7, height: 1.2)
      }
    case .dvi1, .vga1:
      Image(systemName: "cable.connector")
        .font(.system(size: 10, weight: .medium))
    }
  }
}

/// Classic HDMI double-chamfered trapezoid outline + inner bar
struct HDMIPortShape: Shape {
  func path(in rect: CGRect) -> Path {
    let w = rect.width
    let h = rect.height
    var p = Path()
    p.move(to: CGPoint(x: 0.5, y: 0.5))
    p.addLine(to: CGPoint(x: w - 0.5, y: 0.5))
    p.addLine(to: CGPoint(x: w - 0.5, y: h * 0.55))
    p.addLine(to: CGPoint(x: w * 0.78, y: h - 0.5))
    p.addLine(to: CGPoint(x: w * 0.22, y: h - 0.5))
    p.addLine(to: CGPoint(x: 0.5, y: h * 0.55))
    p.closeSubpath()
    p.move(to: CGPoint(x: w * 0.24, y: h * 0.44))
    p.addLine(to: CGPoint(x: w * 0.76, y: h * 0.44))
    return p
  }
}

/// Classic DisplayPort single-chamfered corner outline + inner bar
struct DPPortShape: Shape {
  func path(in rect: CGRect) -> Path {
    let w = rect.width
    let h = rect.height
    var p = Path()
    p.move(to: CGPoint(x: 0.5, y: 0.5))
    p.addLine(to: CGPoint(x: w - 0.5, y: 0.5))
    p.addLine(to: CGPoint(x: w - 0.5, y: h * 0.55))
    p.addLine(to: CGPoint(x: w * 0.75, y: h - 0.5))
    p.addLine(to: CGPoint(x: 0.5, y: h - 0.5))
    p.closeSubpath()
    p.move(to: CGPoint(x: w * 0.22, y: h * 0.46))
    p.addLine(to: CGPoint(x: w * 0.72, y: h * 0.46))
    return p
  }
}

// MARK: - Control Center Pill Slider
struct ControlCenterSlider: View {
  @Binding var value: Double
  let icon: String
  let leftText: String?
  let rightText: String?
  var autoFlipValue: Bool = true
  var onIconTap: (() -> Void)? = nil
  var onDragEnd: ((Double) -> Void)? = nil

  private let trackHeight: CGFloat = 24

  var body: some View {
    GeometryReader { geo in
      let width = max(geo.size.width, trackHeight)
      let clamped = max(0.0, min(1.0, value))
      let knobSize = trackHeight
      let fillWidth = knobSize + CGFloat(clamped) * (width - knobSize)

      // When autoFlipValue is true, show percentage on the left inside the white bar if >= 35%,
      // otherwise show it on the right inside the dark track.
      let showAutoLeft = autoFlipValue && clamped >= 0.35
      let showAutoRight = autoFlipValue && clamped < 0.35

      ZStack(alignment: .leading) {
        // Dark capsule background track
        Capsule()
          .fill(Color.primary.opacity(0.16))
          .overlay(
            Capsule()
              .stroke(Color.primary.opacity(0.10), lineWidth: 0.75)
          )

        // White filled capsule up to the knob
        Capsule()
          .fill(Color.white)
          .frame(width: fillWidth, height: trackHeight)

        // Left icon + optional left value text (inside white fill)
        HStack(spacing: 6) {
          Image(systemName: icon)
            .font(.system(size: 12, weight: .medium))
            .foregroundColor(Color(white: 0.38))
            .frame(width: 18, height: 18)

          if let text = leftText, (!autoFlipValue || showAutoLeft) {
            Text(text)
              .font(.system(size: 11, weight: .regular))
              .foregroundColor(Color(white: 0.38))
              .lineLimit(1)
          }
          Spacer(minLength: 0)
        }
        .padding(.leading, 5)
        .allowsHitTesting(false)

        // Right value text (inside dark track)
        HStack {
          Spacer(minLength: 0)
          if showAutoRight, let text = leftText {
            Text(text)
              .font(.system(size: 11, weight: .regular))
              .foregroundColor(Color.primary.opacity(0.75))
              .lineLimit(1)
          } else if let rText = rightText, !rText.isEmpty {
            Text(rText)
              .font(.system(size: 11, weight: .regular))
              .foregroundColor(clamped > 0.72 ? Color(white: 0.38) : Color.primary.opacity(0.75))
              .lineLimit(1)
          }
        }
        .padding(.trailing, 9)
        .allowsHitTesting(false)

        // Circular white thumb knob at the right edge of the fill
        Circle()
          .fill(Color.white)
          .frame(width: knobSize - 2, height: knobSize - 2)
          .overlay(
            Circle()
              .stroke(Color.black.opacity(0.08), lineWidth: 0.5)
          )
          .shadow(color: Color.black.opacity(0.22), radius: 2, x: -1, y: 0)
          .offset(x: fillWidth - knobSize + 1)
          .allowsHitTesting(false)
      }
      .frame(height: trackHeight)
      .contentShape(Capsule())
      .gesture(
        DragGesture(minimumDistance: 0)
          .onChanged { gesture in
            // If dragging far enough or clicking outside the left icon, update slider
            if onIconTap != nil,
               gesture.startLocation.x < trackHeight,
               abs(gesture.translation.width) < 3 {
              return
            }
            let usable = max(1, width - knobSize)
            let x = gesture.location.x - knobSize / 2
            let next = max(0.0, min(1.0, Double(x / usable)))
            value = next
          }
          .onEnded { gesture in
            if let onIconTap,
               gesture.startLocation.x < trackHeight,
               abs(gesture.translation.width) < 3 {
              onIconTap()
              return
            }
            if let onDragEnd {
              let usable = max(1, width - knobSize)
              let x = gesture.location.x - knobSize / 2
              let finalVal = max(0.0, min(1.0, Double(x / usable)))
              value = finalVal
              onDragEnd(finalVal)
            }
          }
      )
    }
    .frame(height: trackHeight)
  }
}

// MARK: - Input Source Global HotKey Card
struct InputSourceShortcutsCard: View {
  @ObservedObject var hotKeys: InputSourceHotKeyManager
  @State private var recordingAction: InputShortcutAction?
  @State private var keyMonitor: Any?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Label("输入源快捷键 (全局)", systemImage: "keyboard")
          .font(.system(size: 12, weight: .semibold))
        Spacer()
        Button("恢复默认") {
          stopRecording()
          hotKeys.resetDefaults()
        }
        .buttonStyle(.borderless)
        .font(.system(size: 10))
        .foregroundColor(.secondary)
      }

      ForEach(hotKeys.visibleShortcutActions) { action in
        HStack {
          Text(action.title)
            .font(.system(size: 11))
          Spacer()
          Button(action: { toggleRecording(for: action) }) {
            Text(buttonLabel(for: action))
              .font(.system(size: 11, design: .monospaced))
              .padding(.horizontal, 8)
              .padding(.vertical, 3)
              .background(
                recordingAction == action
                  ? Color.accentColor.opacity(0.22)
                  : Color(NSColor.windowBackgroundColor)
              )
              .foregroundColor(recordingAction == action ? .accentColor : .primary)
              .cornerRadius(5)
              .overlay(
                RoundedRectangle(cornerRadius: 5)
                  .stroke(
                    recordingAction == action ? Color.accentColor : Color(NSColor.separatorColor),
                    lineWidth: 0.8
                  )
              )
          }
          .buttonStyle(.plain)
        }
      }

      Divider()

      // Toggle visible / hidden input sources
      VStack(alignment: .leading, spacing: 5) {
        Text("显示/隐藏输入源（勾选显示，取消隐藏）")
          .font(.system(size: 10, weight: .medium))
          .foregroundColor(.secondary)

        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 4) {
          ForEach(DDCInputSource.allCases) { src in
            Toggle(
              src.label.components(separatedBy: " (").first ?? src.label,
              isOn: Binding(
                get: { hotKeys.isSourceVisible(src) },
                set: { _ in hotKeys.toggleSourceVisibility(src) }
              )
            )
            .toggleStyle(.checkbox)
            .font(.system(size: 10))
          }
        }
      }

      if let info = hotKeys.lastTriggeredInfo {
        Text("最近触发: \(info)")
          .font(.system(size: 10))
          .foregroundColor(.secondary)
      } else {
        Text("点击快捷键按钮录入组合键（Esc 取消，Delete 清除）")
          .font(.system(size: 10))
          .foregroundColor(.secondary)
      }
    }
    .padding(10)
    .background(Color(NSColor.controlBackgroundColor))
    .cornerRadius(8)
    .overlay(
      RoundedRectangle(cornerRadius: 8)
        .stroke(Color.accentColor.opacity(0.35), lineWidth: 0.8)
    )
    .onDisappear { stopRecording() }
  }

  private func buttonLabel(for action: InputShortcutAction) -> String {
    if recordingAction == action { return "按下组合键…" }
    return hotKeys.bindings[action]?.displayString ?? "未设置"
  }

  private func toggleRecording(for action: InputShortcutAction) {
    if recordingAction == action {
      stopRecording()
      return
    }
    stopRecording()
    recordingAction = action
    keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
      guard let target = recordingAction else { return event }
      if event.keyCode == 53 { // Escape
        stopRecording()
        return nil
      }
      if event.keyCode == 51 || event.keyCode == 117 { // Delete / Forward Delete
        hotKeys.setBinding(nil, for: target)
        stopRecording()
        return nil
      }
      let mods = KeyCombo.carbonModifiers(from: event.modifierFlags)
      guard mods != 0 else { return nil } // Require at least one modifier key
      let combo = KeyCombo(keyCode: UInt32(event.keyCode), carbonModifiers: mods)
      hotKeys.setBinding(combo, for: target)
      stopRecording()
      return nil
    }
  }

  private func stopRecording() {
    if let monitor = keyMonitor {
      NSEvent.removeMonitor(monitor)
      keyMonitor = nil
    }
    recordingAction = nil
  }
}
