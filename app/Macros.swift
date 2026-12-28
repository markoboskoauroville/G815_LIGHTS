// Macros.swift — macros for the G815 (Marko, 8.10.2026: "when user presses MR button ... it will be able to create
// macros and the macros will be stored on local computer and updated every time the computer starts. The same
// principles of memory handling as light color ... macro can be run with any key on the keyboard of course G1 to G5,
// but anyone can be assigned as macro trigger. Let's build macro editor and macro recorder").
//
// Kept like the colours: every macro in ~/.g815/settings.json, and each bank M1 M2 M3 says which key plays which.
// Nothing goes into the keyboard's memory; the app is the one that plays them, from login on.
//
// Two ways in. G1–G5 and MR speak HID++ (features 0x8010 G-keys, 0x8030 MR; they arrive through Wire as the
// keyboard's own news). v18: G1–G5 are under the app's control in every bank (Store.syncGKeys), so they never type
// F1–F5 and MR is always heard; a G key with no macro does nothing. Every other key is caught by macOS's event tap, which needs Accessibility
// (System Settings › Privacy & Security › Accessibility); playing a macro needs the same permission. The trigger key
// itself is swallowed, so it types nothing. Modifiers (CTRL SHIFT ALT ⌘), the media keys and ☼ cannot be triggers.
//
// MR on the keyboard (the Logitech way): MR (its light on) → the key to play it → type → MR. The new macro is
// named after the key and put on it in the bank now chosen. MR while waiting for the key cancels.

import AppKit
import ApplicationServices
import Combine

/// one step: a key pressed or let go (the Mac's virtual key code), a wait, or a text typed as it is
struct MacroStep: Codable, Equatable, Identifiable {
    var uid = UUID().uuidString
    var kind = "key"           // "key", "wait", "text"
    var code = 0
    var down = true
    var ms = 0
    var text = ""
    var id: String { uid }

    static func key(_ code: Int, _ down: Bool) -> MacroStep { var s = MacroStep(); s.code = code; s.down = down; return s }
    static func wait(_ ms: Int) -> MacroStep { var s = MacroStep(); s.kind = "wait"; s.ms = ms; return s }
    static func typed(_ t: String) -> MacroStep { var s = MacroStep(); s.kind = "text"; s.text = t; return s }

    init() {}
    init(from d: Decoder) throws {
        let k = try d.container(keyedBy: CodingKeys.self)
        uid = try k.decodeIfPresent(String.self, forKey: .uid) ?? UUID().uuidString
        kind = try k.decodeIfPresent(String.self, forKey: .kind) ?? "key"
        code = try k.decodeIfPresent(Int.self, forKey: .code) ?? 0
        down = try k.decodeIfPresent(Bool.self, forKey: .down) ?? true
        ms = try k.decodeIfPresent(Int.self, forKey: .ms) ?? 0
        text = try k.decodeIfPresent(String.self, forKey: .text) ?? ""
    }
}

struct Macro: Codable, Equatable, Identifiable {
    var uid = UUID().uuidString
    var name: String
    var steps: [MacroStep] = []
    var id: String { uid }

    init(name: String, steps: [MacroStep] = []) { self.name = name; self.steps = steps }
    init(from d: Decoder) throws {
        let k = try d.container(keyedBy: CodingKeys.self)
        uid = try k.decodeIfPresent(String.self, forKey: .uid) ?? UUID().uuidString
        name = try k.decodeIfPresent(String.self, forKey: .name) ?? "MACRO"
        steps = try k.decodeIfPresent([MacroStep].self, forKey: .steps) ?? []
    }
}

/// the keyboard's keys in the Mac's words: light index → HID usage → virtual key code, and names to show
enum KeyCodes {
    /// marks the events a macro posts, so the tap lets them through and never records or triggers on them
    static let magic: Int64 = 0x6815
    static let gKeys = ["b4", "b5", "b6", "b7", "b8"]

    /// HID usage (keyboard page) → the Mac's virtual key code
    static let byUsage: [Int: Int] = [
        0x04: 0x00, 0x05: 0x0B, 0x06: 0x08, 0x07: 0x02, 0x08: 0x0E, 0x09: 0x03, 0x0A: 0x05, 0x0B: 0x04, 0x0C: 0x22,
        0x0D: 0x26, 0x0E: 0x28, 0x0F: 0x25, 0x10: 0x2E, 0x11: 0x2D, 0x12: 0x1F, 0x13: 0x23, 0x14: 0x0C, 0x15: 0x0F,
        0x16: 0x01, 0x17: 0x11, 0x18: 0x20, 0x19: 0x09, 0x1A: 0x0D, 0x1B: 0x07, 0x1C: 0x10, 0x1D: 0x06,
        0x1E: 0x12, 0x1F: 0x13, 0x20: 0x14, 0x21: 0x15, 0x22: 0x17, 0x23: 0x16, 0x24: 0x1A, 0x25: 0x1C, 0x26: 0x19, 0x27: 0x1D,
        0x28: 0x24, 0x29: 0x35, 0x2A: 0x33, 0x2B: 0x30, 0x2C: 0x31, 0x2D: 0x1B, 0x2E: 0x18, 0x2F: 0x21, 0x30: 0x1E,
        0x31: 0x2A, 0x32: 0x2A, 0x33: 0x29, 0x34: 0x27, 0x35: 0x32, 0x36: 0x2B, 0x37: 0x2F, 0x38: 0x2C, 0x39: 0x39,
        0x3A: 0x7A, 0x3B: 0x78, 0x3C: 0x63, 0x3D: 0x76, 0x3E: 0x60, 0x3F: 0x61, 0x40: 0x62, 0x41: 0x64, 0x42: 0x65,
        0x43: 0x6D, 0x44: 0x67, 0x45: 0x6F, 0x46: 0x69, 0x47: 0x6B, 0x48: 0x71,
        0x49: 0x72, 0x4A: 0x73, 0x4B: 0x74, 0x4C: 0x75, 0x4D: 0x77, 0x4E: 0x79, 0x4F: 0x7C, 0x50: 0x7B, 0x51: 0x7D, 0x52: 0x7E,
        0x53: 0x47, 0x54: 0x4B, 0x55: 0x43, 0x56: 0x4E, 0x57: 0x45, 0x58: 0x4C, 0x59: 0x53, 0x5A: 0x54, 0x5B: 0x55,
        0x5C: 0x56, 0x5D: 0x57, 0x5E: 0x58, 0x5F: 0x59, 0x60: 0x5B, 0x61: 0x5C, 0x62: 0x52, 0x63: 0x41, 0x65: 0x6E,
        0xE0: 0x3B, 0xE1: 0x38, 0xE2: 0x3A, 0xE3: 0x37, 0xE4: 0x3E, 0xE5: 0x3C, 0xE6: 0x3D, 0xE7: 0x36,
    ]

    /// the modifiers: their flag, held while a macro plays them; they are never triggers
    static let modifier: [Int: CGEventFlags] = [
        0x38: .maskShift, 0x3C: .maskShift, 0x3B: .maskControl, 0x3E: .maskControl,
        0x3A: .maskAlternate, 0x3D: .maskAlternate, 0x37: .maskCommand, 0x36: .maskCommand,
    ]

    /// light index → HID usage: letters, digits and most keys usage - 3, modifiers usage - 0x78 (lights.swift)
    static func usage(_ light: Int) -> Int? {
        if (0x68...0x6F).contains(light) { return light + 0x78 }
        if (0x01...0x62).contains(light) { return light + 3 }
        return nil
    }

    static func code(forKey id: String) -> Int? {
        guard let l = Int(id, radix: 16), let u = usage(l) else { return nil }
        return byUsage[u]
    }

    /// names where the legend is not enough (keypad, two ←, the modifiers' sides, space)
    static let names: [String: String] = [
        "25": "RETURN", "27": "BACKSPACE", "29": "SPACE", "4c": "RIGHT", "4d": "LEFT", "4e": "DOWN", "4f": "UP",
        "68": "L CTRL", "69": "L SHIFT", "6a": "L ALT", "6b": "L ⌘", "6c": "R CTRL", "6d": "R SHIFT", "6e": "ALT GR", "6f": "R ⌘",
        "50": "NUM LOCK", "55": "NUM ENTER",
    ]

    static func name(_ k: KeyCap) -> String {
        if let n = names[k.id] { return n }
        if let l = Int(k.id, radix: 16), (0x51...0x60).contains(l) { return "NUM " + k.l }
        return k.l
    }
}

/// v40: what the key taps decide from, kept ready by Macros on the main thread and read on the taps' threads under a short
/// lock. The taps never touch the store, the window or anything that can wait.
final class KeyPlan: @unchecked Sendable {
    enum Mode { case idle, wait, replace, record }
    private let lock = NSLock()
    private var mode = Mode.idle
    private var starts = Set<Int>()          // key codes that play a macro in the bank now chosen
    private var remaps: [Int: Int] = [:]     // key code → the key code it types instead
    private var triggers = Set<Int>()        // key codes that can be a trigger or be replaced (no modifiers)
    private var swallowed = Set<Int>()       // downs taken: their ups are taken too
    private var sent: [Int: Int] = [:]       // a replaced key held down: its up is the same key, whatever the bank is by then
    enum Act: Equatable { case pass, swallow, play, trigger, replace, send(Int) }

    func set(starts: Set<Int>, remaps: [Int: Int], triggers: Set<Int>) {
        lock.lock(); self.starts = starts; self.remaps = remaps; self.triggers = triggers; lock.unlock()
    }
    func set(mode: Mode) { lock.lock(); self.mode = mode; lock.unlock() }
    /// macOS or the guard switched the tap off: an up may have been missed
    func forget() { lock.lock(); swallowed.removeAll(); sent.removeAll(); lock.unlock() }
    /// false = no key has a job here, so the filter is switched off and typing does not pass through this app at all
    var needed: Bool { lock.lock(); defer { lock.unlock() }; return mode != .idle || !starts.isEmpty || !remaps.isEmpty || !swallowed.isEmpty || !sent.isEmpty }

    func down(_ c: Int) -> Act {
        lock.lock(); defer { lock.unlock() }
        switch mode {
        case .replace: if triggers.contains(c) { swallowed.insert(c); mode = .idle; return .replace }; return .pass
        case .wait: if triggers.contains(c) { swallowed.insert(c); mode = .record; return .trigger }; return .pass
        case .record: return swallowed.contains(c) ? .swallow : .pass
        case .idle: break
        }
        if swallowed.contains(c) { return .swallow }
        if starts.contains(c) { swallowed.insert(c); return .play }
        if let to = remaps[c] { sent[c] = to; return .send(to) }
        return .pass
    }
    func up(_ c: Int) -> Act {
        lock.lock(); defer { lock.unlock() }
        if swallowed.remove(c) != nil { return .swallow }
        if let to = sent.removeValue(forKey: c) { return .send(to) }
        return .pass
    }
    /// is this key typed into the macro being recorded (the trigger itself, still held, is not)
    func records(_ c: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return mode == .record && !swallowed.contains(c) }
}

@MainActor
final class Macros: ObservableObject {
    enum Rec: Equatable {
        case idle
        case waitTrigger                 // MR pressed: the next key is the one that will play it
        case recording(String?)          // the trigger key; nil = recording in the editor, into `into`
    }
    @Published var rec = Rec.idle { didSet { planMode() } }
    /// the macro the editor records into
    @Published var into: String?
    /// Accessibility: needed to catch keys other than G1–G5, and to play any macro
    @Published var trusted = AXIsProcessTrusted()
    /// the last thing that happened, said in the window
    @Published var last = ""
    @Published var keepDelays = true
    /// v28: the key waiting for its replacement ("REPLACE WITH THE NEXT KEY I PRESS")
    @Published var replacing: String? { didSet { planMode() } }

    unowned let store: Store
    /// the Mac's key code → the keyboard's key id; the ISO key left of 1 comes as 0x0A or 0x32
    let codeToId: [Int: String]
    let nameOf: [String: String]
    // v40 (15.12.2026): three taps on their own threads (TapGuard.swift), never the main one. Every key of the Mac waits for a
    // filter tap: the main thread, busy with the window, the lights or a save, held his typing.
    nonisolated let plan = KeyPlan()
    private var keyTap: TapGuard?            // filter, keys: on only while a key of this bank plays a macro or is replaced
    private var wheelTap: TapGuard?          // filter, the media keys only: Ctrl + the volume wheel
    private var watchTap: TapGuard?          // listen only: the light show yields to typing, and recording
    private var follow: AnyCancellable?
    private var steps: [MacroStep] = []
    private var lastAt: TimeInterval = 0
    private var gDown = 0
    private var mrDown = false
    private let player = DispatchQueue(label: "g815.macro")
    private var timer: Timer?

    init(store: Store) {
        self.store = store
        var c: [Int: String] = [:], n: [String: String] = [:]
        for k in store.layout.keys {
            n[k.id] = KeyCodes.name(k)
            if let code = KeyCodes.code(forKey: k.id) { c[code] = k.id }
        }
        if c[0x32] != nil { c[0x0A] = c[0x32] }
        codeToId = c; nameOf = n
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.watchPermission() }
        }
        watchPermission()
    }

    func name(_ id: String) -> String { nameOf[id] ?? id }
    func codeName(_ code: Int) -> String { codeToId[code].map(name) ?? String(format: "KEY 0x%02X", code) }

    /// the macro this key plays in the bank now chosen
    func macro(for id: String) -> Macro? {
        guard let uid = store.bank.macros[id] else { return nil }
        return store.s.macros.first { $0.uid == uid }
    }

    // ------------------------------------------------------------ the permission and the tap
    private func watchPermission() {
        let t = AXIsProcessTrusted()
        if t != trusted { trusted = t; Store.log("macros: Accessibility " + (t ? "allowed" : "off")) }
        if t && keyTap == nil { makeTaps() }
    }

    /// the system's own question, and its settings page (asked only when he opens the macros, not at every start)
    func askPermission() {
        guard !AXIsProcessTrusted() else { return }
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") { NSWorkspace.shared.open(u) }
    }

    /// the plan follows the settings: the bank chosen, its macros and its replaced keys
    private func publish(_ s: Settings) {
        let bank = s.memories[s.active - 1], known = Set(s.macros.map(\.uid))
        var starts = Set<Int>(), remaps: [Int: Int] = [:], triggers = Set<Int>()
        for (code, id) in codeToId where KeyCodes.modifier[code] == nil {
            triggers.insert(code)
            if let uid = bank.macros[id], known.contains(uid) { starts.insert(code) }
            if let to = bank.remaps[id] { remaps[code] = to }
        }
        plan.set(starts: starts, remaps: remaps, triggers: triggers)
        keyTap?.enable(plan.needed)
    }
    private func planMode() {
        let m: KeyPlan.Mode
        switch rec {
        case .idle: m = replacing == nil ? .idle : .replace
        case .waitTrigger: m = .wait
        case .recording: m = .record
        }
        plan.set(mode: m)
        keyTap?.enable(plan.needed)
    }

    private func makeTaps() {
        let log: (String) -> Void = { Store.log("macros: " + $0) }
        let plan = self.plan
        // every real key, listened to only: nothing waits for it
        let watch = TapGuard("g815 watch", types: [.keyDown, .keyUp, .flagsChanged], filter: false, log: log) { [weak self] type, ev in
            if ev.getIntegerValueField(.eventSourceUserData) == KeyCodes.magic { return false }
            if type != .keyUp { LightShow.shared.keyPressed() }                     // v36: typing stops the light show
            let code = Int(ev.getIntegerValueField(.keyboardEventKeycode))
            guard plan.records(code) else { return false }
            let down: Bool
            switch type {
            case .flagsChanged: guard let f = KeyCodes.modifier[code] else { return false }; down = ev.flags.contains(f)
            case .keyDown: if ev.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return false }; down = true
            default: down = false
            }
            let at = ProcessInfo.processInfo.systemUptime
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.recorded(code, down, at) } }
            return false
        }
        let keys = TapGuard("g815 keys", types: [.keyDown, .keyUp], log: log, onGap: { plan.forget() }) { [weak self] type, ev in
            if ev.getIntegerValueField(.eventSourceUserData) == KeyCodes.magic { return false }
            let code = Int(ev.getIntegerValueField(.keyboardEventKeycode))
            let act = type == .keyDown ? plan.down(code) : plan.up(code)
            switch act {
            case .pass: return false
            case .swallow: return true
            case .send(let to):
                Macros.send(to, type == .keyDown, ev.flags, type == .keyDown && ev.getIntegerValueField(.keyboardEventAutorepeat) != 0)
                return true
            default:
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.taken(act, code) } }
                return true
            }
        }
        let wheel = TapGuard("g815 wheel", types: [], extra: 1 << CGEventMask(Macros.sysDefined), log: log,
                             onGap: { Macros.wheelHeld.clear() }) { [weak self] _, ev in
            guard let step = Macros.volumeWheel(ev) else { return false }
            if step != 0 { DispatchQueue.main.async { MainActor.assumeIsolated { self?.backlight(step) } } }
            return true
        }
        guard keys.start() else { Store.log("macros: the key tap could not be made"); return }
        _ = wheel.start(); _ = watch.start()
        keyTap = keys; wheelTap = wheel; watchTap = watch
        follow = store.$s.sink { [weak self] s in MainActor.assumeIsolated { self?.publish(s) } }     // also once, now
        planMode()
    }

    /// a key the filter took, on the main thread
    private func taken(_ act: KeyPlan.Act, _ code: Int) {
        guard let id = codeToId[code] else { return }
        switch act {
        case .replace: if let target = replacing { remap(target, to: code) }; replacing = nil
        case .trigger: if rec == .waitTrigger { trigger(id) }
        case .play: if let m = macro(for: id) { run(m) }
        default: break
        }
    }
    private func recorded(_ code: Int, _ down: Bool, _ at: TimeInterval) {
        if case .recording = rec { record(code, down, at) }
    }

    // ------------------------------------------------------------ v33: Ctrl + the volume wheel = the MacBook's own keyboard backlight
    /// NSSystemDefined (type 14), subtype 8: the media keys. data1 = key << 16 | state << 8; key 0 = volume up,
    /// 1 = volume down; state 0xA = down, 0xB = up. With Control held the wheel steps the MacBook's built-in keyboard backlight
    /// by 10 % (Marko, 14.11.2026; the G815 lights are not touched) and the volume does not move; without Control nothing here is touched.
    nonisolated static let sysDefined = 14
    /// the wheel presses taken, so their releases are taken too
    final class Held: @unchecked Sendable {
        private let lock = NSLock(); private var keys = Set<Int>()
        func insert(_ k: Int) { lock.lock(); keys.insert(k); lock.unlock() }
        func remove(_ k: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return keys.remove(k) != nil }
        var isEmpty: Bool { lock.lock(); defer { lock.unlock() }; return keys.isEmpty }
        func clear() { lock.lock(); keys.removeAll(); lock.unlock() }
    }
    nonisolated static let wheelHeld = Held()
    /// on the tap's thread: nil = not ours, +1 / -1 = a step, 0 = swallowed without a step (the release)
    nonisolated static func volumeWheel(_ ev: CGEvent) -> Int? {
        let ctrl = ev.flags.contains(.maskControl)
        guard ctrl || !wheelHeld.isEmpty else { return nil }
        guard let ns = NSEvent(cgEvent: ev), ns.subtype.rawValue == 8 else { return nil }
        let key = (ns.data1 & 0xFFFF0000) >> 16
        guard key == 0 || key == 1 else { return nil }
        let down = ((ns.data1 & 0xFF00) >> 8) == 0xA
        if !down { return wheelHeld.remove(key) ? 0 : nil }        // the matching release of a swallowed press
        guard ctrl else { return nil }
        wheelHeld.insert(key)
        return key == 0 ? 1 : -1
    }
    private func backlight(_ step: Int) {
        if let v = MacBacklight.step(step > 0 ? 0.1 : -0.1) { say("MacBook keyboard backlight \(Int((v * 100).rounded())) %") }
    }

    // ------------------------------------------------------------ the keyboard's own keys (HID++)
    /// G1–G5 as a bitmask, bit 0 = G1; a press is a bit that was not there before
    func gKeys(_ mask: Int) {
        let pressed = mask & ~gDown
        gDown = mask
        for i in 0..<5 where pressed & (1 << i) != 0 {
            // v41 (21.12.2026, Marko: "When MultiCam is enabled my G keys ... are MultiCam function"): DaVinci Resolve in
            // front and MULTICAM on in DaVinci Resolve Assistant: the key goes there (cut / mode / switch angle), no page
            // v46 (28.12.2026): with any app in front, not only Resolve
            if case .idle = rec, ResolvePages.multicamKeys {
                DistributedNotificationCenter.default().postNotificationName(Notification.Name("community.auroville.g815.multicam"),
                    object: nil, userInfo: ["key": i + 1], deliverImmediately: true)
                say("G\(i + 1) → DaVinci Resolve Assistant, MULTICAM")
                continue
            }
            // 31.10.2026: DaVinci Resolve in front: G1–G5 open its pages in the page bar's order (ResolvePages.swift)
            if case .idle = rec, ResolvePages.resolveInFront {
                store.setResolveG(i)                         // v26: lit at once, before Resolve answers
                DispatchQueue.global(qos: .userInitiated).async { let said = ResolvePages.open(i); DispatchQueue.main.async { self.say(said) } }
                continue
            }
            press(KeyCodes.gKeys[i])
        }
    }

    func mr(_ down: Bool) {
        defer { mrDown = down }
        guard down, !mrDown else { return }
        switch rec {
        case .idle:
            steps = []; rec = .waitTrigger; mrLight(true); store.syncGKeys()
            say("MR: press the key that will play the macro (MR again cancels)")
        case .waitTrigger:
            rec = .idle; mrLight(false); store.syncGKeys(); say("MR: cancelled")
        case .recording(let t):
            finish(t)
        }
    }

    private func press(_ id: String) {
        switch rec {
        case .waitTrigger: trigger(id)
        case .recording: break                      // G keys are not recorded
        case .idle:
            if let target = replacing { replacing = nil; say("\(name(id)) cannot be the new key: press a normal key"); _ = target; return }
            if let m = macro(for: id) { run(m) }
            else if let to = store.bank.remaps[id] { Macros.send(to, true, [], false); Macros.send(to, false, [], false) }
            else { say("\(name(id)) has no macro in M\(store.s.active)") }
        }
    }

    // ------------------------------------------------------------ recording
    private func trigger(_ id: String) {
        steps = []; lastAt = 0
        rec = .recording(id)
        say("recording for \(name(id)) in M\(store.s.active): type the macro, then MR")
    }

    /// the editor's RECORD: into the macro chosen there, until STOP (or MR)
    func recordInto(_ uid: String) {
        guard rec == .idle else { return }
        // T3: the step's text field kept the focus, so what was recorded was typed into it as well
        NSApp.keyWindow?.makeFirstResponder(nil)
        into = uid; steps = []; lastAt = 0
        rec = .recording(nil); mrLight(true)
        say("recording: type the macro, then STOP")
    }

    func stop() {
        switch rec {
        case .recording(let t): finish(t)
        case .waitTrigger: rec = .idle; mrLight(false); store.syncGKeys()
        case .idle: break
        }
    }

    private func record(_ code: Int, _ down: Bool, _ now: TimeInterval) {
        guard steps.count < 4000 else { return }
        if keepDelays && lastAt > 0 {
            let ms = Int(((now - lastAt) * 1000).rounded())
            if ms > 0 { steps.append(.wait(ms)) }
        }
        lastAt = now
        steps.append(.key(code, down))
    }

    private func finish(_ trigger: String?) {
        rec = .idle; mrLight(false); store.syncGKeys()
        let got = steps; steps = []
        if let t = trigger {
            guard !got.isEmpty else { say("nothing typed: no macro kept for \(name(t))"); return }
            let m = Macro(name: "\(name(t)) MACRO", steps: got)
            store.s.macros.append(m)
            store.s.memories[store.s.active - 1].macros[t] = m.uid
            store.save(); store.syncGKeys()
            say("\(m.name): \(got.filter { $0.kind == "key" && $0.down }.count) keys, on \(name(t)) in M\(store.s.active)")
            Store.log("macros: recorded \(m.name), \(got.count) steps, on \(t) in M\(store.s.active)")
        } else if let uid = into {
            update(uid) { $0.steps = got }
            say("recorded \(got.filter { $0.kind == "key" && $0.down }.count) keys")
            into = nil
        }
    }

    // ------------------------------------------------------------ replacing keys (v28, Marko 5.11.2026)
    /// every key except the modifiers (CTRL SHIFT ALT ⌘), the media keys and ☼ can be replaced; G1–G5 too
    func canReplace(_ id: String) -> Bool { canTrigger(id) }

    func replaceWithNext(_ id: String) {
        guard AXIsProcessTrusted() else { askPermission(); say("ACCESSIBILITY IS OFF: allow it, then try again"); return }
        replacing = id
        say("press the key \(name(id)) should type in M\(store.s.active)")
    }

    /// nil = back to itself; a key replaced by itself is the same as back
    func remap(_ id: String, to code: Int?) {
        var b = store.s.memories[store.s.active - 1]
        if let code, KeyCodes.code(forKey: id) != code { b.remaps[id] = code } else { b.remaps[id] = nil }
        store.s.memories[store.s.active - 1] = b
        store.save(); store.syncGKeys()
        say(code.map { "\(name(id)) now types \(codeName($0)) in M\(store.s.active)" } ?? "\(name(id)) types itself again")
        Store.log("keys: \(id) → \(code.map { String($0) } ?? "itself") in M\(store.s.active)")
    }

    /// the keys offered in the menu, by group, as Mac key codes (only keys this keyboard has)
    var targetGroups: [(String, [Int])] {
        var groups: [String: [Int]] = [:]
        for (code, id) in codeToId where KeyCodes.modifier[code] == nil && code != 0x0A {
            let n = name(id)
            let g: String
            if n.count == 1, n.first!.isLetter { g = "LETTERS" }
            else if n.count == 1, n.first!.isNumber { g = "DIGITS" }
            else if n.hasPrefix("F"), Int(n.dropFirst()) != nil { g = "F KEYS" }
            else if n.hasPrefix("NUM") { g = "KEYPAD" }
            else if ["UP", "DOWN", "LEFT", "RIGHT", "HOME", "END", "PG UP", "PG DN", "PGUP", "PGDN", "INS", "DEL"].contains(n) { g = "ARROWS AND PAGE" }
            else { g = "OTHER KEYS" }
            groups[g, default: []].append(code)
        }
        let order = ["LETTERS", "DIGITS", "F KEYS", "ARROWS AND PAGE", "KEYPAD", "OTHER KEYS"]
        return order.compactMap { g in groups[g].map { (g, $0.sorted { codeName($0) < codeName($1) }) } }
    }

    /// one key, down or up, marked as ours so the tap lets it through; the modifiers held stay on it
    nonisolated static func send(_ code: Int, _ down: Bool, _ flags: CGEventFlags, _ again: Bool) {
        let src = CGEventSource(stateID: .hidSystemState)
        guard let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: down) else { return }
        e.flags = flags.intersection([.maskShift, .maskControl, .maskAlternate, .maskCommand, .maskSecondaryFn])
        if again { e.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
        e.setIntegerValueField(.eventSourceUserData, value: KeyCodes.magic)
        e.post(tap: .cgSessionEventTap)
    }

    // ------------------------------------------------------------ playing
    func run(_ m: Macro) {
        guard AXIsProcessTrusted() else { say("ACCESSIBILITY IS OFF: \(m.name) cannot play"); return }
        say("played \(m.name)")
        let steps = m.steps
        player.async { Macros.post(steps) }
    }

    /// on the player's own thread: the steps as real key events, the modifiers held as flags while they are down
    nonisolated private static func post(_ steps: [MacroStep]) {
        let src = CGEventSource(stateID: .privateState)
        var flags: CGEventFlags = []
        var held = Set<Int>()
        func send(_ e: CGEvent) {
            e.setIntegerValueField(.eventSourceUserData, value: KeyCodes.magic)
            e.post(tap: .cghidEventTap)
        }
        for s in steps {
            switch s.kind {
            case "wait":
                usleep(useconds_t(max(0, min(s.ms, 60_000))) * 1000)
            case "text":
                let u = Array(s.text.utf16)
                var i = 0
                while i < u.count {
                    let chunk = Array(u[i..<min(i + 16, u.count)])
                    for down in [true, false] {
                        guard let e = CGEvent(keyboardEventSource: src, virtualKey: 0, keyDown: down) else { continue }
                        e.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                        send(e)
                    }
                    i += 16
                    usleep(3000)
                }
            default:
                if let f = KeyCodes.modifier[s.code] {
                    if s.down { flags.insert(f); held.insert(s.code) } else { flags.remove(f); held.remove(s.code) }
                }
                guard let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(s.code), keyDown: s.down) else { continue }
                e.flags = flags
                send(e)
            }
        }
        // a modifier the macro left down is let go, so the Mac is never left with SHIFT held
        for c in held {
            if let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(c), keyDown: false) { e.flags = []; send(e) }
        }
    }

    // ------------------------------------------------------------ editing
    func update(_ uid: String, _ change: (inout Macro) -> Void) {
        guard let i = store.s.macros.firstIndex(where: { $0.uid == uid }) else { return }
        change(&store.s.macros[i])
        store.save()
    }

    @discardableResult
    func add() -> String {
        let m = Macro(name: "MACRO \(store.s.macros.count + 1)")
        store.s.macros.append(m); store.save()
        return m.uid
    }

    func delete(_ uid: String) {
        store.s.macros.removeAll { $0.uid == uid }
        for i in store.s.memories.indices { store.s.memories[i].macros = store.s.memories[i].macros.filter { $0.value != uid } }
        store.save(); store.syncGKeys()
    }

    /// put a macro on a key in the bank now chosen, or take it away (nil)
    func assign(_ uid: String?, to id: String) {
        store.s.memories[store.s.active - 1].macros[id] = uid
        store.save(); store.syncGKeys()
        say(uid == nil ? "\(name(id)): no macro in M\(store.s.active)" : "\(name(id)) plays \(store.s.macros.first { $0.uid == uid }?.name ?? "") in M\(store.s.active)")
    }

    func canTrigger(_ id: String) -> Bool { KeyCodes.gKeys.contains(id) || (KeyCodes.code(forKey: id).map { KeyCodes.modifier[$0] == nil } ?? false) }

    // ------------------------------------------------------------ the rest
    private func say(_ t: String) { last = t; Store.log("macros: " + t) }

    /// MR's own light. MEASURED 8.10.2026 (T3 and after): this G815 has no way to set it. 0x8030 function 1 answers
    /// HID++ error 7 (no such function) in onboard and host mode, 0x8020 refuses a fourth bit (error 2), and none of
    /// the free per-key indexes (2e 61 63–67) lights it. So the window shows it: MR on the drawing turns red while
    /// waiting and recording (Views.swift); the keyboard's MR stays dark.
    private func mrLight(_ on: Bool) {}
}

/// v34: the MacBook's built-in keyboard backlight through the private CoreBrightness KeyboardBrightnessClient
/// (brightnessForKeyboard: / setBrightness:forKeyboard:, 0...1). Proven on macOS 15 on 14.11.2026.
enum MacBacklight {
    private typealias Get = @convention(c) (AnyObject, Selector, UInt64) -> Float
    private typealias Put = @convention(c) (AnyObject, Selector, Float, UInt64) -> Bool
    private static let client: NSObject? = {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let cls = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        return cls.init()
    }()
    private static let kid: UInt64 = {
        if let a = client?.perform(Selector(("copyKeyboardBacklightIDs")))?.takeUnretainedValue() as? [NSNumber], let f = a.first { return f.uint64Value }
        return 1
    }()
    static func get() -> Float? {
        guard let c = client else { return nil }
        let sel = Selector(("brightnessForKeyboard:"))
        return unsafeBitCast(c.method(for: sel), to: Get.self)(c, sel, kid)
    }
    /// change by delta (0.1 = 10 %), clamped; returns the new value
    static func step(_ delta: Float) -> Float? {
        guard let c = client, let now = get() else { return nil }
        let v = max(0, min(1, (now * 10).rounded() / 10 + delta))
        let sel = Selector(("setBrightness:forKeyboard:"))
        _ = unsafeBitCast(c.method(for: sel), to: Put.self)(c, sel, v, kid)
        return v
    }
}
