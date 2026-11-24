import AppKit
import Carbon.HIToolbox

/// Public Carbon hot-key registration. Needs no permission.
@MainActor
final class HotkeyBridge {
    static var action: (() -> Void)?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?

    /// Option-Space, the default in ADR-019.
    func register() -> OSStatus {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { HotkeyBridge.action?() } }
            return noErr
        }, 1, &spec, nil, &handler)
        guard installed == noErr else { return installed }
        let identifier = EventHotKeyID(signature: OSType(0x5750_4658), id: 1)
        return RegisterEventHotKey(UInt32(kVK_Space), UInt32(optionKey), identifier,
                                   GetApplicationEventTarget(), 0, &hotKey)
    }

    func unregister() {
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
        hotKey = nil
        handler = nil
        HotkeyBridge.action = nil
    }
}
