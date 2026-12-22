"""SteamOS desktop installer for the Windows IL2CPP game running under Proton."""
import argparse
import contextlib
import datetime
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile

APP = "1569580"
ROOT = Path(__file__).resolve().parent.parent
MOD = Path("BepInEx/plugins/BluePrinceI18n")
CORE = "BepInEx/core/BepInEx.Unity.IL2CPP.dll"
LOADER = ("BepInEx", "dotnet", "doorstop_config.ini", ".doorstop_version", "winhttp.dll")
EXPECTED = "3616d6a67f5f595973ec4aa7bd7edaf7f799d5bb9926f7146a6dcc7b4abf478f"
OPTIONS = 'WINEDLLOVERRIDES="winhttp.dll=n,b" %command%'
TITLE = "Blue Prince 日本語化MOD（Steam Deck 試験版）"


def sha(file):
    h = hashlib.sha256()
    with file.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def vdf(file):
    if file.is_file() and file.stat().st_size < 8 * 1024 * 1024:
        text = file.read_text(encoding="utf-8-sig", errors="replace")
        for key, val in re.findall(r'(?m)^\s*"([^"\n]+)"\s*"((?:\\.|[^"\\\r\n])*)"', text):
            yield key.casefold(), re.sub(r'\\(["\\])', r'\1', val)


def is_game(path):
    if not path.is_dir() or (path / "MicrosoftGame.config").exists():
        return False
    names = {p.name.casefold() for p in path.iterdir() if p.is_file() and not p.is_symlink()}
    return {"blue prince.exe", "gameassembly.dll"} <= names


def find_games(home, media=Path("/run/media")):
    roots = [home / p for p in (".local/share/Steam", ".steam/steam", ".steam/root",
                               ".var/app/com.valvesoftware.Steam/.local/share/Steam")]
    libraries = set()
    for root in roots:
        libraries.add(root.resolve())
        for v in ("steamapps/libraryfolders.vdf", "config/libraryfolders.vdf"):
            for key, value in vdf(root / v):
                if (key == "path" or key.isdigit()) and value.startswith("/"):
                    libraries.add(Path(value).resolve())
    for parent in (media, media / home.name):
        if parent.is_dir():
            for mount in parent.iterdir():
                libraries.update([mount, mount / "SteamLibrary"])
    games = set()
    for library in libraries:
        try:
            apps = library / "steamapps"
            manifest = apps / ("appmanifest_" + APP + ".acf")
            leaf = "Blue Prince"
            if manifest.exists():
                record = dict(vdf(manifest))
                leaf = record.get("installdir", "")
                if record.get("appid") != APP or not leaf or leaf in (".", "..") or "/" in leaf or "\\" in leaf:
                    continue
            path = apps / "common" / leaf
            if is_game(path):
                games.add(path.resolve())
        except OSError:
            continue
    return sorted(games)


def running(proc=Path("/proc")):
    for d in proc.glob("[0-9]*"):
        try:
            cmd = (d / "cmdline").read_bytes().split(b"\0")[:3]
            comm = (d / "comm").read_bytes().strip()
        except OSError:
            continue
        if any(s.replace(b"\\", b"/").split(b"/")[-1].lower() == b"blue prince.exe" for s in [comm] + cmd):
            return True
    return False


def check_idle():
    if running():
        raise ValueError("Blue Prince を終了してからもう一度実行してください。")


def path_at(root, rel, directory=False):
    # Do not follow nested links, including broken links, or create a second Wine spelling.
    p = root
    rel = Path(rel)
    if rel.is_absolute() or not rel.parts or ".." in rel.parts or "\\" in str(rel):
        raise ValueError(f"無効なパスです。{rel}")
    for i, part in enumerate(rel.parts):
        p = p / part
        if p.is_symlink():
            raise ValueError(f"リンクを含むため中止しました。{p}")
        if p.exists():
            want_dir = directory or i + 1 < len(rel.parts)
            if not (p.is_dir() if want_dir else p.is_file()):
                raise ValueError(f"ファイルの種類が異なります。{p}")
        elif p.parent.is_dir() and any(child.name.casefold() == part.casefold() for child in p.parent.iterdir()):
            raise ValueError(f"大文字と小文字の異なる同名ファイルがあります。{p}")
    return p


def loader_state(game, removing=False):
    roots = [path_at(game, name, name in ("BepInEx", "dotnet", "BluePrinceJP-backups"))
             for name in (*LOADER, "BluePrinceJP-backups")]
    present = [p for p in roots if p.exists()]
    if not present:
        return []
    required = [CORE] if removing else [CORE, "winhttp.dll", "doorstop_config.ini", "dotnet/coreclr.dll"]
    if not all(path_at(game, p).is_file() for p in required):
        raise ValueError("既存のBepInExが不完全か別の構成です。上書きせず中止しました。")
    ini = game / "doorstop_config.ini"
    if ini.is_file():
        text = ini.read_text(encoding="utf-8-sig").replace("\\", "/")
        if not re.search(r"(?im)^\s*target_assembly\s*=\s*(?:\./)?" + re.escape(CORE) + r"\s*$", text):
            raise ValueError("既存の起動設定が標準と異なります。")
        if not removing and re.search(r"(?im)^\s*enabled\s*=\s*(false|0)\s*$", text):
            raise ValueError("既存のdoorstop_config.iniでBepInExが無効になっています。")
    return present


@contextlib.contextmanager
def lock_game(game):
    if not is_game(game) or game == ROOT or ROOT in game.parents or game in ROOT.parents:
        raise ValueError("ゲームフォルダを確認し、配布ZIPはゲームの外に展開してください。")
    fd = os.open(game, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        check_idle()
        yield
    finally:
        os.close(fd)


def install(game):
    with lock_game(game):
        existing = loader_state(game)
        spec = json.loads(path_at(ROOT, "vendor/steamdeck-files.json").read_text(encoding="utf8"))
        if not {"BluePrinceI18n.dll", "translations/runtime.csv", "fonts/baked-release/catalog.json"} <= spec.keys():
            raise ValueError("配布データの一覧が不完全です。")
        plan = []
        for name, expected in spec.items():
            path_at(ROOT / MOD, name)
            source = path_at(ROOT, "vendor/SteamDeck/BluePrinceI18n.dll" if name == "BluePrinceI18n.dll" else MOD / name)
            target = path_at(game, MOD / name)
            if not source.is_file() or sha(source) != expected:
                raise ValueError(f"配布ファイルが不足または破損しています。ZIPを展開し直してください。\n{name}")
            if not target.is_file() or sha(target) != expected:
                plan.append((source, target, expected))
        print(f"更新対象 {len(plan)} / {len(spec)} ファイル", flush=True)
        if not plan and existing:
            return 0, len(spec)
        work = Path(tempfile.mkdtemp(prefix=".BluePrince-JP-", dir=game))
        undo = []
        preserve = False
        try:
            if not existing:
                vendor = path_at(ROOT, "vendor/BepInEx.zip")
                if sha(vendor) != EXPECTED:
                    raise ValueError("同梱のSteam版BepInExを照合できません。")
                with zipfile.ZipFile(vendor) as z:
                    z.extractall(work / "loader")
                for name in LOADER:
                    if not (work / "loader" / name).exists():
                        raise ValueError(f"同梱ファイルが不足しています。{name}")
            for i, (source, _, expected) in enumerate(plan):
                tmp = work / f"file-{i}"
                shutil.copyfile(source, tmp)
                if sha(tmp) != expected:
                    raise OSError(f"コピーに失敗しました。{source.name}")
            check_idle()
            if not existing:
                for name in LOADER:
                    dst = game / name
                    if os.path.lexists(dst):
                        raise ValueError(f"導入中に既存ファイルが見つかりました。{name}")
                    (work / "loader" / name).rename(dst)
                    undo.append((dst, None))
            for i, (_, dst, _) in enumerate(plan):
                dst.parent.mkdir(parents=True, exist_ok=True)
                prev = None
                if dst.exists():
                    prev = work / f"old-{i}"
                    dst.rename(prev)
                undo.append((dst, prev))
                (work / f"file-{i}").rename(dst)
            if not loader_state(game) or any(sha(dst) != h for _, dst, h in plan):
                raise OSError("書き込み後の照合に失敗しました。")
        except BaseException:
            try:
                for dst, prev in reversed(undo):
                    if prev:
                        prev.replace(dst)
                    elif dst.is_dir():
                        dst.rename(work / "loader" / dst.name)
                    else:
                        dst.unlink(missing_ok=True)
            except OSError as error:
                preserve = True
                raise OSError(f"復旧用ファイルを保管しました。{work}") from error
            raise
        finally:
            if not preserve:
                shutil.rmtree(work)
        return len(plan), len(spec) - len(plan)


def uninstall(game, confirm):
    with lock_game(game):
        items = loader_state(game, removing=True)
        if not items:
            return "取り外すMODは見つかりませんでした。"
        dest = game.parent / datetime.datetime.now().strftime("BluePrince-Mods-%Y%m%d-%H%M%S-%f")
        confirm(f"{game}\n\nBepInEx、設定、他のMODもすべて取り外し、次の場所に移動します。\n{dest}\n続行しますか？")
        check_idle()
        dest.mkdir(mode=0o700)
        moved = []
        try:
            for item in items:
                item.rename(dest / item.name)
                moved.append(item)
        except BaseException:
            for item in reversed(moved):
                (dest / item.name).rename(item)
            dest.rmdir()
            raise
        return f"取り外しました。退避先\n{dest}\nSteam の起動オプションに追加した winhttp の指定も外してください。"


class Dialog:
    def __init__(self, terminal):
        self.ui = None
        if not terminal and (os.environ.get("DISPLAY") or os.environ.get("WAYLAND_DISPLAY")):
            self.ui = shutil.which("kdialog") or shutil.which("zenity")
        self.kde = self.ui and self.ui.endswith("kdialog")

    def run(self, *args):
        result = subprocess.run([self.ui, "--title", TITLE, *args], stdout=subprocess.PIPE, text=True)
        if result.returncode:
            raise SystemExit(0 if result.returncode == 1 else 1)
        return result.stdout.rstrip("\n")

    def message(self, text, error=False):
        print(text, file=sys.stderr if error else sys.stdout, flush=True)
        if self.kde:
            self.run("--error" if error else "--msgbox", text)
        elif self.ui:
            self.run("--error" if error else "--info", "--no-markup", "--text", text)

    def choose(self, prompt, choices):
        if self.kde:
            return self.run("--menu", prompt, *[v for pair in choices for v in pair])
        if self.ui:
            return self.run("--list", "--text", prompt, "--column", "ID", "--column", "操作",
                            "--hide-column", "1", "--print-column", "1", "--width=620",
                            *[v for pair in choices for v in pair])
        print(prompt)
        for i, (_, label) in enumerate(choices, 1):
            print(i, label)
        option = input("番号を入力（空欄で中止） > ").strip()
        if not option.isdigit() or not 1 <= int(option) <= len(choices):
            raise SystemExit(0)
        return choices[int(option)-1][0]

    def confirm(self, msg):
        if self.kde:
            self.run("--warningyesno", msg)
        elif self.ui:
            self.run("--question", "--default-cancel", "--no-markup", "--text", msg)
        elif input(msg + " [y/N] ").strip().lower() != "y":
            raise SystemExit(0)

    def game(self):
        games = find_games(Path.home())
        if len(games) == 1:
            return games[0]
        if games:
            choice = self.choose("Blue Prince の場所を選択", [(str(i), str(g)) for i, g in enumerate(games)] + [("manual","別のフォルダ")])
            if choice != "manual":
                return games[int(choice)]
        prompt = "Steamの「管理 → ローカルファイルを閲覧」で開くフォルダを選択"
        if self.kde:
            path = self.run("--getexistingdirectory", str(Path.home()))
        elif self.ui:
            path = self.run("--file-selection", "--directory")
        else:
            path = input(prompt + "\n> ").strip()
        if not path:
            raise SystemExit(0)
        return Path(path).expanduser().resolve()

    def show_options(self):
        prompt = ("Steam → Blue Prince → プロパティ → 一般 → 起動オプション\n"
                  "下の1行をコピーして貼り付けてください。設定済みなら追加不要です。\n"
                  "他の指定がある場合は消さず、%command% を重複させないでください。")
        print(prompt, OPTIONS, sep="\n", flush=True)
        if self.kde:
            self.run("--inputbox", prompt, OPTIONS)
        elif self.ui:
            self.run("--entry", "--no-markup", "--text", prompt, "--entry-text", OPTIONS)


def main():
    p = argparse.ArgumentParser(description=TITLE)
    p.add_argument("action", choices=("install","uninstall","log","options"), nargs="?")
    p.add_argument("--game", type=Path)
    p.add_argument("--terminal", action="store_true")
    args = p.parse_args()
    ui = Dialog(args.terminal)
    try:
        action = args.action or ui.choose("操作を選択してください。", [
            ("install", "インストール・更新"), ("options", "起動オプションを表示"),
            ("log", "ログの場所を確認"), ("uninstall", "BepInEx・全MODを取り外す")])
        if action == "options":
            ui.show_options()
            return
        game = args.game.expanduser().resolve() if args.game else ui.game()
        if not is_game(game):
            raise ValueError(f"Steam版の BLUE PRINCE.exe と GameAssembly.dll が見つかりません。\n{game}")
        if action == "log":
            file = path_at(game, "BepInEx/LogOutput.log")
            if not file.exists():
                ui.message(f"ログが見つかりません。起動オプションを確認し、ゲームを一度起動してください。\n{file}")
            elif ui.ui and shutil.which("xdg-open"):
                ui.message(f"次回起動前に LogOutput.log をコピーしてください。\n{file}\nフォルダを開きます。")
                subprocess.run(["xdg-open", str(file.parent)], check=True)
            else:
                ui.message(str(file))
        elif action == "uninstall":
            ui.message(uninstall(game, ui.confirm))
        elif action == "install":
            ui.confirm(f"導入・更新しますか？\n{game}\n\nゲームを終了してください。\n完了画面が出るまでお待ちください。")
            changed, same = install(game)
            ui.message(f"導入完了　日本語MODの更新 {changed} 件・変更なし {same} 件\n"
                       "次の画面で起動オプションをご確認ください。\nゲーム起動後、LANGUAGE で日本語を選択します。")
            ui.show_options()
    except (OSError, ValueError, KeyError, zipfile.BadZipFile, subprocess.SubprocessError, EOFError) as e:
        ui.message(f"処理を中止しました。\n{e}", True)
        raise SystemExit(1)


if __name__ == "__main__":
    main()
