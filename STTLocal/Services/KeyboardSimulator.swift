import ApplicationServices
import Foundation

enum KeyboardSimulator {
    private static let maxCharsPerEvent = 20

    static func typeText(_ text: String) {
        let utf16 = Array(text.utf16)
        var offset = 0

        while offset < utf16.count {
            let end = min(offset + maxCharsPerEvent, utf16.count)
            let chunk = Array(utf16[offset..<end])

            chunk.withUnsafeBufferPointer { buffer in
                guard let baseAddress = buffer.baseAddress else { return }

                if let keyDown = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true) {
                    keyDown.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: baseAddress)
                    keyDown.post(tap: .cghidEventTap)
                }

                if let keyUp = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: false) {
                    keyUp.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: baseAddress)
                    keyUp.post(tap: .cghidEventTap)
                }
            }

            offset = end
        }
    }

    static func checkAccessibilityPermission(prompt: Bool = true) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue(): prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }
}
