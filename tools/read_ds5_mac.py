#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""Read the Bluetooth addresses of a USB-connected PlayStation controller.

Plug a DualSense / DualSense Edge / DualShock 4 into this computer with a USB
data cable. The controller must already be paired with the console. The script
reads the controller's own address and the address of the console it is paired
with from the USB HID feature reports (the same reports wake-on-pad /
pywakepsx-on-bt use).

Output (stdout, easy to parse):
    CONTROLLER_MAC=AA:BB:CC:DD:EE:FF
    CONSOLE_MAC=11:22:33:44:55:66
    CONTROLLER_NAME=DualSense

or with --json:
    {"controller_mac": "...", "console_mac": "...", "controller_name": "..."}

Diagnostics go to stderr. Exit codes: 0 ok, 1 no controller / read failed,
2 hidapi missing.
"""

import argparse
import json
import sys

SONY = 0x054C

# product id -> (name, feature report id, report length)
CONTROLLERS = {
    0x05C4: ("DualShock 4", 0x12, 16),
    0x09CC: ("DualShock 4 v2", 0x12, 16),
    0x0CE6: ("DualSense", 0x09, 20),
    0x0DF2: ("DualSense Edge", 0x09, 20),
}


def fmt(bs):
    """HID addresses are stored little-endian."""
    return ":".join(f"{x:02X}" for x in reversed(bs))


def is_zero(mac):
    return mac.replace(":", "") == "0" * 12


def find_controller(hid):
    errors = []
    found = False
    for info in hid.enumerate(SONY):
        pid = info.get("product_id")
        if pid not in CONTROLLERS:
            continue
        name, report_id, length = CONTROLLERS[pid]
        found = True
        dev = hid.device()
        try:
            dev.open_path(info["path"])
            data = dev.get_feature_report(report_id, length)
        except OSError as e:
            errors.append(f"{name}: could not read ({e})")
            continue
        finally:
            try:
                dev.close()
            except Exception:
                pass
        if len(data) < 16 or data[0] != report_id:
            errors.append(f"{name}: unexpected report ({len(data)} bytes) - connect it by USB, not Bluetooth")
            continue
        controller = fmt(data[1:7])
        console = fmt(data[10:16])
        if is_zero(controller):
            errors.append(f"{name}: controller address is empty - connect it by USB, not Bluetooth")
            continue
        console_ok = not is_zero(console)
        if not console_ok:
            print(f"{name}: no paired console address in the report "
                  "(pair the controller with the PS5 over USB first)", file=sys.stderr)
        return {
            "controller_mac": controller,
            "console_mac": console if console_ok else "",
            "controller_name": name,
        }
    if not found:
        print("No DualShock 4 / DualSense found on USB. Plug it in with a USB data cable "
              "(charging-only cables do not work).", file=sys.stderr)
    else:
        # hidapi enumerates several HID interfaces per controller; only one answers
        for msg in errors[:2]:
            print(msg, file=sys.stderr)
        if len(errors) > 2:
            print("... is the controller connected by USB (not Bluetooth)?", file=sys.stderr)
    return None


def main():
    parser = argparse.ArgumentParser(description="Read controller and console Bluetooth addresses over USB.")
    parser.add_argument("--json", action="store_true", help="print one JSON object")
    args = parser.parse_args()

    try:
        import hid  # type: ignore
    except Exception as e:
        print(f"hidapi is not installed ({e}). Install it with: python -m pip install hidapi", file=sys.stderr)
        return 2

    result = find_controller(hid)
    if not result:
        return 1

    if args.json:
        print(json.dumps(result))
    else:
        print(f"CONTROLLER_MAC={result['controller_mac']}")
        print(f"CONSOLE_MAC={result['console_mac']}")
        print(f"CONTROLLER_NAME={result['controller_name']}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
