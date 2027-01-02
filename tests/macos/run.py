"""Exercise the Mac text-clipboard helper against an isolated local peer."""
import argparse
import base64
import statistics
import os
from pathlib import Path
import plistlib
import secrets
import shutil
import subprocess
import tempfile


FIXTURES = Path(__file__).resolve().parent
SOURCE = FIXTURES.parents[1]


def prepare(directory):
    # Build only a disposable test copy. Fail closed if a substitution goes stale.
    app = directory / "Runner.app" / "Contents"
    src = directory / "src"
    bridge = directory / "bridge"
    for folder in (app / "MacOS", app / "Helpers", src, bridge):
        folder.mkdir(parents=True)
    (app / "Info.plist").write_bytes(plistlib.dumps({
        "CFBundleExecutable": "Harness",
        "CFBundleIdentifier": "local.btswitch.simulation-only",
        "CFBundlePackageType": "APPL",
        "LSUIElement": True,
    }))

    shutil.copyfile(SOURCE / "src/AudioRoute.h", src / "AudioRoute.h")
    shutil.copyfile(SOURCE / "src/TextLink.h", src / "TextLink.h")
    shutil.copyfile(SOURCE / "src/ClipboardImage.h", src / "ClipboardImage.h")
    header = (SOURCE / "src/ClipboardBridge.h").read_text()
    if header.count("NSPasteboard.generalPasteboard") != 1:
        raise RuntimeError("Review pasteboard isolation after ClipboardBridge changes")
    (src / "ClipboardBridge.h").write_text(header.replace("NSPasteboard.generalPasteboard", "simBoard"))

    for name in ("go.mod", "wire.go", "imagewire.go", "picture.go", "unicode.go"):
        shutil.copyfile(SOURCE / "bridge" / name, bridge / name)
    shutil.copyfile(FIXTURES / "mock_darwin.go", bridge / "mock_darwin.go")
    channel = (SOURCE / "bridge/bluetooth_darwin.m").read_text()
    start = channel.index("int btOpen(")
    end = channel.index("int btSend(", start)
    channel = channel[:start] + (FIXTURES / "mock_channel.m").read_text() + channel[end:]
    if "openRFCOMMChannel" in channel:
        raise RuntimeError("Unexpected hardware access in the mock channel")
    (bridge / "bluetooth_darwin.m").write_text(channel)

    helper = (SOURCE / "bridge/main_darwin.go").read_text()
    if helper.count("defer raw.Close()") != 1:
        raise RuntimeError("Review helper isolation after bridge changes")

    helper = helper.replace("defer raw.Close()", "defer raw.Close()\n\tgo mockServer(q)")
    (bridge / "main_darwin.go").write_text(helper)
    subprocess.run(["go", "build", "-buildvcs=false", "-o", app / "Helpers/TextBridge", "."],
                   cwd=bridge, check=True)
    runner = app / "MacOS/Harness"
    subprocess.run(["xcrun", "clang", "-fobjc-arc", "-fblocks", "-Wno-deprecated-declarations",
                    "-framework", "Cocoa", "-framework", "ImageIO", "-framework", "IOBluetooth", "-framework", "Security",
                    "-I", directory, FIXTURES / "harness.m", "-o", runner], check=True)
    return runner


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--speed", action="store_true", help="also time mock links at 50/100/200 kB/s")
    parser.add_argument("--memory", action="store_true", help="stress one clipboard bridge and track resources")
    args = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="btswitch-sim-") as tmp:
        directory = Path(tmp).resolve()
        runner = prepare(directory)
        key = base64.b32encode(secrets.token_bytes(16)).decode("ascii").rstrip("=")
        env = dict(os.environ, BTS_SIM_KEY=key)
        env.pop("BTS_SIM_RATE", None)
        env.pop("BTS_SIM_MEMORY", None)
        env.pop("BTS_SIM_PICTURES", None)
        subprocess.run([runner], check=True, env=dict(env, BTS_SIM_PICTURES="1", BTS_SIM_RATE="100000"), timeout=130)
        subprocess.run([runner], check=True, env=env, timeout=85)
        if args.memory:
            subprocess.run([runner], check=True, env=dict(env, BTS_SIM_MEMORY="1"), timeout=260)
        if args.speed:
            print("Simulated bytes/s | UTF-8 bytes | median to Windows (ms) | median to Mac (ms)", flush=True)
            for rate in (50000, 100000, 200000):
                output = subprocess.check_output([runner], env=dict(env, BTS_SIM_RATE=str(rate)),
                                                 text=True, timeout=170)
                rows = {}
                for line in output.splitlines():
                    size, outbound, inbound = line.split()
                    rows.setdefault(int(size), []).append((float(outbound), float(inbound)))
                assert sorted(rows) == [256, 1024, 10240, 65536]
                for size, values in rows.items():
                    assert len(values) == 7
                    outbound, inbound = map(statistics.median, zip(*values))
                    print(f"{rate} | {size} | {outbound:.1f} | {inbound:.1f}", flush=True)


if __name__ == "__main__":
    main()
