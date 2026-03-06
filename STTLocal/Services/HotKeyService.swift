import AppKit
import Carbon
import HotKey
import Foundation

final class HotKeyService {
    private var hotKey: HotKey?
    private var onToggle: (() -> Void)?

    private static let keyDefaultsKey = "hotkey_keyCode"
    private static let modifiersDefaultsKey = "hotkey_modifiers"

    func register(onToggle: @escaping () -> Void) {
        self.onToggle = onToggle

        let keyCode = UInt32(UserDefaults.standard.integer(forKey: Self.keyDefaultsKey))
        let modifiers = UInt32(UserDefaults.standard.integer(forKey: Self.modifiersDefaultsKey))

        let key: Key
        let mods: NSEvent.ModifierFlags

        if keyCode != 0 {
            key = Key(carbonKeyCode: keyCode) ?? .space
            mods = NSEvent.ModifierFlags(rawValue: UInt(modifiers))
        } else {
            // Default: Cmd+Shift+Space
            key = .space
            mods = [.command, .shift]
        }

        setupHotKey(key: key, modifiers: mods)
    }

    func unregister() {
        hotKey = nil
        onToggle = nil
    }

    func updateHotKey(key: Key, modifiers: NSEvent.ModifierFlags) {
        UserDefaults.standard.set(Int(key.carbonKeyCode), forKey: Self.keyDefaultsKey)
        UserDefaults.standard.set(Int(modifiers.rawValue), forKey: Self.modifiersDefaultsKey)
        setupHotKey(key: key, modifiers: modifiers)
    }

    private func setupHotKey(key: Key, modifiers: NSEvent.ModifierFlags) {
        hotKey = nil
        hotKey = HotKey(key: key, modifiers: modifiers)
        hotKey?.keyDownHandler = { [weak self] in
            self?.onToggle?()
        }
    }
}
