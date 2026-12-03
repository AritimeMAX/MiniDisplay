import CoreGraphics
import Foundation
import IOKit

// MARK: - CGS Display Mode Description (SkyLight / CoreGraphics Private)
// Matches the layout used by CGSGetDisplayModeDescriptionOfLength in macOS SkyLight.framework.
struct CGSDisplayModeDescription {
  var modeNumber: UInt32 = 0
  var flags: UInt32 = 0
  var width: UInt32 = 0
  var height: UInt32 = 0
  var depth: UInt32 = 0
  var dc2: (UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32, UInt32) = (
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
  )
  var dc4: UInt16 = 0
  var freq: UInt16 = 0
  var dc5: (UInt32, UInt32, UInt32, UInt32) = (0, 0, 0, 0)
  var density: Float = 1.0
}

// MARK: - Dynamic Private Framework Loader
final class PrivateAPIs {
  static let shared = PrivateAPIs()

  // DisplayServices.framework
  typealias DisplayServicesCanChangeBrightnessFn = @convention(c) (CGDirectDisplayID) -> Bool
  typealias DisplayServicesGetBrightnessFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
  typealias DisplayServicesSetBrightnessFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

  let displayServicesCanChangeBrightness: DisplayServicesCanChangeBrightnessFn?
  let displayServicesGetBrightness: DisplayServicesGetBrightnessFn?
  let displayServicesSetBrightness: DisplayServicesSetBrightnessFn?

  // SkyLight.framework (CGS Display Modes)
  typealias CGSGetNumberOfDisplayModesFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>) -> Void
  typealias CGSGetDisplayModeDescriptionOfLengthFn = @convention(c) (CGDirectDisplayID, Int32, UnsafeMutableRawPointer, Int32) -> Void
  typealias CGSGetCurrentDisplayModeFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Int32>) -> Void
  typealias CGSConfigureDisplayModeFn = @convention(c) (CGDisplayConfigRef?, CGDirectDisplayID, Int32) -> CGError

  let cgsGetNumberOfDisplayModes: CGSGetNumberOfDisplayModesFn?
  let cgsGetDisplayModeDescriptionOfLength: CGSGetDisplayModeDescriptionOfLengthFn?
  let cgsGetCurrentDisplayMode: CGSGetCurrentDisplayModeFn?
  let cgsConfigureDisplayMode: CGSConfigureDisplayModeFn?

  // IOKit.framework (Apple Silicon IOAVService for DDC/CI)
  typealias IOAVServiceRef = CFTypeRef
  typealias IOAVServiceCreateWithServiceFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
  typealias IOAVServiceReadI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
  typealias IOAVServiceWriteI2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
  typealias IOAVServiceCopyEDIDFn = @convention(c) (CFTypeRef) -> Unmanaged<CFData>?

  let ioAVServiceCreateWithService: IOAVServiceCreateWithServiceFn?
  let ioAVServiceReadI2C: IOAVServiceReadI2CFn?
  let ioAVServiceWriteI2C: IOAVServiceWriteI2CFn?
  let ioAVServiceCopyEDID: IOAVServiceCopyEDIDFn?

  private init() {
    let dsHandle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY)
    self.displayServicesCanChangeBrightness = Self.load(dsHandle, "DisplayServicesCanChangeBrightness")
    self.displayServicesGetBrightness = Self.load(dsHandle, "DisplayServicesGetBrightness")
    self.displayServicesSetBrightness = Self.load(dsHandle, "DisplayServicesSetBrightness")

    let slHandle = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY)
    self.cgsGetNumberOfDisplayModes = Self.load(slHandle, "CGSGetNumberOfDisplayModes")
    self.cgsGetDisplayModeDescriptionOfLength = Self.load(slHandle, "CGSGetDisplayModeDescriptionOfLength")
    self.cgsGetCurrentDisplayMode = Self.load(slHandle, "CGSGetCurrentDisplayMode")
    self.cgsConfigureDisplayMode = Self.load(slHandle, "CGSConfigureDisplayMode")

    let ioHandle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
    self.ioAVServiceCreateWithService = Self.load(ioHandle, "IOAVServiceCreateWithService")
    self.ioAVServiceReadI2C = Self.load(ioHandle, "IOAVServiceReadI2C")
    self.ioAVServiceWriteI2C = Self.load(ioHandle, "IOAVServiceWriteI2C")
    self.ioAVServiceCopyEDID = Self.load(ioHandle, "IOAVServiceCopyEDID")
  }

  private static func load<T>(_ handle: UnsafeMutableRawPointer?, _ symbol: String) -> T? {
    guard let handle, let ptr = dlsym(handle, symbol) else { return nil }
    return unsafeBitCast(ptr, to: T.self)
  }
}
