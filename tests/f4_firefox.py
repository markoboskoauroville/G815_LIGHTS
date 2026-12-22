#!/usr/bin/env python3
"""f4_firefox.py (v45): Finder in front, F4 as the keyboard sends it, then Firefox must be the front app.

Function keys leave a real keyboard with the fn flag, and a Carbon hot key fires only with it; a plain posted key has no flags, so it
cannot test one. This holds the Macro Recorder's lock itself (POST /lock, "keys": "pass": the holder
owns the keyboard) and posts the key with the flag. His app and caret come back after.
usage: tests/f4_firefox.py           F4 posted with the fn flag, inside Macro Recorder's lock
       tests/f4_firefox.py --macro   F4 sent by Macro Recorder (macro do 'Send "{F4}"'), under its guard with the spotlight
"""
import json, os, subprocess, sys, time, urllib.request
import Quartz as Q

FIREFOX, OWNER = "org.mozilla.firefox", "g815-f4-test"

def api(path, **j):
    r = urllib.request.Request("http://127.0.0.1:8829" + path, json.dumps(j).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=20))

def front():
    asn = subprocess.check_output(["lsappinfo", "front"], text=True).strip()
    return subprocess.check_output(["lsappinfo", "info", "-only", "bundleid", asn], text=True).split('"')[-2]

def press(code, fn=True):
    for down in (True, False):
        e = Q.CGEventCreateKeyboardEvent(None, code, down)
        Q.CGEventSetFlags(e, Q.kCGEventFlagMaskSecondaryFn if fn else 0)
        Q.CGEventPost(Q.kCGHIDEventTap, e)
        time.sleep(0.05)

if "--macro" in sys.argv:
    sys.path.insert(0, os.path.expanduser("~/Developer/MANTRA_MACRO/tools")); import guard
    os.environ.update(GUARD_SPOTLIGHT="Finder", GUARD_ESTIMATE="10")
    with guard.held("G815 Lights: F4 sent by Macro Recorder", seconds=30):
        subprocess.run(["open", "-b", "com.apple.finder"]); time.sleep(1)
        before = front(); subprocess.run(["macro", "do", '; then: app=Firefox\nSend "{F4}"'], check=True); time.sleep(1.5); after = front()
    print(f"before macro F4: {before}   after: {after}")
    sys.exit(0 if before != FIREFOX and after == FIREFOX else 1)

lock = api("/lock", owner=OWNER, pid=os.getpid(), text="G815 Lights: testing F4", seconds=20, max_hold=20, idle=15, keys="pass", estimate=8)
if not lock.get("ok"): sys.exit(f"no lock: {lock}")
try:
    time.sleep(2.5)                                     # dark, two seconds, then the action
    subprocess.run(["open", "-b", "com.apple.finder"]); time.sleep(1)
    before = front(); press(118); time.sleep(1.5); after = front()
finally:
    api("/unlock", owner=OWNER)
print(f"before F4: {before}   after F4: {after}")
sys.exit(0 if before != FIREFOX and after == FIREFOX else 1)
