import Carbon.HIToolbox

/// "STNC", to tell our hot keys from others.
private let signature: OSType = 0x53544E43

/// Global shortcuts, through Carbon's hot keys, which need no permission. A hot key takes its
/// key from every app while it is registered.
@MainActor
enum Hotkey {
    private static var actions: [UInt32: () -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var handlerInstalled = false

    /// `modifiers` are Carbon's (`controlKey`, `optionKey`, `cmdKey`), or 0 for none. Registering
    /// an `id` again replaces it. Returns `noErr` on success.
    @discardableResult
    static func register(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> OSStatus {
        if !handlerInstalled {
            var pressed = EventTypeSpec(
                eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            let status = InstallEventHandler(
                GetApplicationEventTarget(),
                { _, event, _ in
                    var key = EventHotKeyID()
                    let status = GetEventParameter(
                        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &key)
                    guard status == noErr, key.signature == signature else { return OSStatus(eventNotHandledErr) }
                    // Carbon delivers its events on the main thread.
                    MainActor.assumeIsolated { Hotkey.actions[key.id]?() }
                    return noErr
                },
                1, &pressed, nil, nil)
            guard status == noErr else { return status }
            handlerInstalled = true
        }
        unregister(id: id)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(keyCode), UInt32(modifiers), EventHotKeyID(signature: signature, id: id),
            GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return status }
        refs[id] = ref
        actions[id] = action
        return noErr
    }

    static func unregister(id: UInt32) {
        if let ref = refs.removeValue(forKey: id) { UnregisterEventHotKey(ref) }
        actions[id] = nil
    }
}
