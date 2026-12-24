#!/usr/bin/env python3
"""Writes the crash reports testers sent from TestFlight to a file. The file is never printed:
the logs of this repository are public, so the workflow encrypts it.

Usage: crash-reports.py <bundle id> <file>
Environment: as build-state.py. Prints only how many there are.
"""
import importlib.util, json, pathlib, sys, urllib.error

spec = importlib.util.spec_from_file_location("state", pathlib.Path(__file__).with_name("build-state.py"))
state = importlib.util.module_from_spec(spec)
spec.loader.exec_module(state)

bundle, out = sys.argv[1:3]
app = state.ask("apps", **{"filter[bundleId]": bundle})["data"][0]["id"]
found = {}
# Who sent it is not asked for.
for kind in ("betaFeedbackCrashSubmissions", "betaFeedbackScreenshotSubmissions"):
    fields = "createdDate,comment,deviceModel,osVersion,appUptimeInMilliseconds,buildBundleId,build"
    try:
        found[kind] = state.ask(f"apps/{app}/{kind}", **{"sort": "-createdDate", "limit": "20", "include": "build", "fields[builds]": "version", f"fields[{kind}]": fields})
    except urllib.error.HTTPError as error:
        print(kind, "asked, and refused:", error.code)
        found[kind] = {"data": [], "error": error.read().decode(errors="replace")}
    print(kind, len(found[kind]["data"]))
for report in found["betaFeedbackCrashSubmissions"]["data"]:
    try:
        report["log"] = state.ask(f"betaFeedbackCrashSubmissions/{report['id']}/crashLog")["data"]["attributes"].get("logText")
    except urllib.error.HTTPError as error:
        report["log"] = f"none: {error.code}"
pathlib.Path(out).write_text(json.dumps(found, ensure_ascii=False, indent=1))
