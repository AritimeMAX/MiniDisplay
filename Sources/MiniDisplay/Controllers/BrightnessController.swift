import CoreGraphics
import Foundation

enum BrightnessBackend: String {
  case appleDisplayServices = "Apple DisplayServices"
  case ddcHardware = "DDC/CI (VCP 0x10)"
  case softwareGamma = "Gamma 软件调光"
}

// MARK: - Brightness Controller (DisplayServices + DDC/CI + Gamma Fallback)
final class BrightnessController {
  let displayID: CGDirectDisplayID
  let ddc: DDCController?
  let backend: BrightnessBackend

  private var originalRed = [CGGammaValue](repeating: 0, count: 256)
  private var originalGreen = [CGGammaValue](repeating: 0, count: 256)
  private var originalBlue = [CGGammaValue](repeating: 0, count: 256)
  private var hasCapturedGamma = false
  private var softwareBrightness: Double = 1.0
  private var ddcMaxValue: UInt16 = 100

  init(displayID: CGDirectDisplayID, ddc: DDCController?) {
    self.displayID = displayID
    self.ddc = ddc

    if let canChange = PrivateAPIs.shared.displayServicesCanChangeBrightness,
       canChange(displayID) {
      self.backend = .appleDisplayServices
    } else if ddc != nil {
      self.backend = .ddcHardware
    } else {
      self.backend = .softwareGamma
    }
  }

  func readBrightness(completion: @escaping (Double) -> Void) {
    switch backend {
    case .appleDisplayServices:
      var val: Float = 0.5
      if let getFn = PrivateAPIs.shared.displayServicesGetBrightness,
         getFn(displayID, &val) == 0 {
        completion(Double(max(0, min(1, val))))
      } else {
        completion(0.5)
      }
    case .ddcHardware:
      ddc?.read(vcp: .brightness) { [weak self] res in
        guard let res else {
          completion(0.5)
          return
        }
        self?.ddcMaxValue = res.max
        let normalized = Double(res.current) / Double(max(1, res.max))
        completion(max(0, min(1, normalized)))
      }
    case .softwareGamma:
      completion(softwareBrightness)
    }
  }

  func setBrightness(_ normalized: Double) {
    let clamped = max(0.0, min(1.0, normalized))
    switch backend {
    case .appleDisplayServices:
      _ = PrivateAPIs.shared.displayServicesSetBrightness?(displayID, Float(clamped))
    case .ddcHardware:
      let raw = UInt16((clamped * Double(ddcMaxValue)).rounded())
      ddc?.write(vcp: .brightness, value: raw)
    case .softwareGamma:
      applyGammaBrightness(clamped)
    }
  }

  private func applyGammaBrightness(_ value: Double) {
    if !hasCapturedGamma {
      var sampleCount: UInt32 = 0
      if CGGetDisplayTransferByTable(displayID, 256, &originalRed, &originalGreen, &originalBlue, &sampleCount) == .success,
         sampleCount > 0 {
        hasCapturedGamma = true
      } else {
        for i in 0 ..< 256 {
          let v = CGGammaValue(i) / 255.0
          originalRed[i] = v
          originalGreen[i] = v
          originalBlue[i] = v
        }
        hasCapturedGamma = true
      }
    }

    softwareBrightness = value
    // Keep minimum floor at 0.1 so user doesn't accidentally black out the screen completely
    let factor = Float(0.1 + 0.9 * value)
    let r = originalRed.map { $0 * factor }
    let g = originalGreen.map { $0 * factor }
    let b = originalBlue.map { $0 * factor }
    CGSetDisplayTransferByTable(displayID, 256, r, g, b)
  }
}
