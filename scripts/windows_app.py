#!/usr/bin/env python3
"""Makes the one file that installs Corsair on Windows, and its updates.

    windows_app.py version                      the version of the current commit
    windows_app.py build <public key> <folder>  on Windows: the app and its launcher
    windows_app.py pack <folder> <new folder>   with the secret key in REALM_UPDATE_KEY
    windows_app.py test <packed folder>         on Windows: installs, updates, and removes it

`pack` writes what a server gives at /windows/. The keys are made and used by
packages/realm_installed_app. `test` is for computers that nobody plays on, and
stops if Corsair is installed.
"""

from __future__ import annotations

import functools
import http.server
import os
import pathlib
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time

ROOT = pathlib.Path(__file__).resolve().parent.parent
APP = ROOT / "apps/corsair"
RELEASE_TOOL = ROOT / "packages/realm_installed_app/bin/release.dart"


def run(*command: object, cwd: pathlib.Path = ROOT, env: dict[str, str] | None = None) -> str:
    # `which` also finds flutter.bat.
    program = shutil.which(str(command[0])) or str(command[0])
    done = subprocess.run(
        [program, *map(str, command[1:])], cwd=cwd, env=env, stdout=subprocess.PIPE, text=True, check=False
    )
    if done.returncode:
        # Without the arguments, in case one of them is a secret.
        sys.exit(f"{done.stdout}\n{command[0]} failed with {done.returncode}.")
    return done.stdout.strip()


def version() -> str:
    """Higher for each commit on develop. See UpdateList.isVersion."""
    env = {**os.environ, "TZ": "UTC"}
    return run(
        "git", "show", "--no-patch", "--abbrev=12", "--date=format-local:%Y%m%d%H%M%S", "--format=%cd-%h", "HEAD", env=env
    )


def build(public_key: str, out: pathlib.Path) -> None:
    if not re.fullmatch(r"[0-9a-f]{64}", public_key):
        sys.exit("This is no public key.")
    run("flutter", "build", "windows", "--no-pub", "--release", f"--dart-define=CORSAIR_UPDATE_KEY={public_key}", cwd=APP)
    shutil.copytree(APP / "build/windows/x64/runner/Release", out / "app")
    for library in ("msvcp140.dll", "vcruntime140.dll", "vcruntime140_1.dll"):
        if not (out / "app" / library).exists():
            sys.exit(f"{library} is missing. Many computers do not have it.")
    with tempfile.TemporaryDirectory() as work:
        run("cmake", "-S", APP / "windows/launcher", "-B", work, "-A", "x64")
        run("cmake", "--build", work, "--config", "Release")
        shutil.copy(pathlib.Path(work) / "Release/corsair_launcher.exe", out / "launcher.exe")


def pack(source: pathlib.Path, out: pathlib.Path) -> None:
    with tempfile.TemporaryDirectory() as work:
        app = shutil.make_archive(f"{work}/app", "zip", source / "app")
        print(run("dart", "run", RELEASE_TOOL, "pack", source / "app", source / "launcher.exe", app, "corsair", version(), out))


class _Server(http.server.SimpleHTTPRequestHandler):
    """Gives the updates, and has no game."""

    asked: list[str] = []

    def do_GET(self) -> None:
        self.asked.append(self.path)
        if self.path.startswith("/windows/"):
            self.path = self.path.removeprefix("/windows")
            super().do_GET()
        else:
            self.send_error(503)

    def log_message(self, *_: object) -> None:
        pass


class _Windows:
    """What is on the screen."""

    def __init__(self) -> None:
        import ctypes
        from ctypes import wintypes

        self.ctypes, self.types = ctypes, wintypes
        self.user, self.kernel = ctypes.WinDLL("user32"), ctypes.WinDLL("kernel32")
        self.kernel.OpenProcess.restype = wintypes.HANDLE
        self.kernel.CloseHandle.argtypes = [wintypes.HANDLE]
        self.kernel.QueryFullProcessImageNameW.argtypes = [
            wintypes.HANDLE, wintypes.DWORD, wintypes.LPWSTR, ctypes.POINTER(wintypes.DWORD)
        ]
        self.user.PostMessageW.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]

    def all(self) -> list[tuple[int, str, pathlib.Path]]:
        """The window, its kind, and its program, for each that is called Corsair."""
        found = []

        @self.ctypes.WINFUNCTYPE(self.types.BOOL, self.types.HWND, self.types.LPARAM)
        def visit(window: int, _: int) -> bool:
            text = self.ctypes.create_unicode_buffer(1000)
            self.user.GetWindowTextW(self.types.HWND(window), text, 1000)
            if text.value == "Corsair" and self.user.IsWindowVisible(self.types.HWND(window)):
                self.user.GetClassNameW(self.types.HWND(window), text, 1000)
                kind = text.value
                process = self.types.DWORD()
                self.user.GetWindowThreadProcessId(self.types.HWND(window), self.ctypes.byref(process))
                handle = self.kernel.OpenProcess(0x1000, False, process)
                size = self.types.DWORD(1000)
                self.kernel.QueryFullProcessImageNameW(handle, 0, text, self.ctypes.byref(size))
                self.kernel.CloseHandle(handle)
                found.append((window, kind, pathlib.Path(text.value)))
            return True

        self.user.EnumWindows(visit, 0)
        return found

    def post(self, window: int, message: int, value: int = 0) -> None:
        self.user.PostMessageW(window, message, value, 0)


def wait(what: str, is_done, seconds: int = 60):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if result := is_done():
            print(f"{what}: yes", flush=True)
            return result
        time.sleep(0.2)
    sys.exit(f"{what}: no, after {seconds} seconds")


def test(packed: pathlib.Path) -> None:
    root = pathlib.Path(os.environ["LOCALAPPDATA"]) / "Realm/corsair-app"
    if root.exists():
        sys.exit(f"Corsair is installed in {root}. This test would remove it.")
    screen = _Windows()
    versions, new = root / "versions", version()
    launcher = root / "Corsair.exe"

    server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(_Server, directory=packed))
    threading.Thread(target=server.serve_forever, daemon=True).start()
    address = f"http://127.0.0.1:{server.server_port}"

    def start(program: pathlib.Path, *arguments: str) -> subprocess.Popen:
        return subprocess.Popen([program, *arguments])

    def shows(name: str) -> None:
        def is_there() -> bool:
            for window, kind, program in screen.all():
                if kind == "#32770":
                    screen.post(window, 0x10)
                    sys.exit("The launcher shows a message instead.")
                if program == versions / name / "corsair.exe":
                    return True
            return False

        wait(f"{name} shows its window", is_there)
        wait(f"{name} says that it works", (versions / name / "started.txt").exists)

    def close() -> None:
        for window, _, _ in screen.all():
            screen.post(window, 0x10)
        wait("It is closed", lambda: not screen.all())
        time.sleep(2)  # The process ends a moment after its window.

    with tempfile.TemporaryDirectory() as downloads:
        # As the server gives it, and as a browser saves it.
        file = pathlib.Path(downloads) / "Corsair (1).exe"
        shutil.copy(packed / "Corsair.exe", file)
        with file.open("ab") as end:
            end.write(f"server={address}\n".encode())
        first = start(file)
        shows(new)
        wait("The file has nothing left to do", lambda: first.poll() == 0)
    assert launcher.stat().st_size < 5_000_000, "The launcher still has the app in it."
    wait("The app asks its server", lambda: any(path.startswith("/api/") for path in _Server.asked))
    close()

    # The same version again, as an update of an older one.
    old = "1-old"
    (versions / new).rename(versions / old)
    start(launcher)
    shows(old)
    wait("The update is there", (versions / new / "corsair.exe").exists)
    assert not (versions / new / "started.txt").exists()
    got = {str(path.relative_to(versions / new)): path.read_bytes() for path in (versions / new).rglob("*") if path.is_file()}
    had = {str(path.relative_to(versions / old)): path.read_bytes() for path in (versions / old).rglob("*") if path.is_file()}
    for name in ("started.txt", "tries.txt"):  # Those of the launcher.
        had.pop(name, None)
    assert got == had, "The update is another app."
    close()
    start(launcher)
    shows(new)
    close()

    # An update that ends before it shows anything.
    whole = (versions / new / "corsair.exe").read_bytes()
    shutil.copy(pathlib.Path(os.environ["SYSTEMROOT"]) / "System32/whoami.exe", versions / new / "corsair.exe")
    (versions / new / "started.txt").unlink()
    start(launcher)
    shows(old)
    close()
    assert not (versions / new / "started.txt").exists()
    (versions / new / "corsair.exe").write_bytes(whole)

    start(launcher, "--uninstall")
    question = wait("It asks before it removes anything", lambda: [w for w, kind, _ in screen.all() if kind == "#32770"])
    screen.post(question[0], 0x111, 6)  # Yes.
    wait("It is gone", lambda: not root.exists())
    print("WINDOWS_APP_OK")


def main() -> None:
    match sys.argv[1:]:
        case ["version"]:
            print(version())
        case ["build", public_key, out]:
            build(public_key, pathlib.Path(out).resolve())
        case ["pack", source, out]:
            pack(pathlib.Path(source).resolve(), pathlib.Path(out).resolve())
        case ["test", packed]:
            test(pathlib.Path(packed).resolve())
        case _:
            sys.exit(__doc__)


if __name__ == "__main__":
    main()
