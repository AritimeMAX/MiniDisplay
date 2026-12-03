import CoreGraphics
import Foundation

struct DisplayModeItem: Identifiable, Hashable {
  let id: Int32 // CGS modeNumber
  let width: Int
  let height: Int
  let refreshRate: Int
  let density: Float
  let depth: Int

  var isHiDPI: Bool { density >= 2.0 }

  var pixelWidth: Int { Int(Float(width) * density) }
  var pixelHeight: Int { Int(Float(height) * density) }

  var shortLabel: String {
    "\(width) × \(height)\(isHiDPI ? " HiDPI" : "")"
  }

  var fullLabel: String {
    let hz = refreshRate > 0 ? " @ \(refreshRate)Hz" : ""
    let dpi = isHiDPI ? " (HiDPI)" : ""
    return "\(width) × \(height)\(dpi)\(hz)"
  }
}

// MARK: - Resolution & HiDPI Controller
final class ResolutionController {
  let displayID: CGDirectDisplayID

  init(displayID: CGDirectDisplayID) {
    self.displayID = displayID
  }

  func currentModeNumber() -> Int32 {
    var modeNum: Int32 = -1
    PrivateAPIs.shared.cgsGetCurrentDisplayMode?(displayID, &modeNum)
    return modeNum
  }

  /// True physical panel pixel width (e.g. 3840 on 4K), avoiding 2x scaled HiDPI framebuffers like 6720.
  func nativePanelWidth(modes: [DisplayModeItem]) -> Int {
    // 1. Check CGDisplayMode ioFlags for kDisplayModeNativeFlag (0x02000000)
    let opts = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
    if let cgModes = CGDisplayCopyAllDisplayModes(displayID, opts) as? [CGDisplayMode] {
      let nativeFlag: UInt32 = 0x0200_0000
      if let native = cgModes.first(where: { ($0.ioFlags & nativeFlag) != 0 }) {
        return native.pixelWidth
      }
    }
    // 2. Fallback: largest LoDPI (1x) width is the physical panel width
    if let maxLoDPI = modes.filter({ !$0.isHiDPI }).map(\.width).max(), maxLoDPI > 0 {
      return maxLoDPI
    }
    return modes.map(\.width).max() ?? 1920
  }

  /// Return all raw CGS display modes (preserving different refresh rates for the same resolution).
  func listAllRawModes() -> [DisplayModeItem] {
    guard let getCount = PrivateAPIs.shared.cgsGetNumberOfDisplayModes,
          let getDesc = PrivateAPIs.shared.cgsGetDisplayModeDescriptionOfLength else {
      return []
    }

    var count: Int32 = 0
    getCount(displayID, &count)
    guard count > 0 else { return [] }

    var result: [DisplayModeItem] = []
    let descSize = Int32(MemoryLayout<CGSDisplayModeDescription>.size)

    for i in 0 ..< count {
      var desc = CGSDisplayModeDescription()
      withUnsafeMutableBytes(of: &desc) { rawBuf in
        if let base = rawBuf.baseAddress {
          getDesc(displayID, i, base, descSize)
        }
      }
      guard desc.width >= 640, desc.height >= 400 else { continue }

      result.append(
        DisplayModeItem(
          id: Int32(desc.modeNumber),
          width: Int(desc.width),
          height: Int(desc.height),
          refreshRate: Int(desc.freq),
          density: desc.density,
          depth: Int(desc.depth)
        )
      )
    }
    return result
  }

  /// Enumerate deduplicated display modes (by width/height/isHiDPI, keeping highest refresh rate).
  func listModes(from rawModes: [DisplayModeItem]? = nil) -> [DisplayModeItem] {
    let source = rawModes ?? listAllRawModes()
    var bestByKey: [String: DisplayModeItem] = [:]

    for item in source {
      let key = "\(item.width)x\(item.height)_\(item.isHiDPI ? "hi" : "lo")"
      if let existing = bestByKey[key] {
        if item.refreshRate > existing.refreshRate || (item.refreshRate == existing.refreshRate && item.depth > existing.depth) {
          bestByKey[key] = item
        }
      } else {
        bestByKey[key] = item
      }
    }

    return bestByKey.values.sorted { lhs, rhs in
      if lhs.width != rhs.width { return lhs.width < rhs.width }
      if lhs.height != rhs.height { return lhs.height < rhs.height }
      return lhs.isHiDPI && !rhs.isHiDPI
    }
  }

  /// Available refresh-rate modes for a given logical resolution and HiDPI flag (deduplicated by Hz).
  func refreshRateModes(matching target: DisplayModeItem, in rawModes: [DisplayModeItem]) -> [DisplayModeItem] {
    var bestByHz: [Int: DisplayModeItem] = [:]
    for m in rawModes where m.width == target.width && m.height == target.height && m.isHiDPI == target.isHiDPI && m.refreshRate > 0 {
      if let existing = bestByHz[m.refreshRate] {
        if m.depth > existing.depth {
          bestByHz[m.refreshRate] = m
        }
      } else {
        bestByHz[m.refreshRate] = m
      }
    }
    return bestByHz.values.sorted { $0.refreshRate > $1.refreshRate }
  }

  @discardableResult
  func applyMode(_ modeNumber: Int32) -> Bool {
    guard let configureMode = PrivateAPIs.shared.cgsConfigureDisplayMode else { return false }
    var config: CGDisplayConfigRef?
    guard CGBeginDisplayConfiguration(&config) == .success else { return false }
    let err = configureMode(config, displayID, modeNumber)
    if err != .success {
      CGCancelDisplayConfiguration(config)
      return false
    }
    return CGCompleteDisplayConfiguration(config, .permanently) == .success
  }

  /// Toggle HiDPI for the current logical resolution (or nearest matching width if exact match is unavailable).
  @discardableResult
  func setHiDPI(_ enabled: Bool, modes: [DisplayModeItem]) -> DisplayModeItem? {
    let curNum = currentModeNumber()
    let current = modes.first(where: { $0.id == curNum })
    let targetW = current?.width ?? Int(CGDisplayPixelsWide(displayID))
    let targetH = current?.height ?? Int(CGDisplayPixelsHigh(displayID))

    let candidates = modes.filter { $0.isHiDPI == enabled }
    guard !candidates.isEmpty else { return nil }

    let chosen = candidates.min { a, b in
      let da = abs(a.width - targetW) + abs(a.height - targetH)
      let db = abs(b.width - targetW) + abs(b.height - targetH)
      return da < db
    }
    if let chosen, applyMode(chosen.id) {
      return chosen
    }
    return nil
  }

  /// Generate a macOS Display Override plist for custom HiDPI resolutions.
  /// Install path: /Library/Displays/Contents/Resources/Overrides/DisplayVendorID-<hex>/DisplayProductID-<hex>
  static func generateHiDPIOverridePlist(
    vendorID: UInt32,
    productID: UInt32,
    displayName: String,
    customLogicalResolutions: [(Int, Int)]
  ) -> (relativePath: String, plistData: Data)? {
    var scaleResolutions: [Data] = []
    for (w, h) in customLogicalResolutions {
      // macOS scale-resolutions stores big-endian 32-bit pixel dimensions (2x for HiDPI) + flags 0x00000001 0x00200000
      let pw = UInt32(w * 2).bigEndian
      let ph = UInt32(h * 2).bigEndian
      let flag1 = UInt32(0x0000_0001).bigEndian
      let flag2 = UInt32(0x0020_0000).bigEndian
      var bytes = Data()
      withUnsafeBytes(of: pw) { bytes.append(contentsOf: $0) }
      withUnsafeBytes(of: ph) { bytes.append(contentsOf: $0) }
      withUnsafeBytes(of: flag1) { bytes.append(contentsOf: $0) }
      withUnsafeBytes(of: flag2) { bytes.append(contentsOf: $0) }
      scaleResolutions.append(bytes)
    }

    let dict: [String: Any] = [
      "DisplayProductName": "\(displayName) (HiDPI Override)",
      "DisplayVendorID": Int(vendorID),
      "DisplayProductID": Int(productID),
      "scale-resolutions": scaleResolutions,
    ]

    guard let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) else {
      return nil
    }
    let vendorHex = String(format: "%x", vendorID)
    let productHex = String(format: "%x", productID)
    let relPath = "/Library/Displays/Contents/Resources/Overrides/DisplayVendorID-\(vendorHex)/DisplayProductID-\(productHex)"
    return (relPath, data)
  }
}
