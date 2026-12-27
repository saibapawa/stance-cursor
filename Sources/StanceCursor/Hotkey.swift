import Carbon.HIToolbox

/// A global shortcut, through Carbon's hot keys, which need no permission. One at a time.
@MainActor
enum Hotkey {
    private static var action: (() -> Void)?

    /// `modifiers` are Carbon's (`controlKey`, `optionKey`, `cmdKey`). Returns `noErr` on success.
    static func register(keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> OSStatus {
        self.action = action
        var pressed = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, _ in
                // Carbon delivers its events on the main thread.
                MainActor.assumeIsolated { Hotkey.action?() }
                return noErr
            },
            1, &pressed, nil, nil)
        guard status == noErr else { return status }
        var ref: EventHotKeyRef?
        // "STNC", to tell our hot key from others.
        return RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: 0x53544E43, id: 1),
            GetApplicationEventTarget(), 0, &ref)
    }
}
