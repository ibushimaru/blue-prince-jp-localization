#!/usr/bin/env python3
"""Build an install ZIP from a verified distribution-only payload."""
import argparse
import hashlib
import json
import re
import subprocess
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
DOCS = ["README.txt", "Install.cmd", "Uninstall.cmd", "Install.ps1"]
DECK_DLL = "vendor/SteamDeck/BluePrinceI18n.dll"
DECK = {DECK_DLL, "SteamDeck.sh", "vendor/steamdeck.py", "vendor/steamdeck-files.json"}
UNITY_BASE_NAME = "6000.0.58.zip"
UNITY_BASE_URL = "https://unity.bepinex.dev/libraries/6000.0.58.zip"
UNITY_BASE_SHA256 = "d981f87af82975a83bc02dd440c976024b39c132ea51a79ad718b18251fecd5d"

# Downloaded only when building the release, never by Install.cmd/Install.ps1.
VENDOR = {
    "BepInEx.zip": (
        "https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip",
        "3616d6a67f5f595973ec4aa7bd7edaf7f799d5bb9926f7146a6dcc7b4abf478f",
    ),
    "BepInEx-source.zip": (
        "https://codeload.github.com/BepInEx/BepInEx/zip/3fab71a1914132a1ce3a545caf3192da603f2258",
        "12781a0a4564e99f8b31f290c28199ce30f81aa2a236991a4a7df4111ac0d45c",
    ),
    "BepInEx-Xbox.zip": (
        "https://builds.bepinex.dev/projects/bepinex_be/788/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.788%2B5b766a3.zip",
        "f4cc496bd098a0df4164b81e3737297707f13a47c2478dba2f60eefab784817a",
    ),
    "BepInEx-Xbox-source.zip": (
        "https://codeload.github.com/BepInEx/BepInEx/zip/5b766a3b7f6c164d4798924a93f3acf4db769d06",
        "ccea1256ef0552f51be640bf5e38f45667d3f95d609ea95ce386338a952993d0",
    ),
    "LICENSE": (
        "https://raw.githubusercontent.com/BepInEx/BepInEx/3fab71a1914132a1ce3a545caf3192da603f2258/LICENSE",
        "f2ceca48af033d8adf337a8f9453e633cfad10a1f8c9fec2e5ae55a2d8ffe952",
    ),
    "UnityDoorstop-source.zip": (
        "https://codeload.github.com/NeighTools/UnityDoorstop/zip/33dab9a6733862eb81869ff08431d9478b28784b",
        "a71789ffcb359f6a37c6d2c7bbdd0527231e9db00bf46637693cff88ba7ffb80",
    ),
    "dotnet-LICENSE.TXT": (
        "https://raw.githubusercontent.com/dotnet/runtime/v6.0.7/LICENSE.TXT",
        "cfc21f5e8bd655ae997eec916138b707b1d290b83272c02a95c9f821b8c87310",
    ),
    "dotnet-THIRD-PARTY-NOTICES.TXT": (
        "https://raw.githubusercontent.com/dotnet/runtime/v6.0.7/THIRD-PARTY-NOTICES.TXT",
        "55ff71c32f96483c2f4e061eb78ee9bf3d8d562d00143c67b361bb4ce989fe44",
    ),
}
VENDOR_NOTES = """BepInEx / Unity IL2CPP / Windows x64
Both archives are unmodified upstream builds. Only one is installed.
Steam: BepInEx.zip 6.0.0-be.755
Source: BepInEx-source.zip (3fab71a1914132a1ce3a545caf3192da603f2258)
Xbox app: BepInEx-Xbox.zip 6.0.0-be.788
Source: BepInEx-Xbox-source.zip (5b766a3b7f6c164d4798924a93f3acf4db769d06)
BepInEx is licensed under the GNU Lesser General Public License (see LICENSE).

Each upstream archive includes UnityDoorstop 4.5.0, licensed under the GNU
Lesser General Public License (see UnityDoorstop-source.zip), and the .NET
6.0.7 runtime (see dotnet-LICENSE.TXT and dotnet-THIRD-PARTY-NOTICES.TXT).
The runtime build used by BepInEx is at https://github.com/BepInEx/dotnet-runtime/releases/tag/6.0.7
These are third-party components, separate from the game's files and mod data.
"""
SHA = re.compile("[0-9a-f]{64}")
ATLAS = re.compile("fonts/baked-release/[0-9a-f]{20}/font(?:\\.tbl|(?:\\.0[1-7])?\\.atlas\\.gz)")
TEX = re.compile(r"textures/(?![_.])[^/\\:]+\.png", re.I)
DRAFT = re.compile(r"(^|[-_. ])(preview|draft|ref|compare|before|after|tmp|backup|test)([-_. ]|$)", re.I)
IN_GAME_DRAFT_TEXTURES = {"textures/rp-draft.png"}
REVIEWED_OVERLAYS = {
    f"video-overlays/{clip}.dat"
    for clip in ["_INTRO", "RECLAMATION", "THE-TRUE-ENDING", "WINDUP",
                 *(f"ALZARA {i}" for i in range(1, 7))]
}



def validate(z, owner_test=False):
    members = z.infolist()
    if not members or len(members) > 3000 or sum(x.file_size for x in members) >= 2 * 1024**3:
        raise ValueError("unexpected staging archive size")
    if len({x.filename.casefold() for x in members}) != len(members):
        raise ValueError("duplicate Windows archive path")
    if z.getinfo("manifest.json").file_size > 1024**2:
        raise ValueError("oversized manifest")
    meta = json.loads(z.read("manifest.json"))
    if meta.get("schema") != 1 or meta.get("profile") != "distribution" or meta.get("local_qa_only") is not False:
        raise ValueError("invalid distribution payload")
    expected_profile = True if owner_test else None
    if meta.get("owner_test_only") is not expected_profile:
        raise ValueError("owner-test and public staging payloads are not interchangeable")
    files = meta["sha256"]
    if not (FIXED | REVIEWED_OVERLAYS) <= files.keys() or set(z.namelist()) != {"manifest.json", *(BASE + name for name in files)}:
        raise ValueError("missing or unexpected payload file")
    for name, expected in files.items():
        if name not in FIXED and name not in REVIEWED_OVERLAYS and not (
                ATLAS.fullmatch(name) or (TEX.fullmatch(name) and (name in IN_GAME_DRAFT_TEXTURES or not DRAFT.search(name[9:])))):
            raise ValueError(f"development or unexpected file in payload: {name}")
        if not SHA.fullmatch(expected):
            raise ValueError("invalid checksum")
        with z.open(BASE + name) as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != expected:
                raise ValueError(f"checksum mismatch: {name}")
    return files


def checked_vendor(root, name):
    p = root / name
    with p.open("rb") as f:
        if hashlib.file_digest(f, "sha256").hexdigest() != VENDOR[name][1]:
            raise ValueError(f"upstream dependency checksum mismatch: {name}")
    return p


def fetch_vendor(root):
    root.mkdir(parents=True, exist_ok=True)
    for name, (url, _) in VENDOR.items():
        p = root / name
        if p.exists():
            checked_vendor(root, name)
            continue
        temp = root / f"{name}.partial"
        try:
            print(f"Fetching pinned {name}", flush=True)
            subprocess.run(["curl", "--fail", "--silent", "--show-error", "--location",
                            "--retry", "2", "--max-time", "90", "--proto", "=https", "--output", str(temp), url],
                           check=True)
            with temp.open("rb") as f:
                if hashlib.file_digest(f, "sha256").hexdigest() != VENDOR[name][1]:
                    raise ValueError(f"upstream dependency checksum mismatch: {name}")
            temp.rename(p)
        finally:
            temp.unlink(missing_ok=True)


def unpack_vendor(archive, root):
    root.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive) as z:
        members = z.infolist()
        if len(members) != len(VENDOR) or set(z.namelist()) != set(VENDOR):
            raise ValueError("unexpected pinned-dependency staging archive")
        for name, (_, expected) in VENDOR.items():
            if z.getinfo(name).file_size > 48 * 1024 * 1024:
                raise ValueError(f"unexpected upstream dependency size: {name}")
            content = z.read(name)
            if hashlib.sha256(content).hexdigest() != expected:
                raise ValueError(f"upstream dependency checksum mismatch: {name}")
            with (root / name).open("xb") as f:
                f.write(content)


def package(staging, output, vendor, owner_test=False, unity_base_libs=None, *, deck_input):
    if unity_base_libs is not None:
        if not owner_test:
            raise ValueError("offline Unity library bundle is limited to private owner tests until cleared")
        with unity_base_libs.open("rb") as f:
            if hashlib.file_digest(f, "sha256").hexdigest() != UNITY_BASE_SHA256:
                raise ValueError("Unity base libraries checksum mismatch")
    if output.exists():
        raise ValueError("output already exists")
    if owner_test and not output.name.endswith("-Owner-Test-Windows.zip"):
        raise ValueError("owner-test archive needs the owner-test suffix")
    out = output.with_suffix(output.suffix + ".partial")
    if out.exists():
        raise ValueError("previous packaging attempt still exists")
    try:
        with zipfile.ZipFile(staging) as z:
            files = validate(z, owner_test)
            with zipfile.ZipFile(deck_input) as dz:
                deck_files = validate(dz, owner_test)
                dll = "BluePrinceI18n.dll"
                if deck_files.keys() != files.keys() or any(deck_files[n] != files[n] for n in files if n != dll):
                    raise ValueError("Windows and Deck data differ outside the platform DLL")
                deck_bytes = dz.read(BASE + dll)
                if deck_input != staging and (deck_files[dll] == files[dll] or b"DeckFloorplans" not in deck_bytes or b"DeckFloorplans" in z.read(BASE + dll)):
                    raise ValueError("Incorrect platform DLLs")
            bundle = {name: checked_vendor(vendor, name) for name in VENDOR}
            with zipfile.ZipFile(out, "x", compresslevel=3, compression=zipfile.ZIP_DEFLATED) as packed:
                for name in sorted(files):
                    packed.writestr(BASE + name, z.read(BASE + name))
                for doc in DOCS:
                    packed.write(Path(__file__).parent / doc, doc)
                # Force LF and Linux executable permissions even for builds on Windows.
                for source, target, mode in (("SteamDeck.sh", "SteamDeck.sh", 0o755),
                                             ("steamdeck.py", "vendor/steamdeck.py", 0o644)):
                    entry = zipfile.ZipInfo(target)
                    entry.create_system = 3
                    entry.external_attr = (0o100000 | mode) << 16
                    packed.writestr(entry, Path(__file__).with_name(source).read_text(encoding="utf8").encode("utf8"))
                packed.writestr(DECK_DLL, deck_bytes)
                packed.writestr("vendor/steamdeck-files.json", json.dumps(deck_files, sort_keys=True))
                for name, path in bundle.items():
                    packed.write(path, "vendor/" + name, compress_type=zipfile.ZIP_STORED)
                notes = VENDOR_NOTES
                if unity_base_libs is not None:
                    packed.write(unity_base_libs, "vendor/" + UNITY_BASE_NAME, compress_type=zipfile.ZIP_STORED)
                    notes += f"\nUnity {UNITY_BASE_NAME}: cached BepInEx-hosted base libraries for matching first startup.\nSource: {UNITY_BASE_URL}\n"
                packed.writestr("vendor/NOTICE.txt", notes)
        with zipfile.ZipFile(out) as z:
            expected = set(DOCS) | DECK | {BASE + name for name in files} | {"vendor/" + name for name in VENDOR} | {"vendor/NOTICE.txt"}
            if unity_base_libs is not None:
                expected.add("vendor/" + UNITY_BASE_NAME)
            if set(z.namelist()) != expected or z.testzip():
                raise ValueError("distribution ZIP did not verify")
        out.rename(output)
    finally:
        out.unlink(missing_ok=True)


def self_test(root, vendor):
    staging = root / "test-staging.zip"
    output = root / "test-install.zip"
    files = {name: b"CI fixture only" for name in FIXED | REVIEWED_OVERLAYS | IN_GAME_DRAFT_TEXTURES}
    def fixture(path, data, **extra):
        hashes = {k: hashlib.sha256(v).hexdigest() for k, v in data.items()}
        with zipfile.ZipFile(path, "w") as z:
            z.writestr("manifest.json", json.dumps(dict(schema=1, profile="distribution", local_qa_only=False, sha256=hashes) | extra))
            for k, v in data.items():
                z.writestr(BASE + k, v)
    fixture(staging, files)
    package(staging, output, vendor, deck_input=staging)
    owner_fixture = root / "owner-staging.zip"
    owner_output = root / "Fixture-Owner-Test-Windows.zip"
    fixture(owner_fixture, files, owner_test_only=True)
    package(owner_fixture, owner_output, vendor, owner_test=True, deck_input=owner_fixture)
    with zipfile.ZipFile(output) as public_zip, zipfile.ZipFile(owner_output) as z:
        assert set(z.namelist()) == set(public_zip.namelist())
        assert "OWNER-TEST-ONLY.txt" not in z.namelist()
        assert DECK <= set(public_zip.namelist())
        assert public_zip.getinfo("SteamDeck.sh").external_attr >> 16 & 0o111
        assert b"\r" not in public_zip.read("SteamDeck.sh")
        assert json.loads(public_zip.read("vendor/steamdeck-files.json")) == {
            name: hashlib.sha256(data).hexdigest() for name, data in files.items()
        }
        assert "README.txt" in public_zip.namelist() and "README.md" not in public_zip.namelist()
        assert {name for name in public_zip.namelist() if name.startswith(BASE + "video-overlays/")} == {
            BASE + name for name in REVIEWED_OVERLAYS
        }
        for name in REVIEWED_OVERLAYS | IN_GAME_DRAFT_TEXTURES:
            assert public_zip.read(BASE + name) == files[name]
        assert hashlib.sha256(z.read("vendor/BepInEx.zip")).hexdigest() == VENDOR["BepInEx.zip"][1]
    try:
        package(staging, root / "Unexpected-Owner-Test-Windows.zip", vendor, owner_test=True, deck_input=staging)
    except ValueError:
        pass
    else:
        raise RuntimeError("ordinary staging passed as an owner-test package")
    invalid = root / "invalid.zip"
    for suffix, data, extra in [
        ("QA package", files, {"local_qa_only": True}),
        ("owner-only in public pipeline", files, {"owner_test_only": True}),
        ("source font", files | {"fonts/source.otf": b"OTTO"}, {}),
        ("editing data", files | {"nudge_text.tsv": b"header"}, {}),
        ("draft image", files | {"textures/test-draft.png": b"fixture"}, {}),
        ("missing overlay", {k:v for k,v in files.items() if k != "video-overlays/_INTRO.dat"}, {}),
        ("full movie", files | {"videos/_INTRO.mov": b"fixture"}, {}),
        ("unknown overlay", files | {"video-overlays/test.dat": b"fixture"}, {}),
        ("unapproved video", files | {"videos/preview.mov": b"fixture"}, {}),
        ("escape path", files | {"../escape.png": b"fixture"}, {}),
    ]:
        fixture(invalid, data, **extra)
        try:
            package(invalid, root / "unexpected.zip", vendor, deck_input=invalid)
        except ValueError:
            continue
        raise RuntimeError(f"an invalid staging package passed ({suffix})")
    print("Packaging smoke passed; development inputs and local QA archives rejected.")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--input", type=Path)
    p.add_argument("--deck-input", type=Path)
    p.add_argument("--output", type=Path)
    p.add_argument("--self-test", type=Path)
    p.add_argument("--owner-test", action="store_true")
    p.add_argument("--unity-base-libs", type=Path, help="pinned Unity 6000.0.58 library cache for private testing")
    p.add_argument("--fetch-vendor", type=Path, help="build-time download of pinned dependencies")
    p.add_argument("--vendor", type=Path, help="directory containing verified upstream dependencies")
    p.add_argument("--unpack-vendor", type=Path, help="validate approved build-time inputs before use")
    a = p.parse_args()
    if a.fetch_vendor:
        fetch_vendor(a.fetch_vendor)
    elif not a.vendor:
        p.error("specify --vendor with input/output or --self-test")
    elif a.unpack_vendor:
        unpack_vendor(a.unpack_vendor, a.vendor)
    elif a.self_test:
        a.self_test.mkdir(parents=True, exist_ok=True)
        self_test(a.self_test, a.vendor)
    elif a.input and a.output and a.deck_input and a.input.resolve() != a.deck_input.resolve():
        package(a.input, a.output, a.vendor, a.owner_test, a.unity_base_libs, deck_input=a.deck_input)
    else:
        p.error("specify input/output or a directory for --self-test")
