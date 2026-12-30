"""Prints SIM=<id> for the first available simulator whose name starts with one of the arguments."""
import json, subprocess, sys

listing = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))
devices = [d for runtime, group in listing["devices"].items() if "iOS" in runtime for d in group]
for name in sys.argv[1:]:
    for device in devices:
        if device["name"].startswith(name):
            print("Using", device["name"], file=sys.stderr)
            print("SIM=" + device["udid"])
            sys.exit()
sys.exit("No simulator found for " + ", ".join(sys.argv[1:]))
