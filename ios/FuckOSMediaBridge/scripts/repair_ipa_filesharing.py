"""Add iOS Documents sharing keys to an unsigned Media Bridge IPA."""

import argparse
import plistlib
import zipfile
from pathlib import Path


def repair(source: Path, destination: Path) -> None:
    with zipfile.ZipFile(source) as incoming:
        plist_names = [name for name in incoming.namelist()
                       if name.startswith("Payload/") and name.endswith(".app/Info.plist")]
        if len(plist_names) != 1:
            raise ValueError("IPA must contain exactly one app Info.plist")
        plist_name = plist_names[0]
        info = plistlib.loads(incoming.read(plist_name))
        info["UIFileSharingEnabled"] = True
        info["LSSupportsOpeningDocumentsInPlace"] = True
        destination.parent.mkdir(parents=True, exist_ok=True)
        with zipfile.ZipFile(destination, "w") as outgoing:
            for entry in incoming.infolist():
                data = (plistlib.dumps(info) if entry.filename == plist_name
                        else incoming.read(entry.filename))
                outgoing.writestr(entry, data)
    with zipfile.ZipFile(destination) as result:
        final = plistlib.loads(result.read(plist_name))
        if not final["UIFileSharingEnabled"]:
            raise RuntimeError("File sharing key missing from repaired IPA")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("destination", type=Path)
    args = parser.parse_args()
    repair(args.source, args.destination)
