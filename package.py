#!/usr/bin/env python3
"""Build an install ZIP from a verified distribution-only payload."""
import argparse
import hashlib
import json
import re
import zipfile
from pathlib import Path

BASE = "BepInEx/plugins/BluePrinceI18n/"
FIXED = {
    "BluePrinceI18n.dll", "THIRD_PARTY_NOTICES.txt", "translations/runtime.csv",
    "translations/reviewed-overrides.tsv", "fonts/font_mapping.csv", "fonts/font_overrides.csv",
    "fonts/font_material_inherit.csv", "fonts/font_style_flags.csv", "fonts/icon_tuning.csv",
    "fonts/draft_bird_symbol_offsets.csv", "fonts/classroom_board.json", "fonts/classroom_grade_labels.json",
    "fonts/foundation_board.json", "fonts/breakroom_board.json", "fonts/baked-release/catalog.json",
    "textures/bp-mila-hatches.png", "textures/bp-periodic-hatches.png",
}
DOCS = ["README.md", "Install.cmd", "Install.ps1"]
SHA = re.compile("[0-9a-f]{64}")
ATLAS = re.compile("fonts/baked-release/[0-9a-f]{20}/font(?:\\.tbl|(?:\\.0[1-7])?\\.atlas\\.gz)")
TEX = re.compile(r"textures/(?![_.])[^/\\:]+\.png", re.I)
DRAFT = re.compile(r"(^|[-_. ])(preview|draft|ref|compare|before|after|tmp|backup|test)([-_. ]|$)", re.I)


def validate(z):
    members = z.infolist()
    if not members or len(members) > 3000 or sum(x.file_size for x in members) > 1024**3:
        raise ValueError("unexpected staging archive size")
    if len({x.filename.casefold() for x in members}) != len(members):
        raise ValueError("duplicate Windows archive path")
    if z.getinfo("manifest.json").file_size > 1024**2:
        raise ValueError("oversized manifest")
    meta = json.loads(z.read("manifest.json"))
    if meta.get("schema") != 1 or meta.get("profile") != "distribution" or meta.get("local_qa_only") is not False:
        raise ValueError("only cleared distribution payloads may enter this workflow")
    files = meta["sha256"]
    if not FIXED <= files.keys() or set(z.namelist()) != {"manifest.json", *(BASE + name for name in files)}:
        raise ValueError("missing or unexpected payload file")
    for name, expected in files.items():
        if name not in FIXED and not (ATLAS.fullmatch(name) or (TEX.fullmatch(name) and not DRAFT.search(name[9:]))):
            raise ValueError(f"development or unexpected file in payload: {name}")
        if not SHA.fullmatch(expected):
            raise ValueError("invalid checksum")
        with z.open(BASE + name) as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != expected:
                raise ValueError(f"checksum mismatch: {name}")
    return files


def package(staging, output):
    if output.exists():
        raise ValueError("output already exists")
    out = output.with_suffix(output.suffix + ".partial")
    if out.exists():
        raise ValueError("previous packaging attempt still exists")
    try:
        with zipfile.ZipFile(staging) as z:
            files = validate(z)
            with zipfile.ZipFile(out, "x", compresslevel=3, compression=zipfile.ZIP_DEFLATED) as packed:
                for name in sorted(files):
                    packed.writestr(BASE + name, z.read(BASE + name))
                for doc in DOCS:
                    packed.write(Path(__file__).parent / doc, doc)
        with zipfile.ZipFile(out) as z:
            if set(z.namelist()) != set(DOCS) | {BASE + name for name in files} or z.testzip():
                raise ValueError("distribution ZIP did not verify")
        out.rename(output)
    finally:
        out.unlink(missing_ok=True)


def self_test(root):
    staging = root / "test-staging.zip"
    output = root / "test-install.zip"
    files = {name: b"CI fixture only" for name in FIXED}
    def fixture(path, data, **extra):
        hashes = {k: hashlib.sha256(v).hexdigest() for k, v in data.items()}
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("manifest.json", json.dumps(dict(schema=1, profile="distribution", local_qa_only=False, sha256=hashes) | extra))
            for k, v in data.items():
                z.writestr(BASE + k, v)
    fixture(staging, files)
    package(staging, output)
    invalid = root / "invalid.zip"
    for suffix, data, extra in [
        ("QA package", files, {"local_qa_only": True}),
        ("source font", files | {"fonts/source.otf": b"OTTO"}, {}),
        ("editing data", files | {"nudge_text.tsv": b"header"}, {}),
        ("draft image", files | {"textures/test-draft.png": b"fixture"}, {}),
        ("escape path", files | {"../escape.png": b"fixture"}, {}),
    ]:
        fixture(invalid, data, **extra)
        try:
            package(invalid, root / "unexpected.zip")
        except ValueError:
            continue
        raise RuntimeError(f"an invalid staging package passed ({suffix})")
    print("Packaging smoke passed; development inputs and local QA archives rejected.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--input", type=Path)
    p.add_argument("--output", type=Path)
    p.add_argument("--self-test", type=Path)
    a = p.parse_args()
    if a.self_test:
        a.self_test.mkdir(parents=True, exist_ok=True)
        self_test(a.self_test)
    elif a.input and a.output:
        package(a.input, a.output)
    else:
        p.error("specify input/output or a directory for --self-test")
