import CoreGraphics
import Foundation
import IOKit

// MARK: - DDC/CI VCP Codes (MCCS Standard)
enum VCPCode: UInt8 {
  case brightness = 0x10
  case contrast = 0x12
  case inputSource = 0x60
  case audioVolume = 0x62
  case audioMute = 0x8D
  case powerMode = 0xD6
}

enum DDCInputSource: UInt16, CaseIterable, Identifiable {
  case vga1 = 0x01
  case dvi1 = 0x03
  case displayPort1 = 0x0F
  case displayPort2 = 0x10
  case hdmi1 = 0x11
  case hdmi2 = 0x12
  case usbC = 0x1B

  var id: UInt16 { rawValue }

  var label: String {
    switch self {
    case .vga1: return "VGA 1 (0x01)"
    case .dvi1: return "DVI 1 (0x03)"
    case .displayPort1: return "DisplayPort 1 (0x0F)"
    case .displayPort2: return "DisplayPort 2 (0x10)"
    case .hdmi1: return "HDMI 1 (0x11)"
    case .hdmi2: return "HDMI 2 (0x12)"
    case .usbC: return "USB-C / DP Alt (0x1B)"
    }
  }
}

struct DDCReadResult {
  let current: UInt16
  let max: UInt16
}

// MARK: - Apple Silicon DDC/CI Controller
final class DDCController {
  private let service: CFTypeRef
  private let queue = DispatchQueue(label: "local.minidisplay.ddcQueue", qos: .userInitiated)
  // Latest-value coalescing for rapid slider drags
  private let pendingLock = NSLock()
  private var pendingWrites: [UInt8: UInt16] = [:]
  private var isDraining = false

  private static let standardChipAddress: UInt32 = 0x37
  // MCDP2900/VMM7100 HDMI adapters use 0xB7
  private static let mcdpChipAddress: UInt32 = 0xB7
  private static let dataAddress: UInt32 = 0x51

  init(service: CFTypeRef) {
    self.service = service
  }

  /// Discover all external Apple Silicon DCPAVServiceProxy services.
  static func discoverExternalAVServices() -> [(service: CFTypeRef, productID: UInt32?, vendorID: UInt32?, location: String)] {
    guard let createFn = PrivateAPIs.shared.ioAVServiceCreateWithService else { return [] }
    var results: [(CFTypeRef, UInt32?, UInt32?, String)] = []

    var iterator: io_iterator_t = 0
    let matching = IOServiceMatching("DCPAVServiceProxy")
    guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
      return []
    }
    defer { IOObjectRelease(iterator) }

    var entry = IOIteratorNext(iterator)
    while entry != 0 {
      defer {
        IOObjectRelease(entry)
        entry = IOIteratorNext(iterator)
      }

      let location =
        (IORegistryEntryCreateCFProperty(entry, "Location" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? ""
      // Skip embedded/built-in panel (usually "Embedded")
      if location == "Embedded" { continue }

      if let avService = createFn(kCFAllocatorDefault, entry)?.takeRetainedValue() {
        var vendorID: UInt32?
        var productID: UInt32?
        if let copyEDID = PrivateAPIs.shared.ioAVServiceCopyEDID,
           let edidData = copyEDID(avService)?.takeRetainedValue() as Data?,
           edidData.count >= 12 {
          // EDID bytes 8..9: big-endian manufacturer ID; bytes 10..11: little-endian product code
          vendorID = UInt32(edidData[8]) << 8 | UInt32(edidData[9])
          productID = UInt32(edidData[10]) | (UInt32(edidData[11]) << 8)
        }
        results.append((avService, productID, vendorID, location))
      }
    }
    return results
  }

  func write(vcp: VCPCode, value: UInt16, completion: ((Bool) -> Void)? = nil) {
    // Coalesce rapid slider drags for brightness/volume so I2C queue never backs up
    if completion == nil && (vcp == .brightness || vcp == .audioVolume) {
      pendingLock.lock()
      pendingWrites[vcp.rawValue] = value
      let shouldStart = !isDraining
      if shouldStart { isDraining = true }
      pendingLock.unlock()

      if shouldStart {
        queue.async { [weak self] in
          self?.drainPendingWrites()
        }
      }
      return
    }

    queue.async { [service] in
      let ok = Self.writeSync(service: service, command: vcp.rawValue, value: value)
      completion?(ok)
    }
  }

  private func drainPendingWrites() {
    while true {
      pendingLock.lock()
      guard let (cmd, val) = pendingWrites.first else {
        isDraining = false
        pendingLock.unlock()
        return
      }
      pendingWrites.removeValue(forKey: cmd)
      pendingLock.unlock()

      _ = Self.writeSync(service: service, command: cmd, value: val)
    }
  }

  func read(vcp: VCPCode, completion: @escaping (DDCReadResult?) -> Void) {
    queue.async { [service] in
      let res = Self.readSync(service: service, command: vcp.rawValue)
      completion(res)
    }
  }

  private static func writeSync(service: CFTypeRef, command: UInt8, value: UInt16) -> Bool {
    guard let writeFn = PrivateAPIs.shared.ioAVServiceWriteI2C else { return false }
    var packet: [UInt8] = [
      0x84,
      0x03,
      command,
      UInt8((value >> 8) & 0xFF),
      UInt8(value & 0xFF),
      0x00,
    ]
    var checksum: UInt8 = 0x6E ^ 0x51
    for i in 0 ..< (packet.count - 1) {
      checksum ^= packet[i]
    }
    packet[packet.count - 1] = checksum

    var success = false
    for chip in [standardChipAddress, mcdpChipAddress] {
      for _ in 0 ..< 2 {
        let kr = packet.withUnsafeMutableBytes { buf -> IOReturn in
          writeFn(service, chip, dataAddress, buf.baseAddress!, UInt32(buf.count))
        }
        usleep(10_000)
        if kr == KERN_SUCCESS {
          success = true
        }
      }
      if success { break }
    }
    return success
  }

  private static func readSync(service: CFTypeRef, command: UInt8) -> DDCReadResult? {
    guard let writeFn = PrivateAPIs.shared.ioAVServiceWriteI2C,
          let readFn = PrivateAPIs.shared.ioAVServiceReadI2C else { return nil }

    var request: [UInt8] = [0x82, 0x01, command, 0x00]
    request[3] = 0x6E ^ 0x51 ^ request[0] ^ request[1] ^ request[2]

    for _ in 0 ..< 3 {
      let wkr = request.withUnsafeMutableBytes { buf -> IOReturn in
        writeFn(service, standardChipAddress, dataAddress, buf.baseAddress!, UInt32(buf.count))
      }
      if wkr != KERN_SUCCESS {
        usleep(20_000)
        continue
      }
      usleep(40_000)

      var reply = [UInt8](repeating: 0, count: 12)
      let rkr = reply.withUnsafeMutableBytes { buf -> IOReturn in
        readFn(service, standardChipAddress, 0x00, buf.baseAddress!, UInt32(buf.count))
      }
      if rkr == KERN_SUCCESS, reply[2] == 0x02, reply[3] == 0x00, reply[4] == command {
        let maxVal = (UInt16(reply[6]) << 8) | UInt16(reply[7])
        let curVal = (UInt16(reply[8]) << 8) | UInt16(reply[9])
        return DDCReadResult(current: curVal, max: maxVal == 0 ? 100 : maxVal)
      }
      usleep(20_000)
    }
    return nil
  }
}
