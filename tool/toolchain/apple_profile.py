#!/usr/bin/env python3
"""apple_profile.py <profile> <certificate> <app> <ios|tvos>   Prints the rights that the app gets from a profile of Apple, as
its signature wants them. When Apple's shop would not take the app with this profile and this certificate, it says why instead."""
import datetime, hashlib, pathlib, plistlib, subprocess, sys

SYSTEMS = {"ios": "iOS", "tvos": "tvOS"}
# What an app needs that asks for nothing special. Apple's shop gives these to every app, and Xcode takes over the same ones.
RIGHTS = ("application-identifier", "beta-reports-active", "com.apple.developer.team-identifier", "get-task-allow")


def fail(reason):
    sys.exit(f"{sys.argv[1]} {reason}")


path, certificate, app, system = sys.argv[1:]
# Apple has signed it. Whether that is in order is for Apple to say, and here it is only taken out.
opened = subprocess.run(["openssl", "smime", "-verify", "-noverify", "-inform", "der", "-in", path], capture_output=True)
if opened.returncode:
    fail("is no profile of Apple")
profile = plistlib.loads(opened.stdout)
rights = profile["Entitlements"]
[team] = profile["TeamIdentifier"]
name = plistlib.loads(pathlib.Path(app, "Info.plist").read_bytes())["CFBundleIdentifier"]
if SYSTEMS[system] not in profile["Platform"]:
    fail(f"is for {', '.join(profile['Platform'])} and not for {SYSTEMS[system]}")
if rights["application-identifier"] != f"{team}.{name}":
    fail(f"is for {rights['application-identifier']} and not for {team}.{name}")
if "ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices") or rights.get("get-task-allow"):
    fail("is not for the App Store")
if profile["ExpirationDate"] < datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None):
    fail(f"ended on {profile['ExpirationDate']:%Y-%m-%d}")
if hashlib.sha1(pathlib.Path(certificate).read_bytes()).digest() not in [hashlib.sha1(each).digest() for each in profile["DeveloperCertificates"]]:
    fail("does not know the certificate. It was made with another one")
sys.stdout.buffer.write(plistlib.dumps({right: rights[right] for right in RIGHTS if right in rights}))
