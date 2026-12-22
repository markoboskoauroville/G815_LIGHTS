// HotKey.swift (v44): the keys that work in every app. Marko, 22.12.2026: "When I press F3, I want to see Claude
// application jump in front and color this key in my keyboard to be red."
//
// The class is Voice to Text's (MANTRA_VOICE_TO_TEXT mac/Sources/Hands.swift): a Carbon hot key, no permission needed,
// and the key does not reach the front app. F1 and F2 are Voice to Text's.

import AppKit
import Carbon.HIToolbox

final class HotKey {
    static var handlers: [UInt32: () -> Void] = [:]
    private var ref: EventHotKeyRef?
    private static var installed = false

    init?(code: UInt32, id: UInt32, _ handler: @escaping () -> Void) {
        if !HotKey.installed {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                  MemoryLayout<EventHotKeyID>.size, nil, &hk)
                DispatchQueue.main.async { HotKey.handlers[hk.id]?() }
                return noErr
            }, 1, &spec, nil, nil)
            HotKey.installed = true
        }
        HotKey.handlers[id] = handler
        let hkID = EventHotKeyID(signature: OSType(0x4738_3135), id: id)       // 'G815'
        guard RegisterEventHotKey(code, 0, hkID, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
    }

    deinit { if let ref { UnregisterEventHotKey(ref) } }
}

/// a key that brings an app to the front, and wears its colour in every bank
struct AppKey {
    let key: String        // the key's light index in layout.json
    let legend: String
    let code: UInt32
    let bundle: String
    let app: String
    let light: KeyLight

    static let all = [
        AppKey(key: "39", legend: "F3", code: UInt32(kVK_F3), bundle: "com.anthropic.claudefordesktop", app: "Claude",
               light: KeyLight(c: "ff0000", b: 100)),
        // v45: "make F4 bring Firefox in the foreground, same as we have F3 for Claude"
        AppKey(key: "3a", legend: "F4", code: UInt32(kVK_F4), bundle: "org.mozilla.firefox", app: "Firefox",
               light: KeyLight(c: "ff5000", b: 100)),
    ]
    static let lights = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0.light) })
    /// the window's line of keys that work now
    static var line: String { all.map { "\($0.legend) brings \($0.app) to the front" }.joined(separator: " · ") }

    private static var held: [HotKey] = []
    static func start() {
        for (i, k) in all.enumerated() {
            if let h = HotKey(code: k.code, id: UInt32(i + 1), { k.open() }) {
                held.append(h); Store.log("app key: \(k.legend) → \(k.app)")
            } else { Store.log("app key: \(k.legend) refused, another app holds it") }
        }
    }

    /// through LaunchServices: started when it is not running, its window back when it was closed
    func open() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) else {
            Store.log("app key: \(app) is not installed"); return
        }
        let c = NSWorkspace.OpenConfiguration()
        c.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: c) { _, e in
            Store.log("app key: \(legend) → \(app)" + (e.map { " failed: \($0.localizedDescription)" } ?? ""))
        }
    }
}
