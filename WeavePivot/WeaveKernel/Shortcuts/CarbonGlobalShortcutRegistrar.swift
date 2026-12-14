import Carbon.HIToolbox
import Foundation
#if canImport(WeavePluginKit)
import WeavePluginKit
#endif

/// Public Carbon HIToolbox global hotkey registrar (CORE-02).
/// Uses `RegisterEventHotKey` / `InstallEventHandler` exclusively — requires zero TCC permissions.
@MainActor
public final class CarbonGlobalShortcutRegistrar: GlobalShortcutRegistrar {
    private static let signature: OSType = 0x5750_484B // 'WPHK'

    private final class CallbackBox: @unchecked Sendable {
        weak var owner: CarbonGlobalShortcutRegistrar?
        init(owner: CarbonGlobalShortcutRegistrar) { self.owner = owner }
    }

    private struct ActiveRegistration {
        var hotKeyRef: EventHotKeyRef?
        let combination: KeyCombination
        let handler: @MainActor () -> Void
    }

    private var eventHandler: EventHandlerRef?
    private var retainedCallbackBox: UnsafeMutableRawPointer?
    private var nextID: UInt32 = 1
    private var registrations: [UInt32: ActiveRegistration] = [:]
    private var isSuspended = false

    public init() {}

    isolated deinit {
        unregisterAll()
    }

    /// Converts platform-independent `ShortcutModifiers` into Carbon modifier flags.
    public nonisolated static func carbonModifiers(from modifiers: ShortcutModifiers) -> UInt32 {
        var mask: UInt32 = 0
        if modifiers.contains(.command) { mask |= UInt32(cmdKey) }
        if modifiers.contains(.option) { mask |= UInt32(optionKey) }
        if modifiers.contains(.control) { mask |= UInt32(controlKey) }
        if modifiers.contains(.shift) { mask |= UInt32(shiftKey) }
        return mask
    }

    public func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        if suspended {
            for id in registrations.keys {
                if let hotKeyRef = registrations[id]?.hotKeyRef {
                    UnregisterEventHotKey(hotKeyRef)
                    registrations[id]?.hotKeyRef = nil
                }
            }
        } else {
            guard !registrations.isEmpty, installEventHandlerIfNeeded() == noErr else { return }
            for id in registrations.keys.sorted() {
                guard let entry = registrations[id], entry.hotKeyRef == nil else { continue }
                let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
                var hotKeyRef: EventHotKeyRef?
                let status = RegisterEventHotKey(
                    entry.combination.keyCode,
                    Self.carbonModifiers(from: entry.combination.modifiers),
                    hotKeyID,
                    GetApplicationEventTarget(),
                    0,
                    &hotKeyRef
                )
                if status == noErr, let hotKeyRef {
                    registrations[id]?.hotKeyRef = hotKeyRef
                }
            }
        }
    }

    public func register(
        combination: KeyCombination,
        handler: @escaping @MainActor () -> Void
    ) -> GlobalShortcutRegistrationResult {
        // Reject exact duplicates within this registrar cleanly before hitting Carbon.
        if registrations.values.contains(where: { $0.combination == combination }) {
            return .failed(osStatus: OSStatus(eventHotKeyExistsErr))
        }

        let id = nextID
        nextID &+= 1
        if nextID == 0 { nextID = 1 }

        if isSuspended {
            registrations[id] = ActiveRegistration(
                hotKeyRef: nil,
                combination: combination,
                handler: handler
            )
            return .registered(GlobalShortcutRegistrationToken(id: id))
        }

        let installStatus = installEventHandlerIfNeeded()
        guard installStatus == noErr else {
            return .failed(osStatus: installStatus)
        }

        let hotKeyID = EventHotKeyID(signature: Self.signature, id: id)
        var hotKeyRef: EventHotKeyRef?
        let status = RegisterEventHotKey(
            combination.keyCode,
            Self.carbonModifiers(from: combination.modifiers),
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )

        guard status == noErr, let hotKeyRef else {
            if registrations.isEmpty { removeEventHandlerIfInstalled() }
            return .failed(osStatus: status == noErr ? OSStatus(eventInternalErr) : status)
        }

        registrations[id] = ActiveRegistration(
            hotKeyRef: hotKeyRef,
            combination: combination,
            handler: handler
        )
        return .registered(GlobalShortcutRegistrationToken(id: id))
    }

    public func unregister(token: GlobalShortcutRegistrationToken) {
        guard let removed = registrations.removeValue(forKey: token.id) else { return }
        if let hotKeyRef = removed.hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
        }
        if registrations.isEmpty {
            removeEventHandlerIfInstalled()
        }
    }

    public func unregisterAll() {
        for registration in registrations.values {
            if let hotKeyRef = registration.hotKeyRef {
                UnregisterEventHotKey(hotKeyRef)
            }
        }
        registrations.removeAll()
        removeEventHandlerIfInstalled()
    }

    private func handleHotKey(id: UInt32) {
        registrations[id]?.handler()
    }

    private func installEventHandlerIfNeeded() -> OSStatus {
        guard eventHandler == nil else { return noErr }
        let box = CallbackBox(owner: self)
        let pointer = Unmanaged.passRetained(box).toOpaque()
        var spec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        var installedRef: EventHandlerRef?
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let event, let userData else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let paramStatus = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard paramStatus == noErr, hotKeyID.signature == CarbonGlobalShortcutRegistrar.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let box = Unmanaged<CallbackBox>.fromOpaque(userData).takeUnretainedValue()
                let triggeredID = hotKeyID.id
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        box.owner?.handleHotKey(id: triggeredID)
                    }
                }
                return noErr
            },
            1,
            &spec,
            pointer,
            &installedRef
        )
        if status == noErr, let installedRef {
            eventHandler = installedRef
            retainedCallbackBox = pointer
        } else {
            Unmanaged<CallbackBox>.fromOpaque(pointer).release()
        }
        return status
    }

    private func removeEventHandlerIfInstalled() {
        if let eventHandler {
            RemoveEventHandler(eventHandler)
            self.eventHandler = nil
        }
        if let retainedCallbackBox {
            Unmanaged<CallbackBox>.fromOpaque(retainedCallbackBox).release()
            self.retainedCallbackBox = nil
        }
    }
}
