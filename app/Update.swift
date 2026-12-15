// Update.swift — the app keeps itself up to date (Marko, 8.10.2026: "even if it's possible that this app auto
// updates when a new version is detected"; of the ways offered he chose: rebuild on this Mac).
//
// v40 (15.12.2026): the app lives in /Applications and no longer needs the source folder: two minutes after start, every
// 6 hours and when the window is opened (at most once a minute) it asks GitHub for the Latest release; when that is newer,
// G815-Lights.zip (built by the workflow, never on this Mac: 5.11.2026) is downloaded, signed "Mantra Apps" here, so
// Input Monitoring and Accessibility stay (LESSONS 6), and put in the place of this app. The new version waits until the
// window is closed and the keyboard has no job running, then launchd starts it (kickstart of the login agent). A click on
// the amber note top right restarts at once, and the window comes back. Everything goes into ~/.g815/log.txt.

import AppKit

@MainActor
final class Updater: ObservableObject {
    static let label = "community.auroville.g815lights"
    /// after a restart the new copy shows its window when the old one had it open
    nonisolated static let showFlag = Store.dir.appendingPathComponent("show-after-update")

    /// what the top right says beside the version; empty: nothing new
    @Published var note = ""
    /// the version built and waiting for a restart, 0: none
    @Published var ready = 0

    nonisolated static let repo = "markoboskoauroville/G815_LIGHTS"
    private let wireIdle: () -> Bool
    private let windowOpen: () -> Bool
    private var busy = false
    private var failed = 0
    private var lastCheck = Date.distantPast
    private var timers: [Timer] = []

    init(wireIdle: @escaping () -> Bool, windowOpen: @escaping () -> Bool) {
        self.wireIdle = wireIdle; self.windowOpen = windowOpen
        Store.log("update: v\(VERSION) at \(Bundle.main.bundlePath), watching \(Updater.repo)")
    }

    func start() {
        timers.append(Timer.scheduledTimer(withTimeInterval: 120, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.check() } })
        timers.append(Timer.scheduledTimer(withTimeInterval: 6 * 3600, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.check() } })
        timers.append(Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let me = self, me.ready > 0, !me.windowOpen() else { return }
                me.restart()
            }
        })
    }

    /// the click on the note: restart into a version that is ready, else show GitHub
    func act() { if ready > 0 { restart() } else { NSWorkspace.shared.open(LATEST) } }

    func check() {
        guard !busy, ready == 0, Date().timeIntervalSince(lastCheck) > 60 else { return }
        busy = true; lastCheck = Date()
        let failed = failed
        DispatchQueue.global().async {
            let (note, ready, fail) = Updater.update(failed: failed)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.busy = false
                    if let note { self.note = note }
                    if ready > 0 { self.ready = ready }
                    if fail > 0 { self.failed = fail }
                }
            }
        }
    }

    /// the work, off the main thread: (note to show or nil, version built, version that did not build)
    nonisolated private static func update(failed: Int) -> (String?, Int, Int) {
        guard let gh = ["/opt/homebrew/bin/gh", "/usr/local/bin/gh"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            Store.log("update: no gh on this Mac"); return (nil, 0, 0)
        }
        let fm = FileManager.default, tmp = fm.temporaryDirectory
        let seen = sh(tmp, gh, "release", "view", "--repo", repo, "--json", "tagName", "--jq", ".tagName")
        guard seen.0 == 0, let v = Int(seen.1.filter(\.isNumber)) else { Store.log("update: no release info: \(seen.1.prefix(200))"); return (nil, 0, 0) }
        guard v > VERSION, v != failed else { return (nil, 0, 0) }
        Store.log("update: v\(VERSION) → v\(v): download")
        let dir = tmp.appendingPathComponent("g815-v\(v)")
        try? fm.removeItem(at: dir)
        let dl = sh(tmp, gh, "release", "download", "v\(v)", "--repo", repo, "--pattern", "G815-Lights.zip", "--dir", dir.path)
        guard dl.0 == 0 else { Store.log("update: v\(v) not there yet: \(dl.1)"); return ("v\(v) ON GITHUB · BUILDING", 0, 0) }
        let new = dir.appendingPathComponent("G815 Lights.app")
        let unzip = sh(dir, "/usr/bin/ditto", "-x", "-k", "G815-Lights.zip", ".")
        guard unzip.0 == 0, fm.fileExists(atPath: new.path) else { Store.log("update: unzip failed: \(unzip.1)"); return ("v\(v) DID NOT UNZIP · SEE LOG", 0, v) }
        let sign = sh(dir, "codesign", "--force", "--deep", "-s", "Mantra Apps", new.path)
        guard sign.0 == 0 else { Store.log("update: signing failed: \(sign.1)"); return ("v\(v) NOT SIGNED · SEE LOG", 0, v) }
        // the old copy comes back when the new one does not land
        let app = Bundle.main.bundleURL, old = app.deletingLastPathComponent().appendingPathComponent("G815 Lights.old")
        try? fm.removeItem(at: old)
        do { try fm.moveItem(at: app, to: old) } catch { Store.log("update: could not move the old app: \(error)"); return ("v\(v) DID NOT INSTALL · SEE LOG", 0, v) }
        let put = sh(dir, "/usr/bin/ditto", new.path, app.path)
        guard put.0 == 0 else {
            try? fm.removeItem(at: app); try? fm.moveItem(at: old, to: app)
            Store.log("update: install failed, the old app is back: \(put.1)"); return ("v\(v) DID NOT INSTALL · SEE LOG", 0, v)
        }
        try? fm.removeItem(at: old)
        Store.log("update: v\(v) from GitHub's release, signed Mantra Apps, restarting when the window is closed")
        return ("v\(v) READY · RESTART", v, 0)
    }

    /// run a command in a folder; (exit status, stdout and stderr). launchd's PATH is short, so it is given here.
    nonisolated private static func sh(_ dir: URL, _ cmd: String, _ args: String...) -> (Int32, String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: cmd.hasPrefix("/") ? cmd : "/usr/bin/" + cmd)
        p.arguments = args
        p.currentDirectoryURL = dir
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
        p.environment = env
        let out = Pipe(); p.standardOutput = out; p.standardError = out
        do { try p.run() } catch { return (-1, "\(error)") }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: data, as: UTF8.self))
    }

    /// into the new build: never inside a keyboard job. As the login agent, launchd kills this copy and starts the
    /// new one; opened by hand, the new one is opened (in the background) two seconds after this one quits.
    func restart() {
        guard ready > 0 else { return }
        guard wireIdle() else {
            Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.restart() } }
            return
        }
        if windowOpen() { try? Data().write(to: Updater.showFlag) }
        Store.log("update: restarting into v\(ready)")
        let p = Process()
        if ProcessInfo.processInfo.environment["XPC_SERVICE_NAME"] == Updater.label {
            p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            p.arguments = ["kickstart", "-k", "gui/\(getuid())/\(Updater.label)"]
            try? p.run()
        } else {
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "sleep 2; open -g \"$0\" --args --background", Bundle.main.bundlePath]
            try? p.run()
            NSApp.terminate(nil)
        }
    }

    /// true once after a restart from an open window
    nonisolated static func takeShowFlag() -> Bool {
        (try? FileManager.default.removeItem(at: showFlag)) != nil
    }
}
