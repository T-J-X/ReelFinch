#!/usr/bin/env python3
"""Bounded isolated startup/window checks; never install or exercise media actions."""
import argparse
import hashlib
import plistlib
import json
from pathlib import Path
import subprocess
import tempfile
import time
import uuid

PROBE_SOURCE = r'''
import AppKit
import CoreGraphics
import Foundation
let target = Int32(CommandLine.arguments[1]) ?? -1
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let count = windows.filter { window in
    guard (window[kCGWindowOwnerPID as String] as? Int32) == target,
          (window[kCGWindowLayer as String] as? Int) == 0,
          let bounds = window[kCGWindowBounds as String] as? [String: Any],
          let width = bounds["Width"] as? Double,
          let height = bounds["Height"] as? Double else { return false }
    return width >= 700 && height >= 500
}.count
let front = NSWorkspace.shared.frontmostApplication?.executableURL?.lastPathComponent ?? ""
let guarded = ["SecurityAgent", "UserNotificationCenter", "CoreServicesUIAgent"].contains(front)
let payload: [String: Any] = ["workspaceWindows": count, "guardedDialogFrontmost": guarded, "frontmostExecutable": front]
print(String(data: try JSONSerialization.data(withJSONObject: payload), encoding: .utf8)!)
'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    parser.add_argument("evidence", type=Path)
    args = parser.parse_args()
    app = args.app.resolve()
    evidence = args.evidence.resolve()
    evidence.mkdir(parents=True, exist_ok=False)
    executable = app / "Contents/MacOS/ReelFinch"
    assert executable.is_file(), "ReelFinch executable is missing"
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    executable_hash = hashlib.sha256(executable.read_bytes()).hexdigest()
    reports = Path.home() / "Library/Logs/DiagnosticReports"
    before = set(reports.glob("ReelFinch*.ips"))
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    records = []
    with tempfile.TemporaryDirectory(prefix="ReelFinch-startup-probe-") as temporary:
        source = Path(temporary) / "window.swift"
        probe = Path(temporary) / "window-probe"
        source.write_text(PROBE_SOURCE)
        subprocess.run(["xcrun", "swiftc", "-swift-version", "6", str(source), "-o", str(probe)], check=True)

        def observe(pid):
            state = json.loads(subprocess.check_output([str(probe), str(pid)], text=True))
            assert not state["guardedDialogFrontmost"], "Unrelated system dialog interfered; no interaction attempted"
            return state

        def owned_pids(session):
            result = subprocess.check_output(["ps", "-ax", "-o", "pid=,command="], text=True)
            return [int(line.split(None, 1)[0]) for line in result.splitlines()
                    if str(executable) in line and session in line]

        observe(-1)
        for scenario, extra in [("empty", []), ("synthetic", ["--ui-fixture"]), ("launch-services", [])]:
            observe(-1)
            session = str(uuid.uuid4())
            arguments = ["--ui-testing", "--ui-test-session", session] + extra
            process = None
            pid = None
            with (evidence / f"{scenario}.log").open("w") as stream:
                try:
                    if scenario == "launch-services":
                        subprocess.run(["open", "-n", "-a", str(app), "--args"] + arguments, check=True)
                    else:
                        process = subprocess.Popen([str(executable)] + arguments, stdout=stream, stderr=subprocess.STDOUT)
                    deadline = time.monotonic() + 18
                    while time.monotonic() < deadline:
                        candidates = owned_pids(session) if process is None else ([process.pid] if process.poll() is None else [])
                        for candidate in candidates:
                            if observe(candidate)["workspaceWindows"] > 0:
                                pid = candidate
                                break
                        if pid is not None or (process is not None and process.poll() is not None):
                            break
                        time.sleep(0.5)
                    assert pid is not None, f"{scenario}: no visible workspace window"
                    end = time.monotonic() + 4
                    while time.monotonic() < end:
                        assert pid in owned_pids(session), f"{scenario}: process exited"
                        assert observe(pid)["workspaceWindows"] > 0, f"{scenario}: workspace disappeared"
                        time.sleep(0.5)
                    assert pid in owned_pids(session), f"{scenario}: process exited before the final check"
                    assert observe(pid)["workspaceWindows"] > 0, f"{scenario}: workspace disappeared before the final check"
                    records.append({"scenario": scenario, "session": session, "pid": pid, "visible_seconds_at_least": 4})
                    print(f"PASS {scenario}: isolated workspace stayed visible for at least four seconds", flush=True)
                finally:
                    if process is not None:
                        if process.poll() is None:
                            process.terminate()
                            try:
                                process.wait(timeout=6)
                            except subprocess.TimeoutExpired:
                                process.kill()
                                process.wait()
                    else:
                        for candidate in owned_pids(session):
                            subprocess.run(["kill", "-TERM", str(candidate)], check=False)
            time.sleep(1)
        new_reports = set(reports.glob("ReelFinch*.ips")) - before
        assert not new_reports, f"New crash reports: {sorted(str(p) for p in new_reports)}"
    assert hashlib.sha256(executable.read_bytes()).hexdigest() == executable_hash, "Executable changed during startup checks"
    result = {"app": str(app), "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"],
              "executable_sha256": executable_hash, "checks": records}
    (evidence / "results.json").write_text(json.dumps(result, indent=2) + "\n")
    print("PASS no new crash report; isolated preferences/fixtures only; no GUI workflow acceptance implied", flush=True)


if __name__ == "__main__":
    main()
