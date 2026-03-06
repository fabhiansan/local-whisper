import AppKit
import Carbon
import HotKey
import Foundation

final class HotKeyService {
    private var hotKey: HotKey?
    private var onToggle: (() -> Void)?
    private var currentKeyValue: Key = .space
    private var currentModifiersValue: NSEvent.ModifierFlags = [.command, .shift]

    private static let keyDefaultsKey = "hotkey_keyCode"
    private static let modifiersDefaultsKey = "hotkey_modifiers"

    func register(onToggle: @escaping () -> Void) {
        self.onToggle = onToggle

        let storedKeyCode = UserDefaults.standard.object(forKey: Self.keyDefaultsKey) as? Int
        let storedModifiers = UserDefaults.standard.object(forKey: Self.modifiersDefaultsKey) as? UInt

        let key = storedKeyCode.flatMap { Key(carbonKeyCode: UInt32($0)) } ?? .space
        let mods = storedModifiers.map(NSEvent.ModifierFlags.init(rawValue:)) ?? [.command, .shift]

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

    var currentKey: Key { currentKeyValue }
    var currentModifiers: NSEvent.ModifierFlags { currentModifiersValue }

    var hotkeyDescription: String {
        var parts: [String] = []
        let mods = currentModifiers
        if mods.contains(.control) { parts.append("^") }
        if mods.contains(.option) { parts.append("\u{2325}") }
        if mods.contains(.shift) { parts.append("\u{21E7}") }
        if mods.contains(.command) { parts.append("\u{2318}") }
        parts.append(currentKey.description)
        return parts.joined()
    }

    private func setupHotKey(key: Key, modifiers: NSEvent.ModifierFlags) {
        hotKey = nil
        currentKeyValue = key
        currentModifiersValue = modifiers
        hotKey = HotKey(key: key, modifiers: modifiers)
        hotKey?.keyDownHandler = { [weak self] in
            self?.onToggle?()
        }
    }
}
