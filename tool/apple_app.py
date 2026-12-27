#!/usr/bin/env python3
"""apple_app.py <app>   Says what Apple's shop would turn a finished app down for, before it goes there.

Some functions could tell one device from another, so Apple takes an app that uses one of them only with the reason in a file
PrivacyInfo.xcprivacy. The app has one, and so has every library in it that uses any, because the one of the app does not count
for them. What a program uses is among the names that it asks the system for, and nothing but names is read here. The list is
Apple's: https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api"""
import pathlib, plistlib, sys

FILE = "PrivacyInfo.xcprivacy"
NAMES = {
    "FileTimestamp": """_stat _fstat _lstat _fstatat _getattrlist _getattrlistbulk _fgetattrlist _getattrlistat _NSFileCreationDate
        _NSFileModificationDate _NSURLContentModificationDateKey _NSURLCreationDateKey fileModificationDate""",
    "SystemBootTime": "_mach_absolute_time systemUptime",
    "DiskSpace": """_statfs _fstatfs _statvfs _fstatvfs _NSFileSystemFreeSize _NSFileSystemSize _NSURLVolumeAvailableCapacityKey
        _NSURLVolumeAvailableCapacityForImportantUsageKey _NSURLVolumeAvailableCapacityForOpportunisticUsageKey _NSURLVolumeTotalCapacityKey""",
    "ActiveKeyboards": "activeInputModes",
    "UserDefaults": "_OBJC_CLASS_$_NSUserDefaults",
}


def find_faults(bundle, is_ours):
    facts = plistlib.loads((bundle / "Info.plist").read_bytes())
    program = facts["CFBundleExecutable"]
    # Without an answer Apple keeps a build back until somebody has gone through its questions.
    if is_ours and not isinstance(facts.get("ITSAppUsesNonExemptEncryption"), bool):
        yield f"{program} does not say whether Apple needs papers about its encryption"
    # Every name in a program ends with a zero, and begins after one.
    names = {part for part in (bundle / program).read_bytes().split(b"\0") if part.isascii()}
    file = bundle / FILE
    said = plistlib.loads(file.read_bytes())["NSPrivacyAccessedAPITypes"] if file.exists() else []
    reasons = {each["NSPrivacyAccessedAPIType"].removeprefix("NSPrivacyAccessedAPICategory") for each in said if each["NSPrivacyAccessedAPITypeReasons"]}
    for category, candidates in NAMES.items():
        used = [name for name in candidates.split() if name.encode() in names]
        if used and category not in reasons:
            yield f"{program} uses {', '.join(used)}, and {FILE} gives no reason for {category}"
        # What others say about their library is theirs to know.
        if is_ours and category in reasons and not used:
            yield f"{program} gives a reason for {category}, and uses nothing of it"


app = pathlib.Path(sys.argv[1])
faults = [*find_faults(app, True), *(fault for part in sorted(app.glob("Frameworks/*.framework")) for fault in find_faults(part, False))]
if faults:
    sys.exit("\n".join(faults))
