# LESSONS — G815 Lights

Measured on Marko's G815 (USB 046d:c33f, firmware U1 31.02, serial 096D33673635), 2.10.2026.

## 1. OpenRGB's colours did not land because it hard-codes feature indexes

HID++ 2.0 numbers its features per firmware. OpenRGB's G815 driver writes to index 0x0D for effects, 0x08 and
0x0F to set up direct mode. On this firmware 0x0D is **BrightnessControl (0x8040)** and 0x08 is
**DisableKeys (0x4522)**; RGBEffects is 0x0F and PerKeyLightingV2 0x10. So its "mode" commands went to the
brightness feature. Its partial "little frame" also memsets from `n*4 - 1`, wiping the blue of the last key in
the frame. **Always ask the root feature (index 0, function 0) for the index of a feature ID.**

## 2. Per-key colour is RAM; the keyboard's memory holds one effect per zone

Onboard profiles (0x8100): 3 profiles (M1..M3) in sectors 1..3, directory in sector 0, factory copies in
0x0101..0x0103, 16 sectors of 256 bytes, the last two bytes CRC-16/CCITT (poly 0x1021, init 0xFFFF) big-endian —
verified against every stored sector before the first write. Lighting is four 11-byte blocks at 0xD0: logo,
keys, then logo and keys for the dimmed state. 0x01 = static [01 R G B 0…]; found also 0x03 cycle, 0x04 wave,
0x0A breathing. There is no room for per-key colours. So a bank in the keyboard gets the colour most keys show
plus the logo's, and the app paints every key when the Mac is up. The writer reads first, refuses a sector whose
CRC is wrong, skips a sector already so, and reads back after.

## 3. There is no power-on animation switch on this firmware

0x8071 manageNvConfig (fn 3) answers only capability 0x0002; boot-up effect (0x0001) is error 2. The "light
show" at power-on was simply the onboard profile's effect (M1 wave + cycle, M2 breathing cyan, M3 cycle).
Making the profiles static is the cure.

## 4. The keyboard shows true colour; the camera does not

Sent magenta, white, orange: to Marko's eye magenta, white and orange; through the NDI camera blue, bluish,
red. No colour correction belongs in this app. (The camera's white balance is MANTRA_NDI's problem.)

## 5. On this Mac the light interface is a keyboard interface

The vendor collection (usage page 0xFF43, usage 0x0602) lives on the same USB interface as the keys, whose
primary usage is keyboard. Matching on `PrimaryUsagePage` finds nothing; match on `DeviceUsagePage`/
`DeviceUsage`. And opening it needs **Input Monitoring** (0xe00002e2 kIOReturnNotPermitted without it).

## 6. An ad hoc signature loses the permission at every rebuild

TCC stored `cdhash H"f716…"` for the ad hoc app, ignoring the designated requirement written with
`codesign -r=`. The next build had another hash and was refused while the list said "on". Signed with the
self-signed "Mantra Apps" certificate the requirement is identifier + certificate leaf, which every build meets.

## 7. Hammerspoon + hs.task stdin: lost lines, then a frozen Hammerspoon

The first version ran a helper through hs.task and wrote commands with setInput. Two writes close together lost
one line; from then on every answer went to the wrong caller (bank M2 reported "saved" and was never written).
Writing one line at a time then froze Hammerspoon's main thread until the helper was killed. The Swift app owns
the device on one thread of its own (`Wire`), every job in order. Also: hs.json cannot encode a Lua table with
holes (`banks[2]` alone) — the page got nothing back.

## 8. Do not read the memory while it is being written

A `g815 sector 1` from the command line during the app's bank write came back all FF. Read again afterwards:
correct, CRC valid. Two openers interleave their HID++ traffic.

## 9. Two copies of the app fight

macOS's "Quit & Reopen" after granting a permission started a second copy beside the login agent's. Now a
second copy asks the first to show its window (a distributed notification) and exits.

## 10. A panel that grows inside the window blanks it (6.10.2026)

The first RECHECK report was a VStack inside the main VStack. Its eleven lines made the content taller than the
window and the whole window drew empty (the app kept running). The report now floats in an `.overlay`, and the
root view is pinned with `.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)`, without
which the content sat a third of the way down after a resize.

## 11. "It resets my layout" is often a bank switch

M1 M2 M3 on the keyboard are banks, each with its own layout. An accidental M press puts the keyboard on that
bank's memory (one colour) and the app follows it. v9 offers BACK TO Mx, a LOCK, and paints again at 1.5, 3, 6 s.

## 12. A synthetic click on an inactive window is swallowed (6.10.2026)

Testing the lasso with Hammerspoon: clicks on LASSO and NONE did nothing while the drag still worked, because
the window was not key and SwiftUI's plain buttons take the first click only to activate. Focus the window
(`w:focus()`, wait half a second) before posting clicks.

## 13. The app updates by building, not by downloading (8.10.2026)

An app downloaded from GitHub is signed ad hoc and would lose Input Monitoring at every update (6). So the
updater pulls main into the repo the app sits in and runs ./build.sh, signed "Mantra Apps", then restarts through
`launchctl kickstart -k` (the login agent has no KeepAlive; launchd kills the job's process group when its app
quits, so a child left to "restart later" would die with it).

## 14. Every 0x8010 call answers with three empty notes (T1, 8.10.2026)

Setting G-key software control (0x8010 fn 2, on or off) makes the keyboard send `11 ff 0a 00…`, `11 ff 0b 00…`,
`11 ff 0c 00…` (G keys, M keys, MR on this firmware). v15 repainted on the M-keys note and called 0x8010 with every
repaint: a loop every 0.77 s, 1,062 repaints in 18 minutes. Send it only when the mode changes; never repaint on news
from these three features.

## 15. Nothing an install writes may be tracked by git (8.10.2026)

build/g815 was committed before build/ went into .gitignore, so every install changed a tracked file: a pull refused,
and the updater (which needs a clean main) would never have updated. Untracked in v16.

## 16. G1–G5 type F1–F5 unless the app holds them; MR speaks only then (T3, 8.10.2026)

Each bank in the keyboard's memory binds G1–G5 at 0x20 (four bytes each): `80 02 00 3a`…`3e` in M1 (HID keyboard,
F1–F5), `1e`…`22` in M2 (1–5); then M1–M3 as `90 0d 00 01`…`03`. With 0x8010 software control off, G1 typed F1 (it
opened Speechify, his F1 key) and MR sent nothing at all. With it on (fn 2, `01`) G1–G5 send only `11 ff 0a 00 <mask>`
and MR `11 ff 0c 00 01`/`00`. v18 holds them always and writes `80 02 00 00` (a key with no usage: nothing) into
G1–G5 of every bank, so they type nothing even with the app stopped.

## 17. Holding the G keys puts the M lights out; host mode gives them back (8.10.2026)

In onboard mode (1) with 0x8010 software control on, the keyboard switches its M1–M3 lights off and ignores 0x8020
fn 1 (it answers, nothing lights). In host mode (2), 0x8020 fn 1 lights the M key asked for (bit 0 M1, 1 M2, 2 M3; bit
3 is error 2), and an M key sends only `11 ff 0b 00 0N`: the keyboard no longer switches or reloads a bank by itself,
the app switches. In host mode the keyboard's own current bank reads 0 and 0x8100 fn 3 is not obeyed, so the app
tells the bank again after going back to mode 1 when it quits. Host mode also starts with every key dark: paint at
once. The ☼ key still works (it sends `11 ff 0d 00…`); one press from 12% goes to 0.

## 18. MR's light cannot be set on this G815 (8.10.2026)

0x8030 has only function 0 (it answers count 0); function 1 is HID++ error 7 (no such function) in both modes.
0x8020 refuses a fourth bit, and of the free per-key indexes only 2e 61 63–67 are accepted, none of them MR. The window
shows MR's state instead.

## 19. A test that needs his hand: a box that goes when the key comes (8.10.2026)

Voice cues alone were too slow (presses fell outside the probe's window), and "any key closes it" failed because he
keeps working. `tests/ask.swift` shows the key on the big screen and closes only when the probe's output or
`~/.g815/log.txt` shows that key's own line (`--keys none --watch … --match …`), or when he clicks it; `tests/press.sh`
runs the probe with it and takes a camera shot after. The voice says only the key's name.

## 20. Brightness has steps: five for the keyboard, a dead zone for a key (8.10.2026)

Measured with the camera. The keyboard's own brightness (0x8040; getInfo says max 100, 5 steps): 0–11 off, 12–24,
25–49, 50–99 and 100 are the only levels the keys show; the window offers exactly 0 12 25 50 100. A key's own colour
(0x8081): 0–44 is as dark as 0 even at keyboard brightness 100, light starts at 45 (18 %), small stairs to 64, then
smooth to 255. So a key's brightness squares start at 18 %, and a weak channel of a colour (orange's blue) goes out
before the others when a key is dimmed.

## 21. The M lights have no brightness of their own: on or off (9.10.2026)

Marko asked for the brightness of M1, M2, M3 and MR. The keyboard offers none: 0x8020 (v0) has fn 0 (count: 3) and
fn 1 (a bit per M key, host mode only, LESSONS 17), nothing else; 0x8071 has two zones only (cluster 0 at location 2,
the keys; cluster 1 at location 1, the logo) and no M zone; 0x8040 is the whole keyboard (getInfo: max 100, 5
steps); M1–M3 are not among the per-key indexes 0x8081 accepts, and MR's light cannot be set at all (LESSONS 18). So
v20 gives what exists: M KEYS LIGHT, OFF or ON, kept in settings.json (`mLight`) and sent with every host-mode set-up;
lit, an M key shines at the keyboard's brightness. Not measured with the camera on 9.10.2026 (no camera on the
keyboard that morning): whether 0x8040 really dims the M lights is still to be seen.

## 31.10.2026: an AX press does not switch Resolve's page
G1–G5 v23 pressed Resolve's page-bar buttons with AXPress: the button lit, the page stayed (Qt takes the accessibility
action as a state change, not a click). v24 reads the bar through AX only for the order and switches with Resolve's own
`resolve.OpenPage(name)` through the DaVinci Resolve Actions router (POST 127.0.0.1:8940/run), about 0.1 s.

## 5.11.2026: the self-updater compiled on the Mac
The updater ran `./build.sh` on the Mac whenever main had a higher VERSION, against the 5.11.2026 rule (compile only on
GitHub). v29 downloads the release and signs it "Mantra Apps" here; the designated requirement (identifier + Mantra Apps
leaf) stays the same, so Input Monitoring and Accessibility survive (checked: "key tap on" after the update).

## 9.11.2026: night call received, keyboard not changing
The log showed every `night on/off` arriving, no error, the wire thread idle (sample): so the call reached the app and the paint did not reach the keys, with nothing to read back (no camera frame either). Two ways a paint can vanish silently: `paintQueued` stays true when the wire job dies before it runs (open failed), so every later paint is dropped; and a handle that went stale after a reconnect. v32: onError clears the flag, setNight clears it and reopens the keyboard from nothing, and the API now answers (`...night.ack`) so a caller can tell alive from silent. Not proven which of the two it was.

## 14.11.2026: dictation names, and what "keyboard brightness" means
- "GH15" (and similar) in Marko's dictation is the Logitech G815.
- "Keyboard brightness" means the MacBook's own keyboard backlight, not the G815's lights. v33 misread it and stepped the G815; v34 steps the MacBook backlight (CoreBrightness KeyboardBrightnessClient, 10 % per Ctrl + wheel click). Ask or check which keyboard before building.

## 15.11.2026: the keyboard as a display (v35)
- `g815 serve` (the HID++ wire opened by a second process) works beside the running app: paints from both land. So a script can drive the keys with no new build, but the app repaints its bank every 15 s (`poll`), so a script must resend all keys every few seconds. v35 puts the show inside the app and makes `Store.paint` stand aside while `LightShow.shared.active`.
- Speed: 115 keys are 29 report writes plus a commit; sending only the keys that changed gives about 19 frames a second in the app (measured by its own status). Frames coalesce: only the newest waits for the wire.
- A picture goes through the dead zone: a key shows nothing below 45, so the strongest channel is scaled into 46...255 and the other channels keep their proportion; under 2 % stays dark. Tunable by POST /config {gamma, gain, fit}.
- The Iriun camera sees the E16, not the G815 (camsnap timed out, 15.11.2026); the keyboard check by camera is Marko's own, from the stream's camera.
- A 4 s window on the F-row's seconds counter is the stale detector: if the binary seconds stop, the stream or the app is frozen.

- 15.11.2026 (v36): the one place that sees every key is the Macros tap, and the one place that owns the LEDs is LightShow; the pause lives in LightShow so every source (stream, frame, show) obeys it without changing Meditation Room.

- (15.11.2026, v38) Never store a command to replay it later: the 300 s "resume" of v36 remembered a 20 s pattern and made it endless, which Marko saw as "my keyboard starts a light show when I am away". Anything that starts by itself needs a visible switch in the window, default OFF.

- (15.11.2026, v39) A rarely used setting goes at the bottom, not under the board; on/off is a macOS switch, never words with a bar between; a value and its −/+ sit together. When a light starts 'by itself', read ~/.g815/log.txt for the `from <agent>` of every POST before blaming the app: tests by other workers look like a ghost.

## 15.12.2026: a filter tap on the main thread (v40)
- Every key of the Mac waited for this app's main thread. A filter tap goes on its own thread, decides from a small locked plan, and is switched off while no key has a job.
- macOS's latency figure for a tap (CGGetEventTapList) showed 3.2 s for this app while a timing probe at the tail of all taps measured 2.5 ms: it counts from event stamps. Only the callback's own time is evidence.
- A replaced key's release must be the release of the key it was replaced by when it went DOWN, not by the bank chosen at the release.

## 22.12.2026: a posted function key needs the fn flag to fire a hot key (v44)
F3 sent by `macro do 'Send "{F3}"'` never fired the Carbon hot key, while the app's own tap saw it. Control with a listener on F4: without flags nothing, with `kCGEventFlagMaskSecondaryFn` it fired. The macro sends no flags. So a test of an F-key shortcut posts the key with the fn flag (tests/f3_claude.py, inside a lock with "keys": "pass"). Check the front app before the lock lets go: its lease ends after 4 idle seconds and gives his app back (pass "idle").
