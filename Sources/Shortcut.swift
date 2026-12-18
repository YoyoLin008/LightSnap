import Cocoa
import Carbon

/// Store a virtual key and Carbon modifiers together. Labels are presentation only.
struct CaptureShortcut: Equatable {
    let code: UInt32
    let modifiers: UInt32
    static let standard = CaptureShortcut(code: UInt32(kVK_ANSI_3), modifiers: UInt32(cmdKey | shiftKey))
    static let preference = "captureShortcut"
    static let flags: [(NSEvent.ModifierFlags, UInt32, String)] = [
        (.control, UInt32(controlKey), "⌃"), (.option, UInt32(optionKey), "⌥"),
        (.shift, UInt32(shiftKey), "⇧"), (.command, UInt32(cmdKey), "⌘")
    ]
    static func mask(_ flags: NSEvent.ModifierFlags) -> UInt32 {
        Self.flags.reduce(0) { $1.0.isSubset(of: flags) ? $0 | $1.1 : $0 }
    }
    static func symbols(_ mask: UInt32) -> String {
        flags.reduce("") { $0 + (mask & $1.1 != 0 ? $1.2 : "") }
    }
    static let functionKeys: [Int] = [
        kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
        kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20
    ]
    static let special: [Int:String] = [
        kVK_Tab:"⇥", kVK_Return:"↩", kVK_Delete:"⌫", kVK_ForwardDelete:"⌦",
        kVK_UpArrow:"↑", kVK_DownArrow:"↓", kVK_LeftArrow:"←", kVK_RightArrow:"→",
        kVK_Home:"↖", kVK_End:"↘", kVK_PageUp:"⇞", kVK_PageDown:"⇟", kVK_Help:"Help",
        kVK_ANSI_Keypad0:"Num 0", kVK_ANSI_Keypad1:"Num 1", kVK_ANSI_Keypad2:"Num 2",
        kVK_ANSI_Keypad3:"Num 3", kVK_ANSI_Keypad4:"Num 4", kVK_ANSI_Keypad5:"Num 5",
        kVK_ANSI_Keypad6:"Num 6", kVK_ANSI_Keypad7:"Num 7", kVK_ANSI_Keypad8:"Num 8",
        kVK_ANSI_Keypad9:"Num 9", kVK_ANSI_KeypadDecimal:"Num .", kVK_ANSI_KeypadEnter:"Num ↩",
        kVK_ANSI_KeypadPlus:"Num +", kVK_ANSI_KeypadMinus:"Num −", kVK_ANSI_KeypadMultiply:"Num ×",
        kVK_ANSI_KeypadDivide:"Num ÷", kVK_ANSI_KeypadEquals:"Num ="
    ]
    static func keyName(_ code: UInt32) -> String? {
        if code == kVK_Space { return tr("空格", "Space") }
        if let name = special[Int(code)] { return name }
        if let i = functionKeys.firstIndex(of: Int(code)) { return "F\(i+1)" }
        // An ASCII-capable layout also works while the Chinese input method is active.
        guard code <= 127, code != kVK_Escape,
              let layout = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(layout, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        var state: UInt32 = 0, count = 0
        var chars = [UniChar](repeating: 0, count: 8)
        let result = UCKeyTranslate(UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self),
                                    UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                                    UInt32(kUCKeyTranslateNoDeadKeysMask), &state, chars.count, &count, &chars)
        guard result == noErr, count > 0, chars[0] >= 32, chars[0] < 0xf700 else { return nil }
        return String(utf16CodeUnits: chars, count: count).uppercased()
    }
    var title: String { Self.symbols(modifiers) + (Self.keyName(code) ?? "?") }
    var isValid: Bool {
        let allowed = UInt32(cmdKey | optionKey | controlKey | shiftKey)
        let modified = modifiers & UInt32(cmdKey | optionKey | controlKey) != 0
        return modifiers & ~allowed == 0 && (modified || Self.functionKeys.contains(Int(code))) &&
               Self.keyName(code) != nil
    }
    var usedBySystem: Bool {
        var entries: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&entries) == noErr,
              let list = entries?.takeRetainedValue() as? [[String:Any]] else { return false }
        return list.contains {
            ($0[kHISymbolicHotKeyEnabled as String] as? Bool) == true &&
            ($0[kHISymbolicHotKeyCode as String] as? UInt32) == code &&
            ($0[kHISymbolicHotKeyModifiers as String] as? UInt32) == modifiers
        }
    }
    static func load(from defaults: UserDefaults) -> Self {
        guard let dict = defaults.dictionary(forKey: preference),
              let code = dict["code"] as? UInt32, let modifiers = dict["modifiers"] as? UInt32 else { return .standard }
        let shortcut = Self(code: code, modifiers: modifiers)
        return shortcut.isValid ? shortcut : .standard
    }
    func save(to defaults: UserDefaults) {
        if self == .standard { defaults.removeObject(forKey: Self.preference) }
        else { defaults.set(["code": Int(code), "modifiers": Int(modifiers)], forKey: Self.preference) }
    }
}

/// A failed change must not cost the user their existing working shortcut.
final class HotKeyBinding {
    private var ref: EventHotKeyRef?
    private(set) var id: UInt32 = 0
    private(set) var active: CaptureShortcut?
    func bind(_ key: CaptureShortcut) -> OSStatus {
        if active == key { return noErr }
        guard key.isValid else { return OSStatus(paramErr) }
        guard !key.usedBySystem else { return OSStatus(eventHotKeyExistsErr) }
        var candidate: EventHotKeyRef?
        let next = id &+ 1
        let result = RegisterEventHotKey(key.code, key.modifiers,
                          EventHotKeyID(signature: captureSignature, id: next),
                          GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &candidate)
        guard result == noErr, let candidate else { return result == noErr ? OSStatus(paramErr) : result }
        if let ref {
            let status = UnregisterEventHotKey(ref)
            if status != noErr {
                UnregisterEventHotKey(candidate)
                return status
            }
        }
        ref = candidate
        active = key
        id = next
        return noErr
    }
    deinit { if let ref { UnregisterEventHotKey(ref) } }
}

extension SettingsState {
    func beginShortcutEntry() {
        shortcutProblem = ""
        heldKeys = ""
        listening = true
    }
    func endShortcutEntry() {
        if listening { listening = false }
        if !heldKeys.isEmpty { heldKeys = "" }
    }
}

extension Hub {
    var shortcutTitle: String { settings.shortcut.title }
    var hotStatus: OSStatus { settings.hotStatus }
    var shortcutHint: String { hotStatus == noErr ? shortcutTitle : tr("快捷键未启用", "Shortcut unavailable") }

    func applyShortcut(_ key: CaptureShortcut, atLaunch: Bool = false) {
        settings.endShortcutEntry()
        let result = binding.bind(key)
        if result == noErr {
            if !atLaunch { key.save(to: prefs) }
            settings.hotStatus = noErr
            settings.shortcut = key
            settings.shortcutProblem = ""
        } else {
            if binding.active == nil {
                settings.hotStatus = result
                settings.shortcut = key
            }
            let reason = key.usedBySystem
                ? tr("\(key.title) 已被 macOS 使用。", "macOS already uses \(key.title). ")
                : tr("\(key.title) 无法注册，可能已被占用。", "\(key.title) is unavailable. ")
            let fallback = binding.active.map { tr("仍使用 \($0.title)。", "\($0.title) is still active.") }
                ?? tr("请换一个组合。", "Try another shortcut.")
            settings.shortcutProblem = reason + fallback
        }
        status.button?.toolTip = "LightSnap   " + shortcutHint
        if !atLaunch && !inCapture { diagnostic("ready") }
    }

    // Read keyboard input only while this app's recording field is active.
    func consumeShortcutEntry(_ event: NSEvent) -> Bool {
        guard settings.listening else { return false }
        guard let window = preferencesWindow, window.isKeyWindow,
              settings.page == .keys, window.attachedSheet == nil else {
            settings.endShortcutEntry()
            return false
        }
        let flags = CaptureShortcut.mask(event.modifierFlags)
        if event.type == .flagsChanged {
            settings.heldKeys = CaptureShortcut.symbols(flags)
            return false
        }
        guard !event.isARepeat else { return true }
        if event.keyCode == kVK_Escape {
            settings.endShortcutEntry()
            settings.shortcutProblem = ""
        } else {
            let candidate = CaptureShortcut(code: UInt32(event.keyCode), modifiers: flags)
            if candidate.isValid {
                applyShortcut(candidate)
            } else {
                settings.shortcutProblem = tr("请搭配 ⌘、⌥ 或 ⌃，也可以单独用 F1–F20。", "Include ⌘, ⌥, or ⌃, or use F1–F20 alone.")
            }
        }
        return true
    }

    func handleCaptureShortcut() {
        // The current hotkey arrives as a Carbon event even when the field is focused.
        if settings.listening {
            settings.endShortcutEntry()
            settings.shortcutProblem = ""
        } else {
            trigger()
        }
    }
}
