"""Prepare the published Dockyard ZIP for the ordinary browser qualification runner."""

import argparse
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile


def prepare(archive, receipt, out):
    published = json.loads(receipt.read_text())
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    if digest != published["zip_sha256"]:
        raise ValueError("release ZIP differs from the recorded itch build")
    out.mkdir(parents=True, exist_ok=False)
    folder = out / "export"
    members = {}
    with ZipFile(archive) as z:
        for entry in z.infolist():
            if entry.is_dir():
                continue
            path = Path(entry.filename)
            if path.is_absolute() or ".." in path.parts or str(path) in members:
                raise ValueError(f"invalid release member {path}")
            contents = z.read(entry)
            target = folder / path
            target.parent.mkdir(exist_ok=True, parents=True)
            target.write_bytes(contents)
            members[str(path)] = hashlib.sha256(contents).hexdigest()
    if (
        len(members) != published["fetched_files_identical"]
        or "index.html" not in members
    ):
        raise ValueError("incomplete release member set")
    record = dict(
        result="VERIFIED_PUBLISHED_ZIP",
        itch_build=published["itch_build"],
        zip_sha256=digest,
        export_files=members,
    )
    (out / "report.json").write_text(json.dumps(record, indent=2) + "\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("out", type=Path)
    parser.add_argument(
        "--receipt",
        type=Path,
        default=Path(__file__).resolve().parents[1] / "online/itch-release.json",
    )
    args = parser.parse_args()
    prepare(args.archive, args.receipt, args.out)
