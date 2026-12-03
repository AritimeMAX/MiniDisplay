import AppKit
import QuartzCore
import SwiftUI

// MARK: - Menu Bar Manager
final class AppMenuManager: NSObject, NSApplicationDelegate, NSPopoverDelegate {
  private var statusItem: NSStatusItem!
  private var popover: NSPopover!
  private var contextMenu: NSMenu!
  private var outsideClickMonitor: Any?
  private let displayManager = DisplayManager()

  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    InputSourceHotKeyManager.shared.attach(displayManager: displayManager)

    // Default menu bar icon position near the far right (smaller value = closer to Control Center / Clock)
    let autosaveKey = "MiniDisplay.StatusItem"
    let posKey = "NSStatusItem Preferred Position \(autosaveKey)"
    if UserDefaults.standard.object(forKey: posKey) == nil {
      UserDefaults.standard.set(10.0, forKey: posKey)
    }

    statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    statusItem.autosaveName = autosaveKey
    if let button = statusItem.button {
      button.image = NSImage(systemSymbolName: "display", accessibilityDescription: "MiniDisplay")
      button.action = #selector(handleStatusBarClick(_:))
      button.target = self
      button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    contextMenu = NSMenu()
    let refreshItem = NSMenuItem(title: "重新扫描显示器", action: #selector(refreshDisplays(_:)), keyEquivalent: "r")
    refreshItem.target = self
    contextMenu.addItem(refreshItem)
    contextMenu.addItem(.separator())
    let quitItem = NSMenuItem(title: "退出 MiniDisplay", action: #selector(quitApp(_:)), keyEquivalent: "q")
    quitItem.target = self
    contextMenu.addItem(quitItem)

    popover = NSPopover()
    popover.behavior = .applicationDefined
    popover.animates = false
    popover.delegate = self
    let hosting = NSHostingController(rootView: AppMenuView(manager: displayManager))
    hosting.sizingOptions = .preferredContentSize
    _ = hosting.view // Pre-warm SwiftUI view hierarchy on launch
    popover.contentViewController = hosting
  }

  @objc private func handleStatusBarClick(_ sender: AnyObject?) {
    guard let event = NSApp.currentEvent else {
      togglePopover(sender)
      return
    }
    if event.type == .rightMouseUp || (event.type == .leftMouseUp && event.modifierFlags.contains(.control)) {
      if popover.isShown {
        popover.performClose(sender)
      }
      statusItem.menu = contextMenu
      statusItem.button?.performClick(nil)
      statusItem.menu = nil
    } else {
      togglePopover(sender)
    }
  }

  @objc private func refreshDisplays(_ sender: AnyObject?) {
    displayManager.reloadDisplays()
  }

  @objc private func quitApp(_ sender: AnyObject?) {
    NSApplication.shared.terminate(nil)
  }

  private var isClosingPopover = false

  @objc private func togglePopover(_ sender: AnyObject?) {
    guard let button = statusItem.button else { return }
    if popover.isShown {
      fadeOutAndClosePopover()
    } else {
      isClosingPopover = false
      if displayManager.displays.isEmpty {
        displayManager.reloadDisplays()
      }
      NSApp.activate(ignoringOtherApps: true)
      popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
      if let win = popover.contentViewController?.view.window {
        win.alphaValue = 1.0
        win.makeKey()
      }
      startOutsideClickMonitor()
    }
  }

  private func startOutsideClickMonitor() {
    stopOutsideClickMonitor()
    outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
      guard let self, self.popover.isShown else { return }
      self.fadeOutAndClosePopover()
    }
  }

  private func stopOutsideClickMonitor() {
    if let monitor = outsideClickMonitor {
      NSEvent.removeMonitor(monitor)
      outsideClickMonitor = nil
    }
  }

  private func fadeOutAndClosePopover() {
    guard !isClosingPopover else { return }
    stopOutsideClickMonitor()
    guard let win = popover.contentViewController?.view.window else {
      popover.close()
      return
    }
    isClosingPopover = true
    NSAnimationContext.runAnimationGroup({ ctx in
      ctx.duration = 0.24
      ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
      win.animator().alphaValue = 0.0
    }, completionHandler: { [weak self] in
      guard let self else { return }
      self.popover.close()
      win.alphaValue = 1.0
      self.isClosingPopover = false
    })
  }
}

let app = NSApplication.shared
let delegate = AppMenuManager()
app.delegate = delegate
app.run()
