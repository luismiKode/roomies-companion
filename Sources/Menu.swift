// SPDX-License-Identifier: GPL-3.0-or-later
// El icono de la barra de menús de la versión para repartir (-D MENU): cómo va la conexión, arrancar con el Mac y salir.
#if MENU
import AppKit
import ServiceManagement

final class Menu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    override init() {
        super.init()
        NSApplication.shared.setActivationPolicy(.accessory)
        item.button?.image = NSImage(systemSymbolName: "house.fill", accessibilityDescription: marca)
        let m = NSMenu(); m.delegate = self; m.autoenablesItems = false
        item.menu = m
    }

    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        m.addItem(withTitle: radio.estado, action: nil, keyEquivalent: "").isEnabled = false
        m.addItem(.separator())
        let s = SMAppService.mainApp.status
        let i = m.addItem(withTitle: s == .requiresApproval ? "Open at Login (allow it in System Settings)" : "Open at Login", action: #selector(alInicio), keyEquivalent: "")
        i.target = self; i.state = s == .enabled ? .on : .off
        m.addItem(.separator())
        m.addItem(withTitle: "Quit \(marca)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
    }

    @objc private func alInicio() {
        let s = SMAppService.mainApp
        if s.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return }
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSLog("%@: %@", marca, error.localizedDescription) }
    }
}
#endif
