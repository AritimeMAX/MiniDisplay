import AppKit
import Carbon
import Foundation

// MARK: - Serializable Shortcut Model
struct KeyCombo: Codable, Equatable {
  var keyCode: UInt32
  var carbonModifiers: UInt32

  var displayString: String {
    var s = ""
    if carbonModifiers & UInt32(controlKey) != 0 { s += "⌃" }
    if carbonModifiers & UInt32(optionKey) != 0 { s += "⌥" }
    if carbonModifiers & UInt32(shiftKey) != 0 { s += "⇧" }
    if carbonModifiers & UInt32(cmdKey) != 0 { s += "⌘" }
    s += Self.keyCodeToString(keyCode)
    return s
  }

  static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
    var mods: UInt32 = 0
    if flags.contains(.control) { mods |= UInt32(controlKey) }
    if flags.contains(.option) { mods |= UInt32(optionKey) }
    if flags.contains(.shift) { mods |= UInt32(shiftKey) }
    if flags.contains(.command) { mods |= UInt32(cmdKey) }
    return mods
  }

  private static func keyCodeToString(_ code: UInt32) -> String {
    let map: [UInt32: String] = [
      0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
      11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
      18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5", 24: "=", 25: "9", 26: "7",
      27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P",
      37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M", 47: ".",
      49: "Space", 50: "`",
      122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
      123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
    return map[code] ?? "#\(code)"
  }
}

enum InputShortcutAction: String, CaseIterable, Identifiable, Codable {
  case cycle = "cycle"
  case displayPort1 = "dp1"
  case displayPort2 = "dp2"
  case hdmi1 = "hdmi1"
  case hdmi2 = "hdmi2"
  case usbC = "usbc"

  var id: String { rawValue }

  var hotKeyID: UInt32 {
    switch self {
    case .cycle: return 100
    case .displayPort1: return 101
    case .displayPort2: return 102
    case .hdmi1: return 103
    case .hdmi2: return 104
    case .usbC: return 105
    }
  }

  var title: String {
    switch self {
    case .cycle: return "轮换输入源"
    case .displayPort1: return "DisplayPort 1"
    case .displayPort2: return "DisplayPort 2"
    case .hdmi1: return "HDMI 1"
    case .hdmi2: return "HDMI 2"
    case .usbC: return "USB-C / DP Alt"
    }
  }

  var targetSource: DDCInputSource? {
    switch self {
    case .cycle: return nil
    case .displayPort1: return .displayPort1
    case .displayPort2: return .displayPort2
    case .hdmi1: return .hdmi1
    case .hdmi2: return .hdmi2
    case .usbC: return .usbC
    }
  }

  var defaultCombo: KeyCombo {
    let mods = UInt32(controlKey | optionKey | cmdKey)
    switch self {
    case .cycle: return KeyCombo(keyCode: 34, carbonModifiers: mods)        // ⌃⌥⌘I
    case .displayPort1: return KeyCombo(keyCode: 18, carbonModifiers: mods) // ⌃⌥⌘1
    case .displayPort2: return KeyCombo(keyCode: 19, carbonModifiers: mods) // ⌃⌥⌘2
    case .hdmi1: return KeyCombo(keyCode: 20, carbonModifiers: mods)        // ⌃⌥⌘3
    case .hdmi2: return KeyCombo(keyCode: 21, carbonModifiers: mods)        // ⌃⌥⌘4
    case .usbC: return KeyCombo(keyCode: 23, carbonModifiers: mods)         // ⌃⌥⌘5
    }
  }
}

// MARK: - Carbon Global HotKey Manager
final class InputSourceHotKeyManager: ObservableObject {
  static let shared = InputSourceHotKeyManager()

  @Published var bindings: [InputShortcutAction: KeyCombo] = [:]
  @Published var hiddenSources: Set<UInt16> = []
  @Published var lastTriggeredInfo: String?

  private static let signature: OSType = 0x4D4E_4449 // 'MNDI'
  private static let storageKey = "MiniDisplay.InputSourceHotKeys.v1"
  private static let hiddenSourcesKey = "MiniDisplay.HiddenInputSources.v1"

  private var hotKeyRefs: [UInt32: EventHotKeyRef] = [:]
  private var eventHandlerRef: EventHandlerRef?
  private weak var displayManager: DisplayManager?

  var visibleSources: [DDCInputSource] {
    let list = DDCInputSource.allCases.filter { !hiddenSources.contains($0.rawValue) }
    return list.isEmpty ? [.hdmi1, .displayPort1] : list
  }

  var visibleShortcutActions: [InputShortcutAction] {
    InputShortcutAction.allCases.filter { action in
      guard let src = action.targetSource else { return true } // always keep .cycle
      return !hiddenSources.contains(src.rawValue)
    }
  }

  private init() {
    loadHiddenSources()
    loadBindings()
    installHandler()
  }

  func attach(displayManager: DisplayManager) {
    self.displayManager = displayManager
    registerAll()
  }

  func isSourceVisible(_ source: DDCInputSource) -> Bool {
    !hiddenSources.contains(source.rawValue)
  }

  func toggleSourceVisibility(_ source: DDCInputSource) {
    if hiddenSources.contains(source.rawValue) {
      hiddenSources.remove(source.rawValue)
    } else {
      // Keep at least one input source visible
      guard visibleSources.count > 1 else { return }
      hiddenSources.insert(source.rawValue)
    }
    saveHiddenSources()
    registerAll()
  }

  func setBinding(_ combo: KeyCombo?, for action: InputShortcutAction) {
    if let combo {
      bindings[action] = combo
    } else {
      bindings.removeValue(forKey: action)
    }
    saveBindings()
    registerAll()
  }

  func resetDefaults() {
    var defaults: [InputShortcutAction: KeyCombo] = [:]
    for action in InputShortcutAction.allCases {
      defaults[action] = action.defaultCombo
    }
    bindings = defaults
    hiddenSources = Set(
      DDCInputSource.allCases
        .filter { $0 != .hdmi1 && $0 != .displayPort1 }
        .map(\.rawValue)
    )
    saveHiddenSources()
    saveBindings()
    registerAll()
  }

  private func loadHiddenSources() {
    if let saved = UserDefaults.standard.array(forKey: Self.hiddenSourcesKey) as? [Int] {
      hiddenSources = Set(saved.map { UInt16($0) })
      return
    }
    // Default visible: HDMI 1 (Mac) + DisplayPort 1 (PC); hide unused inputs
    hiddenSources = Set(
      DDCInputSource.allCases
        .filter { $0 != .hdmi1 && $0 != .displayPort1 }
        .map(\.rawValue)
    )
  }

  private func saveHiddenSources() {
    let arr = hiddenSources.map { Int($0) }
    UserDefaults.standard.set(arr, forKey: Self.hiddenSourcesKey)
  }

  private func loadBindings() {
    if let data = UserDefaults.standard.data(forKey: Self.storageKey),
       let decoded = try? JSONDecoder().decode([String: KeyCombo].self, from: data) {
      var map: [InputShortcutAction: KeyCombo] = [:]
      for (k, v) in decoded {
        if let act = InputShortcutAction(rawValue: k) {
          map[act] = v
        }
      }
      bindings = map
      return
    }
    for action in InputShortcutAction.allCases {
      bindings[action] = action.defaultCombo
    }
  }

  private func saveBindings() {
    var raw: [String: KeyCombo] = [:]
    for (k, v) in bindings {
      raw[k.rawValue] = v
    }
    if let data = try? JSONEncoder().encode(raw) {
      UserDefaults.standard.set(data, forKey: Self.storageKey)
    }
  }

  private func installHandler() {
    var eventType = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard),
      eventKind: UInt32(kEventHotKeyPressed)
    )
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, eventRef, _ -> OSStatus in
        guard let eventRef else { return OSStatus(eventNotHandledErr) }
        var hotKeyID = EventHotKeyID()
        let status = GetEventParameter(
          eventRef,
          EventParamName(kEventParamDirectObject),
          EventParamType(typeEventHotKeyID),
          nil,
          MemoryLayout<EventHotKeyID>.size,
          nil,
          &hotKeyID
        )
        guard status == noErr else { return status }
        DispatchQueue.main.async {
          InputSourceHotKeyManager.shared.handleHotKey(id: hotKeyID.id)
        }
        return noErr
      },
      1,
      &eventType,
      nil,
      &eventHandlerRef
    )
  }

  private func registerAll() {
    for (_, ref) in hotKeyRefs {
      UnregisterEventHotKey(ref)
    }
    hotKeyRefs.removeAll()

    for (action, combo) in bindings {
      if let src = action.targetSource, !isSourceVisible(src) {
        continue
      }
      var ref: EventHotKeyRef?
      let hkID = EventHotKeyID(signature: Self.signature, id: action.hotKeyID)
      let status = RegisterEventHotKey(
        combo.keyCode,
        combo.carbonModifiers,
        hkID,
        GetApplicationEventTarget(),
        0,
        &ref
      )
      if status == noErr, let ref {
        hotKeyRefs[action.hotKeyID] = ref
      }
    }
  }

  private func handleHotKey(id: UInt32) {
    guard let action = InputShortcutAction.allCases.first(where: { $0.hotKeyID == id }),
          let manager = displayManager else { return }

    let ddcDisplays = manager.displays.filter { $0.ddcController != nil }
    guard !ddcDisplays.isEmpty else {
      lastTriggeredInfo = "未检测到支持 DDC 的外接显示器"
      return
    }

    // Prefer the external display currently containing the mouse cursor
    let mouseLoc = NSEvent.mouseLocation
    let targetDisplay: DisplayItem
    if let hoveredScreen = NSScreen.screens.first(where: { NSMouseInRect(mouseLoc, $0.frame, false) }),
       let screenID = hoveredScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
       let match = ddcDisplays.first(where: { $0.id == screenID }) {
      targetDisplay = match
    } else {
      targetDisplay = ddcDisplays[0]
    }

    let nextSource: DDCInputSource
    if let explicit = action.targetSource {
      nextSource = explicit
    } else {
      let pool = visibleSources
      if let idx = pool.firstIndex(of: targetDisplay.selectedInputSource) {
        nextSource = pool[(idx + 1) % pool.count]
      } else {
        nextSource = pool[0]
      }
    }

    targetDisplay.switchInputSource(nextSource)
    lastTriggeredInfo = "\(targetDisplay.name) → \(nextSource.label)"
  }
}
