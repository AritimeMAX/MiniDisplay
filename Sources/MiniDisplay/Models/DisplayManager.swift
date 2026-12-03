import AppKit
import CoreGraphics
import Foundation

// MARK: - Per-Display ViewModel
final class DisplayItem: ObservableObject, Identifiable {
  let id: CGDirectDisplayID
  let name: String
  let isBuiltIn: Bool
  let vendorID: UInt32
  let modelID: UInt32

  let ddcController: DDCController?
  let brightnessController: BrightnessController
  let resolutionController: ResolutionController
  let audioController: AudioController

  @Published var brightness: Double = 0.75
  @Published var volume: Double = 0.5
  @Published var isMuted: Bool = false
  @Published var useDDCAudio: Bool = false

  @Published var allModes: [DisplayModeItem] = []
  @Published var sliderModes: [DisplayModeItem] = []
  @Published var refreshRateModes: [DisplayModeItem] = []
  @Published var currentMode: DisplayModeItem?
  @Published var isHiDPI: Bool = true
  @Published var sliderIndex: Double = 0
  @Published var nativePixelWidth: Int = 1920

  private var rawModes: [DisplayModeItem] = []

  @Published var selectedInputSource: DDCInputSource = .hdmi1
  @Published var statusMessage: String?

  private var isUpdatingFromSystem = false

  init(displayID: CGDirectDisplayID, name: String, ddc: DDCController?) {
    self.id = displayID
    self.name = name
    self.isBuiltIn = CGDisplayIsBuiltin(displayID) != 0
    self.vendorID = CGDisplayVendorNumber(displayID)
    self.modelID = CGDisplayModelNumber(displayID)
    self.ddcController = ddc
    self.brightnessController = BrightnessController(displayID: displayID, ddc: ddc)
    self.resolutionController = ResolutionController(displayID: displayID)
    self.audioController = AudioController(ddc: ddc)
    self.useDDCAudio = (self.audioController.backend == .ddcAudio)

    refreshState()
  }

  func refreshState() {
    isUpdatingFromSystem = true
    defer { isUpdatingFromSystem = false }

    // 1. Resolution, HiDPI & Refresh Rates
    let raw = resolutionController.listAllRawModes()
    self.rawModes = raw
    let modes = resolutionController.listModes(from: raw)
    self.allModes = modes
    self.nativePixelWidth = resolutionController.nativePanelWidth(modes: modes)
    let curNum = resolutionController.currentModeNumber()
    let cur = raw.first(where: { $0.id == curNum }) ?? modes.first(where: { $0.id == curNum })
    self.currentMode = cur
    self.isHiDPI = cur?.isHiDPI ?? false

    rebuildSliderModes()
    rebuildRefreshRateModes()

    // 2. Brightness
    brightnessController.readBrightness { [weak self] val in
      DispatchQueue.main.async {
        self?.brightness = val
      }
    }

    // 3. Volume
    audioController.readVolume { [weak self] vol, muted in
      DispatchQueue.main.async {
        self?.volume = vol
        self?.isMuted = muted
      }
    }

    // 4. Input Source (DDC only)
    if let ddc = ddcController {
      ddc.read(vcp: .inputSource) { [weak self] res in
        guard let res, let src = DDCInputSource(rawValue: res.current & 0xFF) else { return }
        DispatchQueue.main.async {
          self?.selectedInputSource = src
        }
      }
    }
  }

  private func rebuildSliderModes() {
    let filtered = allModes.filter { $0.isHiDPI == isHiDPI }
    sliderModes = filtered.isEmpty ? allModes : filtered
    if let cur = currentMode,
       let idx = sliderModes.firstIndex(where: { $0.width == cur.width && $0.height == cur.height && $0.isHiDPI == cur.isHiDPI }) {
      sliderIndex = Double(idx)
    } else {
      sliderIndex = Double(max(0, sliderModes.count - 1))
    }
  }

  private func rebuildRefreshRateModes() {
    guard let cur = currentMode else {
      refreshRateModes = []
      return
    }
    refreshRateModes = resolutionController.refreshRateModes(matching: cur, in: rawModes)
  }

  /// Resolution scale percentage relative to default 100% baseline:
  /// - HiDPI: baseline = nativePixelWidth / 2 (e.g. 1920 on 4K -> 1920x1080 = 100%)
  /// - LoDPI: baseline = nativePixelWidth (e.g. 3840 on 4K -> 3840x2160 = 100%)
  var resolutionScalePercent: Int {
    guard let cur = currentMode, nativePixelWidth > 0 else { return 100 }
    let baseWidth = cur.isHiDPI ? Double(nativePixelWidth) / 2.0 : Double(nativePixelWidth)
    return max(1, Int((Double(cur.width) / baseWidth * 100.0).rounded()))
  }

  func applyBrightness(_ value: Double) {
    brightness = value
    brightnessController.setBrightness(value)
  }

  func applyVolume(_ value: Double) {
    volume = value
    if isMuted, value > 0 {
      isMuted = false
      audioController.setMute(false)
    }
    audioController.setVolume(value)
  }

  func toggleMute() {
    isMuted.toggle()
    audioController.setMute(isMuted)
  }

  func switchAudioBackend(useDDC: Bool) {
    useDDCAudio = useDDC && ddcController != nil
    audioController.backend = useDDCAudio ? .ddcAudio : .coreAudio
    audioController.readVolume { [weak self] vol, muted in
      DispatchQueue.main.async {
        self?.volume = vol
        self?.isMuted = muted
      }
    }
  }

  func applyResolutionAtSliderIndex(_ idx: Double) {
    let i = max(0, min(sliderModes.count - 1, Int(idx.rounded())))
    guard sliderModes.indices.contains(i) else { return }
    let target = sliderModes[i]
    sliderIndex = Double(i)
    guard target.id != currentMode?.id else { return }
    if resolutionController.applyMode(target.id) {
      currentMode = target
      isHiDPI = target.isHiDPI
      rebuildRefreshRateModes()
    }
  }

  func applyMode(_ mode: DisplayModeItem) {
    if resolutionController.applyMode(mode.id) {
      currentMode = mode
      isHiDPI = mode.isHiDPI
      rebuildSliderModes()
      rebuildRefreshRateModes()
    }
  }

  func toggleHiDPI(_ enabled: Bool) {
    if let applied = resolutionController.setHiDPI(enabled, modes: allModes) {
      currentMode = applied
      isHiDPI = applied.isHiDPI
      rebuildSliderModes()
      rebuildRefreshRateModes()
      statusMessage = "已切换到 \(applied.shortLabel)"
    } else {
      statusMessage = enabled ? "当前显示器无原生 HiDPI 模式，可导出 Override plist" : "未找到 LoDPI 模式"
    }
  }

  func switchInputSource(_ source: DDCInputSource) {
    selectedInputSource = source
    ddcController?.write(vcp: .inputSource, value: source.rawValue) { [weak self] ok in
      DispatchQueue.main.async {
        self?.statusMessage = ok ? "已发送 DDC 切源: \(source.label)" : "DDC 写入失败（请确认显示器已开启 DDC/CI）"
      }
    }
  }

  func exportHiDPIOverride() {
    let defaults = [(1920, 1080), (2048, 1152), (2304, 1296), (2560, 1440), (3008, 1692)]
    guard let generated = ResolutionController.generateHiDPIOverridePlist(
      vendorID: vendorID,
      productID: modelID,
      displayName: name,
      customLogicalResolutions: defaults
    ) else {
      statusMessage = "生成 Override plist 失败"
      return
    }
    let outURL = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Downloads")
      .appendingPathComponent("DisplayProductID-\(String(format: "%x", modelID)).plist")
    do {
      try generated.plistData.write(to: outURL)
      statusMessage = "已导出至 ~/Downloads/\(outURL.lastPathComponent)\n安装路径: \(generated.relativePath)"
    } catch {
      statusMessage = "写入失败: \(error.localizedDescription)"
    }
  }
}

// MARK: - Display Manager
final class DisplayManager: ObservableObject {
  @Published var displays: [DisplayItem] = []

  init() {
    reloadDisplays()
  }

  func reloadDisplays() {
    var displayCount: UInt32 = 0
    CGGetActiveDisplayList(0, nil, &displayCount)
    guard displayCount > 0 else {
      displays = []
      return
    }

    var ids = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
    CGGetActiveDisplayList(displayCount, &ids, &displayCount)

    let avServices = DDCController.discoverExternalAVServices()
    var unusedAVServices = avServices

    var items: [DisplayItem] = []
    for id in ids {
      let screen = NSScreen.screens.first {
        ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == id
      }
      let isBuiltIn = CGDisplayIsBuiltin(id) != 0
      let fallbackName = isBuiltIn ? "Built-in Display" : "External Display #\(id)"
      let name = screen?.localizedName ?? fallbackName

      var ddc: DDCController?
      if !isBuiltIn {
        let model = CGDisplayModelNumber(id)
        if let idx = unusedAVServices.firstIndex(where: { $0.productID == model }) {
          ddc = DDCController(service: unusedAVServices.remove(at: idx).service)
        } else if !unusedAVServices.isEmpty {
          ddc = DDCController(service: unusedAVServices.removeFirst().service)
        }
      }

      items.append(DisplayItem(displayID: id, name: name, ddc: ddc))
    }

    DispatchQueue.main.async {
      self.displays = items
    }
  }
}
