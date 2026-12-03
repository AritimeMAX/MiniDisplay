import AudioToolbox
import CoreAudio
import Foundation

enum AudioBackend: String {
  case coreAudio = "系统 CoreAudio"
  case ddcAudio = "显示器 DDC (VCP 0x62/0x8D)"
}

// MARK: - Audio Controller (CoreAudio + DDC/CI)
final class AudioController {
  let ddc: DDCController?
  var backend: AudioBackend

  init(ddc: DDCController?) {
    self.ddc = ddc
    // Auto-select DDC audio when default output device (e.g. HDMI monitor XG27UCG) does not support CoreAudio volume
    if ddc != nil && !Self.isDefaultOutputCoreAudioVolumeSettable() {
      self.backend = .ddcAudio
    } else {
      self.backend = .coreAudio
    }
  }

  private static func isDefaultOutputCoreAudioVolumeSettable() -> Bool {
    var deviceID = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var defAddr = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &defAddr, 0, nil, &size, &deviceID) == noErr,
          deviceID != 0 else {
      return false
    }

    var vmvcAddr = AudioObjectPropertyAddress(
      mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
      mScope: kAudioDevicePropertyScopeOutput,
      mElement: kAudioObjectPropertyElementMain
    )
    var settable: DarwinBoolean = false
    if AudioObjectHasProperty(deviceID, &vmvcAddr),
       AudioObjectIsPropertySettable(deviceID, &vmvcAddr, &settable) == noErr,
       settable.boolValue {
      return true
    }

    for elem: UInt32 in [kAudioObjectPropertyElementMain, 1] {
      var scalarAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyVolumeScalar,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: elem
      )
      settable = false
      if AudioObjectHasProperty(deviceID, &scalarAddr),
         AudioObjectIsPropertySettable(deviceID, &scalarAddr, &settable) == noErr,
         settable.boolValue {
        return true
      }
    }
    return false
  }

  // MARK: - CoreAudio Default Output Device
  private func defaultOutputDeviceID() -> AudioDeviceID? {
    var deviceID = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal,
      mElement: kAudioObjectPropertyElementMain
    )
    let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID)
    return status == noErr && deviceID != 0 ? deviceID : nil
  }

  func readVolume(completion: @escaping (_ volume: Double, _ muted: Bool) -> Void) {
    switch backend {
    case .coreAudio:
      guard let dev = defaultOutputDeviceID() else {
        completion(0.5, false)
        return
      }
      var vol: Float32 = 0.5
      var volSize = UInt32(MemoryLayout<Float32>.size)
      var vmvcAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      var scalarAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyVolumeScalar,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      if AudioObjectHasProperty(dev, &vmvcAddr) {
        AudioObjectGetPropertyData(dev, &vmvcAddr, 0, nil, &volSize, &vol)
      } else if AudioObjectHasProperty(dev, &scalarAddr) {
        AudioObjectGetPropertyData(dev, &scalarAddr, 0, nil, &volSize, &vol)
      } else {
        scalarAddr.mElement = 1
        if AudioObjectHasProperty(dev, &scalarAddr) {
          AudioObjectGetPropertyData(dev, &scalarAddr, 0, nil, &volSize, &vol)
        }
      }

      var muteVal: UInt32 = 0
      var muteSize = UInt32(MemoryLayout<UInt32>.size)
      var muteAddr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      AudioObjectGetPropertyData(dev, &muteAddr, 0, nil, &muteSize, &muteVal)
      completion(Double(max(0, min(1, vol))), muteVal != 0)

    case .ddcAudio:
      ddc?.read(vcp: .audioVolume) { res in
        if let res {
          let norm = Double(res.current) / Double(max(1, res.max))
          completion(max(0, min(1, norm)), false)
        } else {
          completion(0.5, false)
        }
      }
    }
  }

  func setVolume(_ normalized: Double) {
    let clamped = max(0.0, min(1.0, normalized))
    switch backend {
    case .coreAudio:
      guard let dev = defaultOutputDeviceID() else { return }
      var vol = Float32(clamped)
      let size = UInt32(MemoryLayout<Float32>.size)
      var vmvcAddr = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      if AudioObjectHasProperty(dev, &vmvcAddr) {
        AudioObjectSetPropertyData(dev, &vmvcAddr, 0, nil, size, &vol)
      } else {
        // Fallback to per-channel scalar volume ('volm') when VirtualMainVolume is unsupported
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
          var scalarAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyVolumeScalar,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: element
          )
          if AudioObjectHasProperty(dev, &scalarAddr) {
            AudioObjectSetPropertyData(dev, &scalarAddr, 0, nil, size, &vol)
          }
        }
      }

    case .ddcAudio:
      let raw = UInt16((clamped * 100.0).rounded())
      ddc?.write(vcp: .audioVolume, value: raw)
    }
  }

  func setMute(_ muted: Bool) {
    switch backend {
    case .coreAudio:
      guard let dev = defaultOutputDeviceID() else { return }
      var muteVal: UInt32 = muted ? 1 : 0
      let size = UInt32(MemoryLayout<UInt32>.size)
      var addr = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyMute,
        mScope: kAudioDevicePropertyScopeOutput,
        mElement: kAudioObjectPropertyElementMain
      )
      AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &muteVal)

    case .ddcAudio:
      // MCCS VCP 0x8D: 1 = Mute, 2 = Unmute
      ddc?.write(vcp: .audioMute, value: muted ? 1 : 2)
    }
  }
}
