"""Run on Linux with the packaged ZIP. Does not read a real Steam library."""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from unittest.mock import patch
import zipfile


def game(path):
    path.mkdir(parents=True)
    for n in ("BLUE PRINCE.exe", "GameAssembly.dll"):
        (path / n).write_bytes(b"simulation")
    return path


def run(package, previous=None):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        src = root / "試験 ZIP"
        with zipfile.ZipFile(package) as z:
            assert z.getinfo('SteamDeck.sh').external_attr >> 16 & 0o111
            z.extractall(src)
        spec = importlib.util.spec_from_file_location("deck", src / "vendor/steamdeck.py")
        deck = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(deck)
        expected = json.loads((src/"vendor/steamdeck-files.json").read_text())
        dll = "BluePrinceI18n.dll"
        assert deck.sha(src / "vendor/SteamDeck" / dll) == expected[dll]
        assert deck.sha(src / deck.MOD / dll) != expected[dll]
        home = root / "home/deck"
        steam = home / ".local/share/Steam"
        apps = steam / "steamapps"
        internal = game(apps / "common/Blue Prince")
        (home/".steam").mkdir()
        (home/".steam/steam").symlink_to(steam)
        media = root / "run/media"
        sd = media / "deck/SD 日本語/SteamLibrary"
        external = game(sd / "steamapps/common/Blue Prince")
        key = apps / "appmanifest_1569580.acf"
        key.write_text('"appid" "999"\n"installdir" "Blue Prince"')
        assert deck.find_games(home,media)==[external]
        key.write_text('"appid" "1569580"\n"installdir" "../outside"')
        assert deck.find_games(home,media)==[external]
        key.write_text('"appid" "1569580"\n"installdir" "Blue Prince"')
        assert deck.find_games(home,media)==sorted([internal, external])
        third = game(root/"他のSSD/Steam/steamapps/common/BP")
        (third.parents[1]/key.name).write_text('"appid" "1569580"\n"installdir" "BP"')
        (apps / "libraryfolders.vdf").write_text(f'"libraryfolders"\n{{\n"0"\n{{\n"path" "{third.parents[2]}"\n}}\n}}')
        assert deck.find_games(home,media)==sorted([internal,external,third])
        print("PASS internal, microSD, custom library, multiple installs, symlink alias and rejected manifests")
        (apps / "libraryfolders.vdf").unlink()
        def invoke(action, answer="", success=True, manual=True):
            cmd = ["sh",str(src/"SteamDeck.sh"),"--terminal",action]
            if manual:
                cmd += ["--game", str(internal)]
            env = dict(os.environ, HOME=str(home))
            r = subprocess.run(cmd,input=answer,text=True,capture_output=True,env=env,cwd=root)
            assert (r.returncode == 0) == success, (r.returncode,r.stdout,r.stderr)
            return r.stdout+r.stderr
        assert deck.OPTIONS in invoke("options")
        invoke("install","n\n")
        assert not (internal/"BepInEx").exists()
        assert deck.OPTIONS in invoke("install","y\n",manual=False)
        dest = internal/deck.MOD
        def check():
            for k,h in expected.items():
                assert deck.sha(dest/k)==h, k
        check()
        with zipfile.ZipFile(src/"vendor/BepInEx.zip") as loader:
            entries = [n for n in loader.namelist() if not n.endswith("/") and n!="changelog.txt"]
            for n in entries:
                assert loader.read(n)==(internal/n).read_bytes(),n
        print("PASS new install, launcher from another cwd,", len(expected),"mod and",len(entries),"loader files")
        keep = internal/"BepInEx/plugins/other.dll"
        keep.write_bytes(b"other mod")
        user = dest/"user.txt"
        user.write_bytes(b"user")
        cfg=internal/"doorstop_config.ini"
        cfg.write_bytes(cfg.read_bytes()+b"\n# custom\n")
        stamp=lambda p:(p.stat().st_ino,p.stat().st_mtime_ns)
        saved={p:stamp(p) for p in [keep,user,cfg,internal/"winhttp.dll"]}
        if previous:
            with zipfile.ZipFile(previous) as v:
                for n in v.namelist():
                    if n.startswith(deck.MOD.as_posix()+"/") and not n.endswith("/"):
                        v.extract(n,internal)
            before={name:stamp(dest/name) for name in expected}
            changed={n for n,h in expected.items() if deck.sha(dest/n)!=h}
            assert changed
            assert deck.install(internal)==(len(changed),len(expected)-len(changed))
            assert all(before[n]==stamp(dest/n) for n in expected if n not in changed)
            check()
            print('PASS actual previous release upgrade, files changed',len(changed))
        one=dest/"translations/runtime.csv"
        two=dest/"BluePrinceI18n.dll"
        one.write_bytes(b"old")
        two.unlink()
        assert deck.install(internal)==(2,len(expected)-2)
        check()
        before={n:stamp(dest/n) for n in expected}
        assert deck.install(internal)==(0,len(expected))
        assert before=={n:stamp(dest/n) for n in expected}
        assert saved=={p:stamp(p) for p in saved}
        print("PASS differential repair, no-op, configuration and other mods")
        log=internal/"BepInEx/LogOutput.log"
        log.write_text("test")
        assert str(log) in invoke("log")
        print("PASS log discovery")
        one.write_bytes(b"before")
        two.write_bytes(b"before")
        rename=Path.rename
        def fail(self,to):
            if self.name=="file-1":
                raise OSError("simulated disk failure")
            return rename(self,to)
        with patch.object(Path,"rename",fail):
            try: deck.install(internal)
            except OSError as e: assert "simulated" in str(e)
            else: raise AssertionError("rollback")
        assert one.read_bytes()==two.read_bytes()==b"before"
        assert not list(internal.glob(".BluePrince-JP-*"))
        print('PASS rollback midway through update')
        one.unlink()
        one.symlink_to(keep)
        invoke("install","y\n",False)
        assert keep.read_bytes()==b"other mod"
        one.unlink()
        original=src/deck.MOD/"translations/runtime.csv"
        original.write_bytes(b"tampered")
        invoke("install","y\n",False)
        assert not one.exists()
        (third/"winhttp.dll").write_bytes(b"unrelated")
        try: deck.install(third)
        except ValueError: pass
        else: raise AssertionError("partial loader")
        assert (third/"winhttp.dll").read_bytes()==b"unrelated"
        assert not (third/"BepInEx").exists()
        (external/"bepinex").mkdir()
        try: deck.install(external)
        except ValueError: pass
        else: raise AssertionError("case conflict")
        fakeproc=root/"mockproc/1"
        fakeproc.mkdir(parents=True)
        (fakeproc/"cmdline").write_bytes(b"wine64\0Z:\\games\\BLUE PRINCE.exe\0")
        (fakeproc/"comm").write_bytes(b"wine64")
        assert deck.running(fakeproc.parent)
        with patch.object(deck,'running',return_value=True):
            try: deck.uninstall(internal,lambda msg:None)
            except ValueError: pass
            else: raise AssertionError("running game")
        print('PASS corrupt source, link, incomplete loader, case and running process guards')
        invoke("uninstall","n\n")
        assert keep.exists()
        invoke("uninstall","y\n")
        backup,=internal.parent.glob("BluePrince-Mods-*")
        assert (backup/keep.relative_to(internal)).read_bytes()==b"other mod"
        assert (backup/user.relative_to(internal)).read_bytes()==b"user"
        assert set(x.name for x in internal.iterdir())=={"GameAssembly.dll","BLUE PRINCE.exe"}
        assert "見つかりません" in invoke("uninstall")
        print("PASS uninstall cancellation, backup of all mods, game preserved, repeat removal")


if __name__=="__main__":
    run(*sys.argv[1:])
