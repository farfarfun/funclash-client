"""Share only generated public Dart files across one native release matrix."""

import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys

BUNDLE = Path("build/public-dart")
ROOTS = (Path("lib"), Path("controller/lib"))
PATTERNS = ("l10n/l10n.dart", "l10n/intl/*.dart", "*/generated/*.dart")


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def manifest(root, sdk):
    files = {}
    for package in ROOTS:
        patterns = PATTERNS
        if package == Path("controller/lib"):
            patterns += ("common/contributors.dart",)
        for pattern in patterns:
            sources = list((root / package).glob(pattern))
            if not sources:
                raise ValueError(f"Missing generated sources in {package}/{pattern}")
            for path in sources:
                if path.is_symlink() or not path.resolve().is_relative_to(root.resolve()):
                    raise ValueError("Unexpected source location")
                files[path.relative_to(root).as_posix()] = digest(path)
    return {
        "client": os.environ["GITHUB_SHA"],
        "flutter": sdk["frameworkRevision"],
        "dart": sdk["dartSdkVersion"],
        "locks": [digest(package.parent / "pubspec.lock") for package in ROOTS],
        "files": files,
    }


def main(mode):
    sdk = json.loads(subprocess.check_output(["flutter", "--version", "--machine"],
                                             shell=os.name == "nt", text=True))
    index = BUNDLE / "manifest.json"
    if mode == "save":
        if os.environ["TARGET"] != "checks":
            raise ValueError("Only the public checks job can export generated files")
        data = manifest(Path("."), sdk)
        for path in data["files"]:
            (BUNDLE / path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(path, BUNDLE / path)
        index.write_text(json.dumps(data, sort_keys=True))
    elif mode == "restore":
        data = manifest(BUNDLE, sdk)
        if data != json.loads(index.read_text()):
            raise ValueError("Generated sources, SDK or dependency locks differ")
        for path in data["files"]:
            Path(path).parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(BUNDLE / path, path)
    else:
        raise ValueError("Expected save or restore")


if __name__ == "__main__":
    main(sys.argv[1])
