import AppKit
import Carbon

struct Shortcut: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32
    var keyLabel: String
    var label: String {
        var text = ""
        if modifiers & UInt32(controlKey) != 0 { text += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { text += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { text += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { text += "⌘" }
        return text + keyLabel
    }
    static let startDefault = Shortcut(keyCode: 18, modifiers: 0, keyLabel: "1")
    static let stopDefault = Shortcut(keyCode: 19, modifiers: 0, keyLabel: "2")
    static func from(event: NSEvent) -> Shortcut? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        guard !flags.intersection([.command, .control, .option]).isEmpty || [18, 19].contains(event.keyCode) else { return nil }
        guard let key = event.charactersIgnoringModifiers?.uppercased(), !key.isEmpty,
              ![36, 48, 51, 53, 117].contains(event.keyCode) else { return nil }
        var mods: UInt32 = 0
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        return Shortcut(keyCode: UInt32(event.keyCode), modifiers: mods, keyLabel: key)
    }
    static func load(_ name: String, fallback: Shortcut, defaults: UserDefaults = .standard) -> Shortcut {
        guard let data = defaults.data(forKey: name),
              let shortcut = try? JSONDecoder().decode(Shortcut.self, from: data),
              (shortcut.modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 || [18, 19].contains(shortcut.keyCode)) else { return fallback }
        return shortcut
    }
    func save(_ name: String, defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: name) }
    }
}

@MainActor
final class GlobalHotkeys {
    private var references: [EventHotKeyRef] = []
    private var eventHandler: EventHandlerRef?
    private var handlerStatus: OSStatus = noErr
    private var activePair: (Shortcut, Shortcut)?
    var isRegistered: Bool { activePair != nil }
    var onStart: (() -> Void)?
    var onStop: (() -> Void)?
    init() {
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let context = Unmanaged.passUnretained(self).toOpaque()
        handlerStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard result == noErr else { return result }
            guard identifier.signature == 0x48434C50 else { return OSStatus(eventNotHandledErr) }
            let manager = Unmanaged<GlobalHotkeys>.fromOpaque(context).takeUnretainedValue()
            let id = identifier.id
            Task { @MainActor in
                guard manager.isRegistered else { return }
                if id == 1 { manager.onStart?() }
                if id == 2 { manager.onStop?() }
            }
            return noErr
        }, 1, &event, context, &eventHandler)
    }
    func configure(start: Shortcut, stop: Shortcut) throws {
        guard handlerStatus == noErr else {
            throw HearClipError.message("系统快捷键处理器初始化失败（\(handlerStatus)）。请退出后重新打开。")
        }
        guard start.keyCode != stop.keyCode || start.modifiers != stop.modifiers else {
            throw HearClipError.message("开始和结束不能使用同一个快捷键。")
        }
        let previous = activePair
        unregister()
        do {
            try register(start, id: 1)
            try register(stop, id: 2)
            activePair = (start, stop)
        } catch {
            unregister()
            if let previous {
                do {
                    try register(previous.0, id: 1)
                    try register(previous.1, id: 2)
                    activePair = previous
                } catch { unregister() }
            }
            throw error
        }
    }
    func disable() { unregister() }

    private func register(_ shortcut: Shortcut, id: UInt32) throws {
        var reference: EventHotKeyRef?
        // Shared registration can report success even if another app owns
        // this key. Request an explicit conflict so the switch stays accurate.
        let status = RegisterEventHotKey(shortcut.keyCode, shortcut.modifiers,
                                         EventHotKeyID(signature: 0x48434C50, id: id),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        guard status == noErr, let reference else {
            throw HearClipError.message("快捷键 \(shortcut.label) 注册失败，可能已被占用，请换一组（\(status)）。")
        }
        references.append(reference)
    }
    private func unregister() {
        for reference in references { UnregisterEventHotKey(reference) }
        references.removeAll()
        activePair = nil
    }
    deinit {
        for reference in references { UnregisterEventHotKey(reference) }
        if let eventHandler { RemoveEventHandler(eventHandler) }
    }
}
