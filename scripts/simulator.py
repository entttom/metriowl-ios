#!/usr/bin/env python3
"""Prints "<runtime id> <device type id>" for the test simulator: the newest available iOS runtime that supports the
wanted device family, and the newest such device type in it.

Usage: scripts/simulator.py iphone|ipad

Runtimes made for a single new device (e.g. iOS-27-2-iPhone19-4) share the version number of the regular runtime but
support only that device; choosing by version alone picks them and `simctl create` fails with "Incompatible device".
"""
import json
import re
import subprocess
import sys

FAMILIES = {
    # iPhone Pro without Max, e.g. iPhone-18-Pro
    "iphone": re.compile(r"\.iPhone-(\d+)-Pro$"),
    # iPad Pro 11-inch with a chip generation, e.g. iPad-Pro-11-inch-M5-12GB
    "ipad": re.compile(r"\.iPad-Pro-11-inch-M(\d+)-"),
}


def version_key(version):
    return [int(part) for part in version.split(".")]


def main():
    if len(sys.argv) != 2 or sys.argv[1] not in FAMILIES:
        sys.exit("usage: simulator.py iphone|ipad")
    pattern = FAMILIES[sys.argv[1]]
    listing = subprocess.run(["xcrun", "simctl", "list", "runtimes", "-j"], check=True, capture_output=True, text=True)
    runtimes = [
        r for r in json.loads(listing.stdout)["runtimes"] if r["platform"] == "iOS" and r["isAvailable"]
    ]
    runtimes.sort(key=lambda r: version_key(r["version"]), reverse=True)
    for runtime in runtimes:
        types = []
        for device_type in runtime.get("supportedDeviceTypes", []):
            match = pattern.search(device_type["identifier"])
            if match:
                types.append((int(match.group(1)), device_type["identifier"]))
        if types:
            print(runtime["identifier"], max(types)[1])
            return
    sys.exit(f"no iOS simulator runtime supports a {sys.argv[1]} test device")


if __name__ == "__main__":
    main()
