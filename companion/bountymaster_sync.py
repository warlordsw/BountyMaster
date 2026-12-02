#!/usr/bin/env python3
"""
Bounty Master - Open-Source Live Sync Companion (MIT License)
=============================================================
100% Blizzard ToS-compliant:
  - NEVER reads WoW process memory or injects DLLs.
  - NEVER automates gameplay or sends inputs to WoW.
  - ONLY watches & updates SavedVariables\\BountyMaster.lua (same model as Raider.IO / TSM)
    and displays a transparent desktop overlay when a bounty is placed on your head.

Usage:
  python bountymaster_sync.py                 # Launch with Status Window + System Tray
  python bountymaster_sync.py --minimized     # Start directly in System Tray
  python bountymaster_sync.py --once          # Run one headless sync cycle and exit
  python bountymaster_sync.py --test-overlay  # Preview the 'WANTED' desktop overlay
"""

import argparse
import base64
import ctypes
import hashlib
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import webbrowser
import zipfile

VERSION = "1.5.4"
GITHUB_REPO = "warlordsw/BountyMaster"
GITHUB_LATEST_API = f"https://api.github.com/repos/{GITHUB_REPO}/releases/latest"
GITHUB_LATEST_WEB = f"https://github.com/{GITHUB_REPO}/releases/latest"
UPDATE_CHECK_INTERVAL_SEC = 900
# Global Sync Write API (Cloudflare Workers — ONLY called on actual POST/TAKE_JOB/FULFILL/PAID/WITHDRAW writes!)
DEFAULT_API_URL = os.environ.get("BM_API_URL", "https://bountymaster-api.bountymaster-wow.workers.dev").strip()
# Global Public Static CDN (Cloudflare R2 — zero Worker cost for 1,000-10,000+ players reading board.json & proofs!)
DEFAULT_CDN_URL = os.environ.get("BM_CDN_URL", "https://pub-d60a04bbd82d471493c5757809824098.r2.dev").strip()
POLL_INTERVAL_SEC = 25
IDLE_POLL_INTERVAL_SEC = 180

_cdn_board_etag = ""
_cdn_board_cache = None
_cdn_proof_paths = {}  # [contractKey] = "proofs/xxx.jpg"


# ---------------------------------------------------------------------------
# GitHub Releases Auto-Updater (1-Click Exe + WoW AddOn Updater w/ SHA256)
# ---------------------------------------------------------------------------
def parse_semver(ver: str):
    cleaned = re.sub(r"^[^0-9]*", "", str(ver or "").strip())
    parts = []
    for tok in re.split(r"[.\-+]", cleaned):
        m = re.match(r"^(\d+)", tok)
        if m:
            parts.append(int(m.group(1)))
        else:
            break
    while len(parts) < 3:
        parts.append(0)
    return tuple(parts[:4])


def is_newer_version(latest_tag: str, current_ver: str = VERSION) -> bool:
    return parse_semver(latest_tag) > parse_semver(current_ver)


def download_url_bytes(url: str, timeout: int = 45, progress_cb=None) -> bytes:
    req = urllib.request.Request(
        url,
        headers={"User-Agent": f"BountyMaster-Companion/{VERSION}"},
        method="GET",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        total = int(resp.headers.get("Content-Length") or 0)
        chunks = []
        done = 0
        while True:
            buf = resp.read(65536)
            if not buf:
                break
            chunks.append(buf)
            done += len(buf)
            if progress_cb and total > 0:
                try:
                    progress_cb(min(100, int(done * 100 / total)))
                except Exception:
                    pass
        return b"".join(chunks)


def check_latest_github_release():
    """Check GitHub Releases for a newer version (API first, redirect fallback if rate-limited)."""
    headers = {
        "User-Agent": f"BountyMaster-Companion/{VERSION}",
        "Accept": "application/vnd.github+json",
    }
    try:
        req = urllib.request.Request(GITHUB_LATEST_API, headers=headers, method="GET")
        with urllib.request.urlopen(req, timeout=10) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        tag = str(data.get("tag_name") or "").strip()
        if tag:
            assets = {}
            for a in (data.get("assets") or []):
                name = str(a.get("name") or "")
                dl = str(a.get("browser_download_url") or "")
                if name and dl:
                    assets[name] = dl
            base_dl = f"https://github.com/{GITHUB_REPO}/releases/download/{tag}"
            return {
                "tag": tag,
                "version": tag.lstrip("vV"),
                "html_url": str(data.get("html_url") or f"https://github.com/{GITHUB_REPO}/releases/tag/{tag}"),
                "exe_url": assets.get("BountyMaster-Companion.exe") or f"{base_dl}/BountyMaster-Companion.exe",
                "addon_url": assets.get("BountyMaster-Addon.zip") or f"{base_dl}/BountyMaster-Addon.zip",
                "sha_url": assets.get("SHA256SUMS.txt") or f"{base_dl}/SHA256SUMS.txt",
            }
    except Exception:
        pass

    # Rate-limit-free fallback: follow /releases/latest redirect to /releases/tag/vX.Y.Z
    try:
        req = urllib.request.Request(
            GITHUB_LATEST_WEB,
            headers={"User-Agent": f"BountyMaster-Companion/{VERSION}"},
            method="GET",
        )
        with urllib.request.urlopen(req, timeout=10) as resp:
            final_url = resp.geturl()
        m = re.search(r"/releases/tag/([^/?#]+)", final_url)
        if m:
            tag = m.group(1)
            base_dl = f"https://github.com/{GITHUB_REPO}/releases/download/{tag}"
            return {
                "tag": tag,
                "version": tag.lstrip("vV"),
                "html_url": final_url,
                "exe_url": f"{base_dl}/BountyMaster-Companion.exe",
                "addon_url": f"{base_dl}/BountyMaster-Addon.zip",
                "sha_url": f"{base_dl}/SHA256SUMS.txt",
            }
    except Exception:
        pass
    return None


def parse_sha256sums(text: str) -> dict:
    sums = {}
    for line in (text or "").splitlines():
        m = re.match(r"^\s*([0-9a-fA-F]{64})\s+\*?(.+?)\s*$", line)
        if m:
            sums[os.path.basename(m.group(2).strip()).lower()] = m.group(1).lower()
    return sums


def verify_sha256_bytes(data: bytes, expected_hex: str) -> bool:
    if not expected_hex:
        return True
    actual = hashlib.sha256(data).hexdigest().lower()
    return actual == expected_hex.lower()


def get_installed_addon_version(wow_root: str) -> str:
    """Read ## Version: X.Y.Z from <wow_root>\\Interface\\AddOns\\BountyMaster\\BountyMaster.toc (empty if not installed)."""
    toc_path = os.path.join(wow_root, "Interface", "AddOns", "BountyMaster", "BountyMaster.toc")
    if not os.path.isfile(toc_path):
        return ""
    try:
        with open(toc_path, "r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                m = re.match(r"^\s*##\s*Version:\s*([^\r\n]+)", line, re.IGNORECASE)
                if m:
                    return m.group(1).strip()
    except OSError:
        pass
    return "0.0.0"


def _is_valid_wow_forever_root(root: str) -> bool:
    if not root or not os.path.isdir(root):
        return False
    base = os.path.basename(os.path.normpath(root)).lower()
    if base == "_forever_":
        return True
    for marker in ("Interface", "WTF", "Wow.exe", "WowClassic.exe", "WowForever.exe"):
        if os.path.exists(os.path.join(root, marker)):
            return True
    return False


def install_addon_zip_bytes(zip_bytes: bytes, custom_dir: str = "") -> int:
    """Safely extract BountyMaster-Addon.zip into discovered WoW: Forever AddOns folders (creating Interface\\AddOns if needed and preserving CompanionData.lua)."""
    roots = discover_wow_forever_roots(custom_dir)
    if not roots:
        return 0
    updated_count = 0
    with zipfile.ZipFile(io.BytesIO(zip_bytes), "r") as zf:
        members = zf.infolist()
        for root in roots:
            if not _is_valid_wow_forever_root(root):
                continue
            addons_dir = os.path.join(root, "Interface", "AddOns")
            try:
                os.makedirs(addons_dir, exist_ok=True)
            except OSError:
                continue
            target_root = os.path.abspath(addons_dir)
            wrote_any = False
            for info in members:
                if info.is_dir():
                    continue
                rel = info.filename.replace("\\", "/").lstrip("/")
                if ".." in rel.split("/") or not rel.lower().startswith("bountymaster/"):
                    continue
                if rel.lower() == "bountymaster/core/companiondata.lua":
                    dest_check = os.path.join(target_root, *rel.split("/"))
                    if os.path.isfile(dest_check):
                        continue
                dest = os.path.abspath(os.path.join(target_root, *rel.split("/")))
                if not dest.startswith(target_root + os.sep):
                    continue
                os.makedirs(os.path.dirname(dest), exist_ok=True)
                with zf.open(info, "r") as src, open(dest, "wb") as dst:
                    shutil.copyfileobj(src, dst)
                wrote_any = True
            if wrote_any:
                updated_count += 1
    return updated_count


def ensure_addon_installed(custom_dir: str = "", status_cb=None):
    """Auto-install (or upgrade on frozen .exe) the BountyMaster WoW AddOn if missing/outdated."""
    roots = [r for r in discover_wow_forever_roots(custom_dir) if _is_valid_wow_forever_root(r)]
    if not roots:
        return 0, "no_wow"
    is_frozen = bool(getattr(sys, "frozen", False))
    needs_install = False
    for r in roots:
        ver = get_installed_addon_version(r)
        if not ver:
            needs_install = True
            break
        if is_frozen and parse_semver(ver) < parse_semver(VERSION):
            needs_install = True
            break
    if not needs_install:
        return 0, "up_to_date"

    if status_cb:
        status_cb("Installing BountyMaster WoW AddOn automatically...")

    # Try matching release tag v<VERSION> first; fall back to latest GitHub release
    tag_dl = f"https://github.com/{GITHUB_REPO}/releases/download/v{VERSION}"
    candidates = [
        (f"{tag_dl}/BountyMaster-Addon.zip", f"{tag_dl}/SHA256SUMS.txt"),
    ]
    rel = check_latest_github_release()
    if rel and rel.get("addon_url"):
        pair = (rel["addon_url"], rel.get("sha_url") or "")
        if pair not in candidates:
            candidates.append(pair)

    for zip_url, sha_url in candidates:
        try:
            sums = {}
            if sha_url:
                try:
                    sums = parse_sha256sums(download_url_bytes(sha_url, timeout=12).decode("utf-8", errors="ignore"))
                except Exception:
                    sums = {}
            zip_bytes = download_url_bytes(zip_url, timeout=45)
            exp_zip = sums.get("bountymaster-addon.zip")
            if exp_zip and not verify_sha256_bytes(zip_bytes, exp_zip):
                continue
            count = install_addon_zip_bytes(zip_bytes, custom_dir)
            if count > 0:
                return count, "installed"
        except Exception:
            continue
    return 0, "failed"


def launch_windows_self_update(new_exe_path: str) -> bool:
    """Spawn a hidden self-deleting PowerShell updater that waits for all PyInstaller processes to exit, swaps the .exe, and relaunches."""
    if os.name != "nt" or not getattr(sys, "frozen", False):
        return False
    local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    install_dir = os.path.abspath(os.path.join(local_app, "BountyMaster"))
    os.makedirs(install_dir, exist_ok=True)
    installed_exe = os.path.abspath(os.path.join(install_dir, "BountyMaster-Companion.exe"))
    current_exe = os.path.abspath(sys.executable)
    new_exe_abs = os.path.abspath(new_exe_path)
    pid = os.getpid()

    def _psq(s: str) -> str:
        return s.replace("'", "''")

    same_path = os.path.normcase(current_exe) == os.path.normcase(installed_exe)
    extra_block = "" if same_path else (
        f"$curExe = '{_psq(current_exe)}'\n"
        "for ($j = 0; $j -lt 10; $j++) {\n"
        "  try { Copy-Item -LiteralPath $newExe -Destination $curExe -Force -ErrorAction Stop; break }\n"
        "  catch { Start-Sleep -Milliseconds 400 }\n"
        "}\n"
    )
    ps1_path = os.path.join(tempfile.gettempdir(), f"bm_self_update_{pid}.ps1")
    ps_script = (
        "$ErrorActionPreference = 'SilentlyContinue'\n"
        f"$newExe = '{_psq(new_exe_abs)}'\n"
        f"$instExe = '{_psq(installed_exe)}'\n"
        f"$instDir = '{_psq(install_dir)}'\n"
        "# Wait for PyInstaller child + bootloader parent processes to exit cleanly\n"
        "for ($i = 0; $i -lt 35; $i++) {\n"
        "  $procs = Get-Process -Name 'BountyMaster-Companion' -ErrorAction SilentlyContinue\n"
        "  if (-not $procs) { break }\n"
        "  Start-Sleep -Milliseconds 400\n"
        "}\n"
        "Start-Sleep -Milliseconds 500\n"
        "# Retry copy until bootloader releases the executable file lock\n"
        "for ($k = 0; $k -lt 15; $k++) {\n"
        "  try { Copy-Item -LiteralPath $newExe -Destination $instExe -Force -ErrorAction Stop; break }\n"
        "  catch { Start-Sleep -Milliseconds 400 }\n"
        "}\n"
        f"{extra_block}"
        "Remove-Item -LiteralPath $newExe -Force -ErrorAction SilentlyContinue\n"
        "# Reset PyInstaller onefile environment so the updated .exe unpacks its own fresh _MEI folder\n"
        "Remove-Item Env:_MEIPASS,Env:_MEIPASS2,Env:_PYI_ARCHIVE_FILE,Env:_PYI_APPLICATION_HOME_DIR,Env:_PYI_PARENT_PROCESS_LEVEL,Env:PYTHONHOME,Env:PYTHONPATH -ErrorAction SilentlyContinue\n"
        "$env:PYINSTALLER_RESET_ENVIRONMENT = '1'\n"
        "Start-Process -FilePath $instExe -WorkingDirectory $instDir\n"
        "Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue\n"
    )
    with open(ps1_path, "w", encoding="utf-8", newline="\n") as f:
        f.write(ps_script)
    clean_env = {
        k: v for k, v in os.environ.items()
        if not k.upper().startswith(("_MEI", "_PYI_", "PYTHON"))
    }
    if "PATH" in clean_env:
        clean_env["PATH"] = os.pathsep.join(
            p for p in clean_env["PATH"].split(os.pathsep) if "_MEI" not in p.upper()
        )
    clean_env["PYINSTALLER_RESET_ENVIRONMENT"] = "1"
    flags = getattr(subprocess, "CREATE_NO_WINDOW", 0) | getattr(subprocess, "CREATE_NEW_PROCESS_GROUP", 0)
    subprocess.Popen(
        [
            "powershell.exe", "-NoProfile", "-WindowStyle", "Hidden",
            "-ExecutionPolicy", "Bypass", "-File", ps1_path,
        ],
        creationflags=flags,
        env=clean_env,
        close_fds=True,
    )
    return True


def is_wow_running() -> bool:
    """Lightweight check whether WoW is currently open (zero memory reading — backs off polling when idle)."""
    if os.name != "nt":
        return True
    try:
        import subprocess
        flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        out = subprocess.check_output(
            ["tasklist", "/NH", "/FO", "CSV"],
            stderr=subprocess.DEVNULL,
            creationflags=flags,
            timeout=4,
        ).decode("utf-8", errors="ignore").lower()
        return ("wow.exe" in out) or ("wowclassic.exe" in out) or ("wowforever.exe" in out) or ("wowt.exe" in out)
    except Exception:
        return True


def fetch_r2_board_snapshot(cdn_url: str):
    """Fetch static board.json from Cloudflare R2 CDN with ETag (0 Worker requests, 0 D1 reads, 0 bytes on 304!)."""
    global _cdn_board_etag, _cdn_board_cache
    if not cdn_url:
        return None
    url = cdn_url.rstrip("/") + "/board.json"
    headers = {"User-Agent": f"BountyMaster-Companion/{VERSION}"}
    if _cdn_board_etag:
        headers["If-None-Match"] = _cdn_board_etag
    req = urllib.request.Request(url, headers=headers, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=8) as resp:
            et = resp.headers.get("ETag")
            data = json.loads(resp.read().decode("utf-8"))
            if isinstance(data, dict) and data.get("ok"):
                if et:
                    _cdn_board_etag = et
                _cdn_board_cache = data
                return data
    except urllib.error.HTTPError as e:
        if e.code == 304 and isinstance(_cdn_board_cache, dict):
            return _cdn_board_cache
    except Exception:
        pass
    return _cdn_board_cache


def download_r2_proof_bytes(cdn_url: str, proof_path: str):
    if not cdn_url or not proof_path:
        return None
    url = cdn_url.rstrip("/") + "/" + proof_path.lstrip("/")
    req = urllib.request.Request(url, headers={"User-Agent": f"BountyMaster-Companion/{VERSION}"}, method="GET")
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            raw = resp.read()
            if raw and len(raw) > 512:
                return raw
    except Exception:
        pass
    return None


def resource_path(filename: str) -> str:
    """Resolve bundled icon/image assets both in PyInstaller --onefile and raw .py runs."""
    base = getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__)))
    p = os.path.join(base, filename)
    if os.path.isfile(p):
        return p
    alt = os.path.join(os.path.dirname(os.path.abspath(__file__)), filename)
    return alt if os.path.isfile(alt) else p


# ---------------------------------------------------------------------------
# Minimal Pure-Python Lua Table Parser (for WoW SavedVariables)
# ---------------------------------------------------------------------------
class LuaParseError(Exception):
    pass


class LuaParser:
    def __init__(self, text: str):
        self.s = text
        self.n = len(text)
        self.i = 0

    def skip_ws(self):
        s, n = self.s, self.n
        while self.i < n:
            c = s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif s[self.i : self.i + 2] == "--":
                nl = s.find("\n", self.i)
                self.i = n if nl == -1 else nl + 1
            else:
                break

    def parse_string(self):
        q = self.s[self.i]
        self.i += 1
        out = []
        while self.i < self.n:
            c = self.s[self.i]
            if c == q:
                self.i += 1
                return "".join(out)
            if c == "\\" and self.i + 1 < self.n:
                nxt = self.s[self.i + 1]
                esc = {"n": "\n", "r": "\r", "t": "\t", "\\": "\\", '"': '"', "'": "'"}
                out.append(esc.get(nxt, nxt))
                self.i += 2
            else:
                out.append(c)
                self.i += 1
        raise LuaParseError("Unterminated string")

    def parse_number(self):
        start = self.i
        if self.s[self.i] == "-":
            self.i += 1
        while self.i < self.n and self.s[self.i] in "0123456789.eE+-":
            self.i += 1
        raw = self.s[start : self.i]
        return float(raw) if ("." in raw or "e" in raw.lower()) else int(raw)

    def parse_value(self):
        self.skip_ws()
        if self.i >= self.n:
            return None
        c = self.s[self.i]
        if c == "{":
            return self.parse_table()
        if c in ('"', "'"):
            return self.parse_string()
        if c == "-" or c.isdigit():
            return self.parse_number()
        if self.s.startswith("true", self.i):
            self.i += 4
            return True
        if self.s.startswith("false", self.i):
            self.i += 5
            return False
        if self.s.startswith("nil", self.i):
            self.i += 3
            return None
        raise LuaParseError(f"Unexpected char {c!r} at {self.i}")

    def parse_table(self):
        self.i += 1
        arr = []
        obj = {}
        is_dict = False
        while True:
            self.skip_ws()
            if self.i >= self.n:
                raise LuaParseError("Unterminated table")
            if self.s[self.i] == "}":
                self.i += 1
                break
            if self.s[self.i] == "[":
                self.i += 1
                key = self.parse_value()
                self.skip_ws()
                if self.i < self.n and self.s[self.i] == "]":
                    self.i += 1
                self.skip_ws()
                if self.i < self.n and self.s[self.i] == "=":
                    self.i += 1
                val = self.parse_value()
                obj[key] = val
                is_dict = True
            else:
                m = re.match(r"([A-Za-z_][A-Za-z0-9_]*)\s*=", self.s[self.i :])
                if m:
                    key = m.group(1)
                    self.i += m.end()
                    val = self.parse_value()
                    obj[key] = val
                    is_dict = True
                else:
                    arr.append(self.parse_value())
            self.skip_ws()
            if self.i < self.n and self.s[self.i] in ",;":
                self.i += 1
        if is_dict and not arr:
            if obj and all(isinstance(k, int) for k in obj.keys()):
                keys = sorted(obj.keys())
                if keys == list(range(1, len(keys) + 1)):
                    return [obj[k] for k in keys]
            return obj
        if arr and not is_dict:
            return arr
        if arr and is_dict:
            for idx, v in enumerate(arr, start=1):
                obj[idx] = v
            return obj
        return {}


def parse_saved_vars_db(content: str) -> dict:
    m = re.search(r"BountyMasterDB\s*=\s*\{", content)
    if not m:
        return {}
    try:
        p = LuaParser(content)
        p.i = m.end() - 1
        res = p.parse_table()
        return res if isinstance(res, dict) else {}
    except Exception:
        return {}


# ---------------------------------------------------------------------------
# SavedVariables Discovery & Lua Serializer
# ---------------------------------------------------------------------------
def discover_wow_forever_roots(custom_dir: str = ""):
    """Auto-discover World of Warcraft\\_forever_ install directories (Registry + common drives)."""
    roots = []
    if custom_dir and os.path.isdir(custom_dir):
        roots.append(custom_dir)

    # Check Windows Registry (official Blizzard Battle.net install path)
    if os.name == "nt":
        try:
            import winreg
            for reg_path in [
                r"SOFTWARE\WOW6432Node\Blizzard Entertainment\World of Warcraft",
                r"SOFTWARE\Blizzard Entertainment\World of Warcraft",
            ]:
                try:
                    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, reg_path) as k:
                        inst, _ = winreg.QueryValueEx(k, "InstallPath")
                        if inst:
                            base = os.path.normpath(str(inst))
                            for cand in (base, os.path.join(base, "_forever_"), os.path.join(os.path.dirname(base), "_forever_")):
                                if os.path.isdir(cand):
                                    roots.append(cand)
                except OSError:
                    pass
        except Exception:
            pass

    for drive in ("C:", "D:", "E:", "F:"):
        root_drive = drive + "\\"
        if not os.path.isdir(root_drive):
            continue
        for rel in (
            r"Program Files (x86)\World of Warcraft\_forever_",
            r"Program Files\World of Warcraft\_forever_",
            r"World of Warcraft\_forever_",
            r"Games\World of Warcraft\_forever_",
        ):
            cand = os.path.join(root_drive, rel)
            if os.path.isdir(cand):
                roots.append(cand)
        # Also scan 1-level custom folders (e.g. E:\wow forever\World of Warcraft\_forever_)
        try:
            for entry in os.listdir(root_drive):
                low = entry.lower()
                if any(k in low for k in ("wow", "warcraft", "forever", "blizz", "game")):
                    sub = os.path.join(root_drive, entry)
                    for tail in (r"World of Warcraft\_forever_", "_forever_"):
                        cand = os.path.join(sub, tail)
                        if os.path.isdir(cand):
                            roots.append(cand)
        except OSError:
            pass

    seen = set()
    out = []
    for r in roots:
        norm = os.path.normcase(os.path.abspath(r))
        if norm not in seen:
            seen.add(norm)
            out.append(r)
    return out


def find_wow_saved_variables(custom_dir: str = ""):
    candidates = []
    for root in discover_wow_forever_roots(custom_dir):
        direct_lua = os.path.join(root, "BountyMaster.lua")
        if os.path.isfile(direct_lua):
            candidates.append(direct_lua)
        acct_root = os.path.join(root, "WTF", "Account")
        if not os.path.isdir(acct_root):
            acct_root = root
        if os.path.isdir(acct_root):
            for acct in os.listdir(acct_root):
                if acct.upper() == "SAVEDVARIABLES":
                    continue
                sv_dir = os.path.join(acct_root, acct, "SavedVariables")
                if os.path.isdir(sv_dir):
                    lua_p = os.path.join(sv_dir, "BountyMaster.lua")
                    if os.path.isfile(lua_p):
                        candidates.append(lua_p)
    seen = set()
    out = []
    for p in candidates:
        norm = os.path.normcase(os.path.abspath(p))
        if norm not in seen:
            seen.add(norm)
            out.append(p)
    return out


def find_addon_companion_data_paths(custom_dir: str = ""):
    """Find Interface\\AddOns\\BountyMaster\\Core\\CompanionData.lua paths (never overwritten by WoW!)."""
    out = []
    seen = set()
    for root in discover_wow_forever_roots(custom_dir):
        addon_dir = os.path.join(root, "Interface", "AddOns", "BountyMaster", "Core")
        if os.path.isdir(addon_dir):
            p = os.path.join(addon_dir, "CompanionData.lua")
            norm = os.path.normcase(os.path.abspath(p))
            if norm not in seen:
                seen.add(norm)
                out.append(p)
    return out


def find_latest_screenshot_for_proof(proof_at: int, custom_dir: str = ""):
    """Locate the newest WoW screenshot taken right around `proof_at` epoch."""
    best_path = None
    best_diff = 999999
    exts = (".jpg", ".jpeg", ".png", ".tga")
    for root in discover_wow_forever_roots(custom_dir):
        ss_dir = os.path.join(root, "Screenshots")
        if not os.path.isdir(ss_dir):
            continue
        try:
            for fn in os.listdir(ss_dir):
                if not fn.lower().endswith(exts):
                    continue
                fp = os.path.join(ss_dir, fn)
                mtime = os.path.getmtime(fp)
                diff = abs(mtime - float(proof_at))
                if diff <= 60 and diff < best_diff:
                    best_diff = diff
                    best_path = fp
        except OSError:
            pass
    return best_path


def format_reward_text(copper: int) -> str:
    copper = max(0, int(copper or 0))
    if copper <= 0:
        return "2x REP"
    g = copper // 10000
    s = (copper % 10000) // 100
    c = copper % 100
    if g > 0 and s > 0:
        return f"{g}g {s}s"
    if g > 0:
        return f"{g}g"
    if s > 0:
        return f"{s}s"
    return f"{c}c"


def get_proof_cache_dir() -> str:
    local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
    d = os.path.join(local_app, "BountyMaster", "proofs")
    os.makedirs(d, exist_ok=True)
    return d


def safe_proof_filename(contract_key: str) -> str:
    clean = re.sub(r"[^A-Za-z0-9._-]+", "_", str(contract_key or "proof")).strip("_")
    if not clean:
        clean = "proof"
    return clean[:80] + ".jpg"


def load_proof_cache() -> dict:
    """Persist locally cached kill proof JPEGs (unlimited, zero /reload, zero TGA slots)."""
    try:
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        p = os.path.join(local_app, "BountyMaster", "proof_cache.json")
        if os.path.isfile(p):
            data = json.load(open(p, "r", encoding="utf-8"))
            if isinstance(data, dict):
                data.setdefault("proofs", {})
                data.setdefault("latestProof", None)
                return data
    except Exception:
        pass
    return {"proofs": {}, "latestProof": None}


def save_proof_cache(cache: dict):
    try:
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        d = os.path.join(local_app, "BountyMaster")
        os.makedirs(d, exist_ok=True)
        # Prune oldest cached JPEGs if > 100 stored
        proofs = cache.get("proofs") or {}
        if len(proofs) > 100:
            ordered = sorted(proofs.items(), key=lambda kv: int((kv[1] or {}).get("at") or 0))
            pdir = get_proof_cache_dir()
            for old_key, old_meta in ordered[:-100]:
                fn = (old_meta or {}).get("file")
                if fn:
                    try:
                        os.remove(os.path.join(pdir, fn))
                    except OSError:
                        pass
                proofs.pop(old_key, None)
        p = os.path.join(d, "proof_cache.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump(cache, f)
    except Exception:
        pass


def find_wow_chatlog_paths(custom_dir: str = ""):
    out, seen = [], set()
    for root in discover_wow_forever_roots(custom_dir):
        log_p = os.path.join(root, "Logs", "WoWChatLog.txt")
        norm = os.path.normcase(os.path.abspath(log_p))
        if norm not in seen:
            seen.add(norm)
            out.append(log_p)
    return out


def find_newest_wow_screenshot(custom_dir: str = ""):
    best_path = None
    best_mtime = 0.0
    exts = (".jpg", ".jpeg", ".png", ".tga")
    for root in discover_wow_forever_roots(custom_dir):
        ss_dir = os.path.join(root, "Screenshots")
        if not os.path.isdir(ss_dir):
            continue
        try:
            for fn in os.listdir(ss_dir):
                if not fn.lower().endswith(exts):
                    continue
                fp = os.path.join(ss_dir, fn)
                mt = os.path.getmtime(fp)
                if mt > best_mtime:
                    best_mtime = mt
                    best_path = fp
        except OSError:
            pass
    return best_path


def cache_proof_image(
    cache: dict,
    contract_key: str,
    target: str,
    hunter: str,
    zone: str,
    reward: int,
    img_path: str = "",
    img_b64: str = "",
    crop_x=None,
    crop_y=None,
    has_plate: bool = False,
    is_plate: bool = False,
):
    """Save zoomed crisp 780x438 JPEG into %LocalAppData%\\BountyMaster\\proofs\\ for instant Always-On-Top viewing."""
    if not contract_key:
        return None
    try:
        from PIL import Image
        if img_b64:
            im = Image.open(io.BytesIO(base64.b64decode(img_b64))).convert("RGB")
        elif img_path and os.path.isfile(img_path):
            im = load_zoomed_proof_image(
                img_path, crop_x=crop_x, crop_y=crop_y, has_plate=has_plate, is_plate=is_plate
            ).convert("RGB")
        else:
            return None
    except Exception:
        return None

    pdir = get_proof_cache_dir()
    fn = safe_proof_filename(contract_key)
    dst = os.path.join(pdir, fn)
    tmp = dst + ".bm.tmp"
    try:
        im.save(tmp, format="JPEG", quality=86, optimize=True)
        os.replace(tmp, dst)
    except OSError:
        if os.path.exists(tmp):
            try:
                os.remove(tmp)
            except OSError:
                pass
        return None

    meta = {
        "key": contract_key,
        "file": fn,
        "target": target,
        "hunter": hunter,
        "zone": zone,
        "reward": int(reward or 0),
        "at": int(time.time()),
    }
    cache.setdefault("proofs", {})[contract_key] = meta
    cache["latestProof"] = meta
    save_proof_cache(cache)
    print(f"[Proof] Cached kill proof JPEG -> {dst} ({target} slain by {hunter})")
    return dst


def resolve_proof_image_for_request(
    contract_key: str,
    target: str,
    hunter: str,
    zone: str,
    reward: int,
    api_url: str = "",
    custom_dir: str = "",
):
    """Find proof JPEG from local cache -> remote Cloudflare API -> fallback latest proof / WoW screenshot."""
    cache = load_proof_cache()
    pdir = get_proof_cache_dir()
    proofs = cache.get("proofs") or {}

    # 1. Exact key hit in local cache
    entry = proofs.get(contract_key)
    if isinstance(entry, dict) and entry.get("file"):
        fp = os.path.join(pdir, entry["file"])
        if os.path.isfile(fp):
            return fp, ""

    # 2. Zero-Worker-cost fetch directly from Cloudflare R2 CDN (proofs/<key>.jpg)
    cdn_url = DEFAULT_CDN_URL
    if cdn_url and contract_key and not contract_key.startswith("demo#"):
        r2_path = _cdn_proof_paths.get(contract_key) or ("proofs/" + safe_proof_filename(contract_key))
        raw_jpg = download_r2_proof_bytes(cdn_url, r2_path)
        if raw_jpg:
            b64 = base64.b64encode(raw_jpg).decode("ascii")
            fp = cache_proof_image(
                cache,
                contract_key=contract_key,
                target=target,
                hunter=hunter,
                zone=zone,
                reward=int(reward or 0),
                img_b64=b64,
            )
            return fp or "", b64

    # 2b. Fallback on-demand fetch from Cloudflare API (/api/proof?key=...)
    if api_url and contract_key and not contract_key.startswith("demo#"):
        qs = urllib.parse.urlencode({"key": contract_key})
        res = api_request(api_url, f"/api/proof?{qs}")
        if isinstance(res, dict) and res.get("ok"):
            if res.get("proofPath") and cdn_url:
                raw_jpg = download_r2_proof_bytes(cdn_url, str(res.get("proofPath")))
                if raw_jpg:
                    b64 = base64.b64encode(raw_jpg).decode("ascii")
                    fp = cache_proof_image(
                        cache,
                        contract_key=contract_key,
                        target=str(res.get("target") or target),
                        hunter=str(res.get("doneBy") or hunter),
                        zone=str(res.get("zone") or zone),
                        reward=int(res.get("reward") or reward or 0),
                        img_b64=b64,
                    )
                    return fp or "", b64
            elif res.get("proofImage"):
                b64 = str(res.get("proofImage"))
                fp = cache_proof_image(
                    cache,
                    contract_key=contract_key,
                    target=str(res.get("target") or target),
                    hunter=str(res.get("doneBy") or hunter),
                    zone=str(res.get("zone") or zone),
                    reward=int(res.get("reward") or reward or 0),
                    img_b64=b64,
                )
                return fp or "", b64

    # 3. Fallback for Demo mode or latest local proof
    latest = cache.get("latestProof")
    if isinstance(latest, dict) and latest.get("file"):
        fp = os.path.join(pdir, latest["file"])
        if os.path.isfile(fp):
            return fp, ""

    # 4. Final fallback: newest screenshot in _forever_\Screenshots\ — ALWAYS crop & zoom (reads embedded seal barcode!)
    ss = find_newest_wow_screenshot(custom_dir)
    if ss and os.path.isfile(ss):
        b64 = encode_proof_jpeg_b64(ss)
        if b64:
            return "", b64
        return ss, ""

    return "", ""


def parse_bmproof_token(raw_text: str):
    """Parse BMPROOF|key|target|hunter|zone|reward|ts from WoWChatLog or Clipboard."""
    m = re.search(r"BMPROOF\|([^|\r\n\]]+)\|([^|\r\n\]]*)\|([^|\r\n\]]*)\|([^|\r\n\]]*)\|(\d+)\|(\d+)", raw_text or "")
    if not m:
        return None
    return {
        "key": m.group(1).strip(),
        "target": m.group(2).strip() or "Target",
        "hunter": m.group(3).strip() or "Hunter",
        "zone": m.group(4).strip() or "Azeroth",
        "reward": int(m.group(5) or 0),
        "ts": int(m.group(6) or 0),
    }


def parse_bmfulfill_token(raw_text: str):
    """Parse BMFULFILL|... real-time hunter capture token from WoWChatLog."""
    m = re.search(
        r"BMFULFILL\|([^|\r\n\]]+)\|([^|\r\n\]]*)\|([^|\r\n\]]*)\|([^|\r\n\]]*)\|(\d+)\|([^|\r\n\]]*)\|(\d+)\|([^|\r\n\]]*)\|(\d+)\|([0-9.]+)\|([0-9.]+)\|([01])\|([01])\|([01])",
        raw_text or "",
    )
    if not m:
        return None
    return {
        "key": m.group(1).strip(),
        "target": m.group(2).strip() or "Target",
        "doneBy": m.group(3).strip() or "Hunter",
        "zone": m.group(4).strip() or "Azeroth",
        "reward": int(m.group(5) or 0),
        "victimGUID": m.group(6).strip(),
        "killerLevel": int(m.group(7) or 0),
        "killerClass": m.group(8).strip(),
        "proofAt": int(m.group(9) or time.time()),
        "cropX": float(m.group(10)),
        "cropY": float(m.group(11)),
        "hasPlate": m.group(12) == "1",
        "isPlate": m.group(13) == "1",
        "isDemo": m.group(14) == "1",
    }


def load_seen_state() -> set:
    """Persist already-shown proof/alert IDs on disk so popups NEVER repeat across sync loops or restarts."""
    try:
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        p = os.path.join(local_app, "BountyMaster", "seen_alerts.json")
        if os.path.isfile(p):
            data = json.load(open(p, "r", encoding="utf-8"))
            if isinstance(data, list):
                return set(str(x) for x in data)
    except Exception:
        pass
    return set()


def save_seen_state(seen: set):
    try:
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        d = os.path.join(local_app, "BountyMaster")
        os.makedirs(d, exist_ok=True)
        p = os.path.join(d, "seen_alerts.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump(list(seen)[-400:], f)
    except Exception:
        pass


def key_hash16(s: str) -> int:
    """Deterministic 16-bit DJB2 hash matching ProofViewer.lua KeyHash16()."""
    h = 5381
    for b in str(s or "").encode("utf-8"):
        h = (h * 33 + b) & 0xFFFF
    return h


def decode_any_barcode(img_path: str):
    """
    Decode either:
      1) CAPTURE barcode (Magenta + Cyan ... Magenta) -> ("CAPTURE", (crop_x, crop_y, has_plate, is_plate))
      2) OPEN barcode    (Cyan + Magenta ... Cyan)    -> ("OPEN", (key_hash16, is_demo))
    Scans top 0..120 pixels (below top-edge addons!) and is resolution & UI-scale independent.
    """
    try:
        from PIL import Image
        im = Image.open(img_path).convert("RGB")
        w, h = im.size
        if w < 320 or h < 200:
            return None

        scan_h = min(120, h)
        x_start = int(w * 0.25)
        x_end = int(w * 0.75)
        px = im.load()

        def _is_mag(r, g, b):
            return r > 170 and g < 95 and b > 170

        def _is_cyan(r, g, b):
            return r < 95 and g > 170 and b > 170

        def _try_mode(guard_fn, second_fn):
            best_row = None
            best_span = None
            for y in range(scan_h):
                left_x = None
                right_x = None
                for x in range(x_start, x_end):
                    r, g, b = px[x, y]
                    if guard_fn(r, g, b):
                        if left_x is None:
                            left_x = x
                        right_x = x
                if left_x is not None and right_x is not None and (right_x - left_x) >= 96:
                    if best_span is None or (right_x - left_x) > (best_span[1] - best_span[0]):
                        best_span = (left_x, right_x)
                        best_row = y
            if best_row is None or best_span is None:
                return None

            x_left, x_right = best_span
            sample_x = min(w - 1, x_left + max(2, int((x_right - x_left) / 48)))
            y_top, y_bot = best_row, best_row
            while y_top > 0 and guard_fn(*px[sample_x, y_top - 1]):
                y_top -= 1
            while y_bot + 1 < scan_h and guard_fn(*px[sample_x, y_bot + 1]):
                y_bot += 1
            y_mid = (y_top + y_bot) // 2

            total_w = float(x_right - x_left + 1)
            cell_w = total_w / 24.0
            if cell_w < 4.0:
                return None

            def _cell_rgb(idx: int):
                cx = int(round(x_left + (idx + 0.5) * cell_w))
                rs, gs, bs, cnt = 0, 0, 0, 0
                for dy in (-1, 0, 1):
                    yy = max(0, min(h - 1, y_mid + dy))
                    for dx in (-1, 0, 1):
                        xx = max(0, min(w - 1, cx + dx))
                        r, g, b = px[xx, yy]
                        rs += r
                        gs += g
                        bs += b
                        cnt += 1
                return rs / cnt, gs / cnt, bs / cnt

            if not guard_fn(*_cell_rgb(0)):
                return None
            if not second_fn(*_cell_rgb(1)):
                return None
            if not guard_fn(*_cell_rgb(23)):
                return None

            bits = []
            for idx in range(2, 23):
                r, g, b = _cell_rgb(idx)
                luma = 0.299 * r + 0.587 * g + 0.114 * b
                bits.append(1 if luma >= 128.0 else 0)
            return bits

        # 1) Try CAPTURE barcode (Magenta + Cyan ... Magenta)
        bits = _try_mode(_is_mag, _is_cyan)
        if bits is not None:
            qx = 0
            for b in bits[0:8]:
                qx = (qx << 1) | b
            qy = 0
            for b in bits[8:16]:
                qy = (qy << 1) | b
            hp = bits[16]
            ip = bits[17]
            chk = (bits[18] << 2) | (bits[19] << 1) | bits[20]
            if chk == ((qx ^ qy ^ (hp * 5) ^ (ip * 3)) & 7):
                return ("CAPTURE", (qx / 255.0, qy / 255.0, bool(hp), bool(ip)))

        # 2) Try 1-CLICK OPEN barcode (Cyan + Magenta ... Cyan)
        bits = _try_mode(_is_cyan, _is_mag)
        if bits is not None:
            h16 = 0
            for b in bits[0:16]:
                h16 = (h16 << 1) | b
            hi = (h16 >> 8) & 0xFF
            lo = h16 & 0xFF
            is_demo = bits[16]
            chk = (bits[18] << 2) | (bits[19] << 1) | bits[20]
            if chk == ((hi ^ lo ^ (is_demo * 5)) & 7):
                return ("OPEN", (h16, bool(is_demo)))

        return None
    except Exception:
        return None


def decode_seal_barcode(img_path: str):
    res = decode_any_barcode(img_path)
    if res and res[0] == "CAPTURE":
        return res[1]
    return None


def load_zoomed_proof_image(img_path: str, crop_x=None, crop_y=None, has_plate: bool = False, is_plate: bool = False):
    """
    Crop & zoom tightly (exact 16:9, zero distortion!) onto ONLY the targeted character
    + their floating Nameplate/Name, stripping away WoW chat, action bars, minimap, and quest tracker!
    Automatically reads embedded Bounty Master seal coordinates when not passed explicitly.
    """
    from PIL import Image
    im = Image.open(img_path).convert("RGB")
    w, h = im.size

    if crop_x is None or crop_y is None or not has_plate:
        decoded = decode_seal_barcode(img_path)
        if decoded is not None:
            crop_x, crop_y, has_plate, is_plate = decoded

    if has_plate and crop_x is not None and crop_y is not None:
        cx = max(0.05, min(0.95, float(crop_x))) * w
        # Shift slightly down so full character body + floating name stay nicely framed (even if camera zoomed!)
        y_shift = 0.045 if is_plate else 0.025
        cy = max(0.05, min(0.95, float(crop_y) + y_shift)) * h
        frac = 0.32 if is_plate else 0.38
        box_w = max(360, int(w * frac))
        box_h = max(202, int(round(box_w * 9.0 / 16.0)))
    else:
        cx = w * 0.50
        cy = h * 0.48
        box_w = max(440, int(w * 0.42))
        box_h = max(248, int(round(box_w * 9.0 / 16.0)))

    box_w = min(w, box_w)
    box_h = min(h, box_h)
    x1 = int(max(0, min(w - box_w, cx - box_w / 2)))
    y1 = int(max(0, min(h - box_h, cy - box_h / 2)))
    x2 = min(w, x1 + box_w)
    y2 = min(h, y1 + box_h)

    cropped = im.crop((x1, y1, x2, y2))
    cropped = cropped.resize((780, 438), Image.Resampling.LANCZOS)
    return cropped


def encode_proof_jpeg_b64(img_path: str, crop_x=None, crop_y=None, has_plate: bool = False, is_plate: bool = False) -> str:
    """Crop-zoom onto target + nameplate and encode to ~50-85KB JPEG base64."""
    if not img_path or not os.path.isfile(img_path):
        return ""
    try:
        zoomed = load_zoomed_proof_image(img_path, crop_x=crop_x, crop_y=crop_y, has_plate=has_plate, is_plate=is_plate)
        buf = io.BytesIO()
        zoomed.save(buf, format="JPEG", quality=82, optimize=True)
        return base64.b64encode(buf.getvalue()).decode("ascii")
    except Exception:
        return ""


_active_trophy_win = None


def show_trophy_proof_window(
    target: str,
    hunter: str,
    zone: str,
    reward_text: str,
    img_b64: str = "",
    img_path: str = "",
    parent_root=None,
):
    """
    Display a sleek, draggable Obsidian & Burnished Gold Kill Proof Screenshot overlay
    that stays ALWAYS ON TOP (-topmost=True permanently!) over WoW until the user
    closes it with the top-right × button, Close button, or Esc key.
    """
    try:
        import tkinter as tk
        from PIL import Image, ImageTk
    except Exception:
        print(f"[BOUNTY PROOF] {hunter} slew {target} in {zone} ({reward_text})")
        return

    def _open(win):
        global _active_trophy_win
        try:
            if _active_trophy_win is not None and _active_trophy_win.winfo_exists():
                _active_trophy_win.destroy()
        except Exception:
            pass
        _active_trophy_win = win

        w, h = 828, 578
        win.overrideredirect(True)
        win.attributes("-topmost", True)
        try:
            win.attributes("-alpha", 0.98)
        except Exception:
            pass
        sw = win.winfo_screenwidth()
        sh = win.winfo_screenheight()
        x = max(20, (sw - w) // 2)
        y = max(20, (sh - h) // 2 - 20)
        win.geometry(f"{w}x{h}+{x}+{y}")
        win.configure(bg="#f4d37e")

        # Double forged gold border frame
        outer = tk.Frame(win, bg="#d4a84b", bd=0)
        outer.place(x=1, y=1, width=w - 2, height=h - 2)

        body_root = tk.Frame(outer, bg="#0f0c14", bd=0)
        body_root.place(x=1, y=1, width=w - 4, height=h - 4)

        # Draggable Header Bar
        hdr = tk.Frame(body_root, bg="#1b1420", height=64, cursor="fleur")
        hdr.pack(fill="x")
        hdr.pack_propagate(False)
        tk.Frame(body_root, bg="#d4a84b", height=2).pack(fill="x")

        drag_state = {"x": 0, "y": 0}

        def _start_drag(e):
            drag_state["x"] = e.x_root - win.winfo_x()
            drag_state["y"] = e.y_root - win.winfo_y()

        def _do_drag(e):
            nx = e.x_root - drag_state["x"]
            ny = e.y_root - drag_state["y"]
            win.geometry(f"+{nx}+{ny}")

        # Emblem medallion
        emblem_lbl = None
        try:
            png = resource_path("bountymaster.png")
            if os.path.isfile(png):
                im_emb = Image.open(png).convert("RGBA").resize((40, 40), Image.Resampling.LANCZOS)
                emb_photo = ImageTk.PhotoImage(im_emb)
                emblem_lbl = tk.Label(hdr, image=emb_photo, bg="#1b1420", bd=0, cursor="fleur")
                emblem_lbl.image = emb_photo
                emblem_lbl.place(x=14, y=12)
        except Exception:
            pass

        text_x = 64 if emblem_lbl is not None else 18

        lbl_kicker = tk.Label(
            hdr,
            text="CONTRACT FULFILLED  •  VERIFIED KILL PROOF  •  ALWAYS ON TOP",
            fg="#38b27a",
            bg="#1b1420",
            font=("Segoe UI", 10, "bold"),
            cursor="fleur",
        )
        lbl_kicker.place(x=text_x, y=8)

        lbl_title = tk.Label(
            hdr,
            text=f"{target}  slain by  {hunter}   ({zone}  •  {reward_text})",
            fg="#f4d37e",
            bg="#1b1420",
            font=("Segoe UI", 13, "bold"),
            cursor="fleur",
        )
        lbl_title.place(x=text_x, y=29)

        for drag_w in (hdr, lbl_kicker, lbl_title) + ((emblem_lbl,) if emblem_lbl is not None else ()):
            drag_w.bind("<ButtonPress-1>", _start_drag)
            drag_w.bind("<B1-Motion>", _do_drag)

        # Prominent Top-Right Close (×) Button
        close_btn = tk.Button(
            hdr,
            text="×",
            command=win.destroy,
            bg="#3b161b",
            fg="#f4d37e",
            activebackground="#c83238",
            activeforeground="#ffffff",
            font=("Segoe UI", 16, "bold"),
            relief="flat",
            bd=0,
            width=3,
            cursor="hand2",
        )
        close_btn.place(relx=1.0, x=-12, y=13, anchor="ne", height=36)
        close_btn.bind("<Enter>", lambda _e: close_btn.config(bg="#c83238", fg="#ffffff"))
        close_btn.bind("<Leave>", lambda _e: close_btn.config(bg="#3b161b", fg="#f4d37e"))

        # Framed Screenshot Canvas
        frame_border = tk.Frame(body_root, bg="#d4a84b", padx=2, pady=2)
        frame_border.pack(padx=18, pady=(14, 10))

        img_holder = tk.Frame(frame_border, bg="#08060a", width=780, height=438)
        img_holder.pack()
        img_holder.pack_propagate(False)

        loaded_im = None
        try:
            if img_b64:
                loaded_im = Image.open(io.BytesIO(base64.b64decode(img_b64))).convert("RGB")
            elif img_path and os.path.isfile(img_path):
                loaded_im = Image.open(img_path).convert("RGB")
        except Exception:
            loaded_im = None

        if loaded_im is not None:
            loaded_im.thumbnail((780, 438), Image.Resampling.LANCZOS)
            photo = ImageTk.PhotoImage(loaded_im)
            lbl = tk.Label(img_holder, image=photo, bg="#08060a", bd=0)
            lbl.image = photo
            lbl.place(relx=0.5, rely=0.5, anchor="center")
        else:
            tk.Label(
                img_holder,
                text="Screenshot not synced yet — make sure the hunter has Live Sync Companion running!",
                fg="#a69bb0",
                bg="#08060a",
                font=("Segoe UI", 10),
            ).place(relx=0.5, rely=0.5, anchor="center")

        # Footer with Gold Payout Reminder + Close button
        foot = tk.Frame(body_root, bg="#0f0c14")
        foot.pack(fill="x", padx=18, pady=(2, 12))

        has_gold_reward = any(u in str(reward_text or "") for u in ("g", "s", "c")) and "REP" not in str(reward_text or "").upper()
        foot_msg = (
            f"Payout Reminder: Open any Mailbox in WoW to pay {hunter} ({reward_text}) in 1 click!"
            if has_gold_reward
            else "Drag header to move  •  Stays on top until you press × or Esc"
        )
        tk.Label(
            foot,
            text=foot_msg,
            fg="#f4d37e" if has_gold_reward else "#a69bb0",
            bg="#0f0c14",
            font=("Segoe UI", 9, "bold" if has_gold_reward else "normal"),
        ).pack(side="left")

        tk.Button(
            foot,
            text="Close (×)",
            command=win.destroy,
            bg="#d4a84b",
            fg="#140f08",
            activebackground="#f4d37e",
            activeforeground="#140f08",
            font=("Segoe UI", 9, "bold"),
            relief="flat",
            padx=18,
            pady=5,
            cursor="hand2",
        ).pack(side="right")

        win.bind("<Escape>", lambda _e: win.destroy())
        win.lift()
        win.attributes("-topmost", True)

    if parent_root is not None:
        parent_root.after(0, lambda: _open(tk.Toplevel(parent_root)))
    else:
        def _run():
            r = tk.Tk()
            _open(r)
            r.mainloop()
        threading.Thread(target=_run, daemon=True).start()


def write_companion_data_lua(data_paths: list, payload: dict) -> bool:
    lua_src = (
        "-- Bounty Master - Live Sync Companion Data Bridge (Auto-updated by BountyMaster-Companion)\n"
        "-- WoW reloads this file fresh on every /reload & login and NEVER overwrites it.\n"
        "BM_COMPANION_DATA = " + to_lua(payload, 0) + "\n"
    )
    wrote_any = False
    for p in data_paths:
        tmp = p + ".bm.tmp"
        try:
            with open(tmp, "w", encoding="utf-8") as f:
                f.write(lua_src)
            os.replace(tmp, p)
            wrote_any = True
        except OSError:
            if os.path.exists(tmp):
                try:
                    os.remove(tmp)
                except OSError:
                    pass
    return wrote_any


def lua_escape(s: str) -> str:
    return (
        str(s or "")
        .replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", " ")
        .replace("\r", " ")
    )


def to_lua(val, indent=0) -> str:
    pad = "\t" * indent
    if val is None:
        return "nil"
    if isinstance(val, bool):
        return "true" if val else "false"
    if isinstance(val, (int, float)):
        return str(int(val)) if isinstance(val, int) or val.is_integer() else str(val)
    if isinstance(val, str):
        return f'"{lua_escape(val)}"'
    if isinstance(val, list):
        if not val:
            return "{}"
        lines = ["{"]
        for item in val:
            lines.append(f"{pad}\t{to_lua(item, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    if isinstance(val, dict):
        if not val:
            return "{}"
        lines = ["{"]
        for k, v in val.items():
            key_str = f"[{k}]" if isinstance(k, int) else f'["{lua_escape(k)}"]'
            lines.append(f"{pad}\t{key_str} = {to_lua(v, indent + 1)},")
        lines.append(f"{pad}}}")
        return "\n".join(lines)
    return "nil"


def replace_lua_top_table_field(content: str, field_name: str, new_lua_value: str) -> str:
    pattern = re.compile(
        rf'(\n\t\["{re.escape(field_name)}"\]\s*=\s*)(\{{\}}|\{{.*?\n\t\}}),',
        re.DOTALL,
    )
    replacement = f'\n\t["{field_name}"] = {new_lua_value},'
    if pattern.search(content):
        return pattern.sub(lambda _m: replacement, content, count=1)

    marker = "BountyMasterDB = {"
    idx = content.find(marker)
    if idx != -1:
        insert_pos = idx + len(marker)
        return content[:insert_pos] + replacement + content[insert_pos:]
    return content


# ---------------------------------------------------------------------------
# Windows Startup Registry Helper (Current User only, zero admin needed)
# ---------------------------------------------------------------------------
def get_windows_startup() -> bool:
    if os.name != "nt":
        return False
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run", 0, winreg.KEY_READ) as k:
            winreg.QueryValueEx(k, "BountyMasterCompanion")
            return True
    except Exception:
        return False


def set_windows_startup(enable: bool, target_exe: str = "") -> bool:
    if os.name != "nt":
        return False
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Microsoft\Windows\CurrentVersion\Run", 0, winreg.KEY_SET_VALUE) as k:
            if enable:
                if target_exe:
                    cmd = f'"{target_exe}" --minimized'
                elif getattr(sys, "frozen", False):
                    cmd = f'"{sys.executable}" --minimized'
                else:
                    cmd = f'"{sys.executable}" "{os.path.abspath(__file__)}" --minimized'
                winreg.SetValueEx(k, "BountyMasterCompanion", 0, winreg.REG_SZ, cmd)
            else:
                try:
                    winreg.DeleteValue(k, "BountyMasterCompanion")
                except FileNotFoundError:
                    pass
        return True
    except Exception:
        return False


def ensure_installed_and_shortcuts():
    """
    When run as a Windows .exe (e.g. from Downloads), install cleanly into
    %LocalAppData%\\BountyMaster\\ and create Desktop + Start Menu shortcuts
    with the Bounty Master icon, so the user can always reopen it easily!
    """
    if os.name != "nt" or not getattr(sys, "frozen", False):
        return None
    try:
        import shutil
        import subprocess
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        install_dir = os.path.join(local_app, "BountyMaster")
        os.makedirs(install_dir, exist_ok=True)
        installed_exe = os.path.join(install_dir, "BountyMaster-Companion.exe")
        installed_ico = os.path.join(install_dir, "bountymaster.ico")

        cur_exe = os.path.abspath(sys.executable)
        first_install = not os.path.isfile(installed_exe)
        if os.path.normcase(cur_exe) != os.path.normcase(installed_exe):
            try:
                shutil.copy2(cur_exe, installed_exe)
            except OSError:
                installed_exe = cur_exe

        ico_src = resource_path("bountymaster.ico")
        if os.path.isfile(ico_src):
            try:
                shutil.copy2(ico_src, installed_ico)
            except OSError:
                installed_ico = installed_exe
        else:
            installed_ico = installed_exe

        esc_exe = installed_exe.replace("'", "''")
        esc_dir = install_dir.replace("'", "''")
        esc_ico = installed_ico.replace("'", "''")
        ps_script = (
            "$ws = New-Object -ComObject WScript.Shell\n"
            "$targets = @(\n"
            "  (Join-Path ($ws.SpecialFolders('Desktop')) 'Bounty Master Live Sync.lnk'),\n"
            "  (Join-Path ($ws.SpecialFolders('Programs')) 'Bounty Master Live Sync.lnk')\n"
            ")\n"
            "foreach ($lnk in $targets) {\n"
            "  if ($lnk -and (Test-Path (Split-Path $lnk -Parent))) {\n"
            "    $s = $ws.CreateShortcut($lnk)\n"
            f"    $s.TargetPath = '{esc_exe}'\n"
            f"    $s.WorkingDirectory = '{esc_dir}'\n"
            f"    $s.IconLocation = '{esc_ico}'\n"
            "    $s.Description = 'Bounty Master Live Sync Companion for WoW: Forever'\n"
            "    $s.Save()\n"
            "  }\n"
            "}\n"
        )
        flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
        subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", ps_script],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            creationflags=flags,
            timeout=10,
        )

        if first_install:
            set_windows_startup(True, target_exe=installed_exe)
        return installed_exe
    except Exception:
        return None


# ---------------------------------------------------------------------------
# Transparent Desktop "WANTED!" Overlay (Zero WoW Memory Interaction)
# ---------------------------------------------------------------------------
def show_wanted_overlay(poster: str, reward_text: str, note: str = "", duration: float = 9.0, parent_root=None):
    try:
        import tkinter as tk
    except Exception:
        print(f"[WANTED ALERT] {poster} placed a {reward_text} bounty on your head! {note}")
        return

    def _build(win):
        win.overrideredirect(True)
        win.attributes("-topmost", True)
        try:
            win.attributes("-alpha", 0.96)
        except Exception:
            pass
        w, h = 468, 92
        sw = win.winfo_screenwidth()
        x = (sw - w) // 2
        y = 104
        win.geometry(f"{w}x{h}+{x}+{y}")
        win.configure(bg="#f4d37e")

        # Match in-game Bounty Master Alert Banner (crimson-rimmed obsidian parchment + emblem + gold pill)
        border = tk.Frame(win, bg="#c83238", bd=0)
        border.place(x=1, y=1, width=w - 2, height=h - 2)

        inner = tk.Frame(border, bg="#1d1514", bd=0)
        inner.place(x=1, y=1, width=w - 4, height=h - 4)

        tk.Frame(inner, bg="#d94148", width=4).pack(side="left", fill="y")

        # Emblem medallion on the left (matching in-game avatar slot)
        emblem_holder = tk.Frame(inner, bg="#1d1514", width=56)
        emblem_holder.pack(side="left", fill="y", padx=(10, 4))
        emblem_holder.pack_propagate(False)
        try:
            from PIL import Image, ImageTk
            png = resource_path("bountymaster.png")
            if os.path.isfile(png):
                im = Image.open(png).convert("RGBA").resize((46, 46), Image.Resampling.LANCZOS)
                photo = ImageTk.PhotoImage(im)
                lbl_img = tk.Label(emblem_holder, image=photo, bg="#1d1514", bd=0)
                lbl_img.image = photo
                lbl_img.place(relx=0.5, rely=0.5, anchor="center")
        except Exception:
            pass

        body = tk.Frame(inner, bg="#1d1514", padx=6, pady=10)
        body.pack(side="left", fill="both", expand=True)

        tk.Label(
            body,
            text="WANTED! BOUNTY PLACED ON YOUR HEAD!",
            fg="#f4d37e",
            bg="#1d1514",
            font=("Segoe UI", 8, "bold"),
            anchor="w",
        ).pack(fill="x")

        tk.Label(
            body,
            text=f"HUNTED BY {poster.upper()}",
            fg="#ff5252",
            bg="#1d1514",
            font=("Segoe UI", 12, "bold"),
            anchor="w",
        ).pack(fill="x", pady=(1, 1))

        tk.Label(
            body,
            text=f'Posted by {poster} — "{note}"' if note else f"Posted by {poster} • Live Sync Alert",
            fg="#a69bb0",
            bg="#1d1514",
            font=("Segoe UI", 8),
            anchor="w",
        ).pack(fill="x")

        # Right side: close button + gold reward pill matching in-game alert
        right = tk.Frame(inner, bg="#1d1514", width=88)
        right.pack(side="right", fill="y", padx=(0, 8))
        right.pack_propagate(False)

        close_lbl = tk.Label(
            right, text="×", fg="#a69bb0", bg="#1d1514",
            font=("Segoe UI", 11, "bold"), cursor="hand2",
        )
        close_lbl.place(relx=1.0, y=2, anchor="ne")
        close_lbl.bind("<Button-1>", lambda _e: win.destroy())

        pill_wrap = tk.Frame(right, bg="#7c6028", padx=1, pady=1)
        pill_wrap.place(relx=0.5, rely=0.52, anchor="center")
        tk.Label(
            pill_wrap, text=f" {reward_text} ", fg="#f4d37e", bg="#120e16",
            font=("Segoe UI", 9, "bold"), padx=4, pady=2,
        ).pack()

        inner.bind("<Button-1>", lambda _e: win.destroy())
        win.after(int(duration * 1000), win.destroy)

    if parent_root is not None:
        parent_root.after(0, lambda: _build(tk.Toplevel(parent_root)))
    else:
        def _run():
            r = tk.Tk()
            _build(r)
            r.mainloop()
        threading.Thread(target=_run, daemon=True).start()


# ---------------------------------------------------------------------------
# HTTP Sync Client & Sync Cycle
# ---------------------------------------------------------------------------
def api_request(api_url: str, path: str, payload=None):
    if not api_url:
        return None
    url = api_url.rstrip("/") + path
    data = json.dumps(payload).encode("utf-8") if payload is not None else None
    req = urllib.request.Request(
        url,
        data=data,
        headers={
            "Content-Type": "application/json",
            "User-Agent": f"BountyMaster-Companion/{VERSION}",
        },
        method="POST" if data is not None else "GET",
    )
    try:
        with urllib.request.urlopen(req, timeout=10) as resp:
            return json.loads(resp.read().decode("utf-8"))
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError) as exc:
        print(f"[Sync] API error ({exc}) — will retry next cycle.")
        return None


def sync_saved_vars_file(sv_path: str, api_url: str, seen_alerts: set, show_overlay: bool = True, parent_root=None, custom_dir: str = "", write_addon_bridge: bool = True):
    info = {
        "ok": False,
        "sv_path": sv_path,
        "bridge_written": False,
        "player": "",
        "faction": "Unknown",
        "contracts_in": 0,
        "pushed": 0,
        "api_ok": False,
    }
    if not os.path.isfile(sv_path):
        return info
    try:
        with open(sv_path, "r", encoding="utf-8", errors="ignore") as f:
            content = f.read()
    except OSError:
        return info

    if "BountyMasterDB = {" not in content:
        return info

    db = parse_saved_vars_db(content)
    player_info = db.get("companionPlayer") if isinstance(db.get("companionPlayer"), dict) else {}
    player_name = str(player_info.get("name") or "").strip()
    player_faction = str(player_info.get("faction") or "Unknown").strip()
    info["player"] = player_name
    info["faction"] = player_faction

    existing_acks = set(str(x) for x in (db.get("companionAck") or []) if isinstance(x, (str, int)))
    outbound = db.get("companionOut") if isinstance(db.get("companionOut"), list) else []
    pending_events = [
        ev for ev in outbound
        if isinstance(ev, dict) and str(ev.get("eventId") or "") not in existing_acks
    ]

    new_acks = list(existing_acks)
    inbound_contracts = []
    bounties_on_me = []
    inbound_lb = []
    inbound_scouts = []

    # Auto-attach real WoW corpse proof screenshot to FULFILL events & cache locally (zero TGA slots / zero /reload!)
    proof_cache = load_proof_cache()
    events_for_api = []
    seen_dirty = False
    for ev in pending_events:
        ev_type = ev.get("type")
        ev_data = ev.get("data") if isinstance(ev.get("data"), dict) else {}
        if ev_type == "DEMO_PROOF":
            aid = str(ev.get("eventId") or "")
            seen_key = "demo_proof:" + aid
            if aid and aid not in existing_acks:
                existing_acks.add(aid)
                new_acks.append(aid)
            if aid and seen_key not in seen_alerts:
                seen_alerts.add(seen_key)
                seen_dirty = True
                p_at = int(ev_data.get("proofAt") or time.time())
                if abs(time.time() - p_at) <= 600:
                    ss_path = find_latest_screenshot_for_proof(p_at, custom_dir)
                    if ss_path:
                        cache_proof_image(
                            proof_cache,
                            contract_key=str(ev_data.get("key") or ("demo#" + aid)),
                            target=str(ev_data.get("target") or "Target"),
                            hunter=str(ev_data.get("doneBy") or "Hunter"),
                            zone=str(ev_data.get("zone") or "Azeroth"),
                            reward=int(ev_data.get("reward") or 0),
                            img_path=ss_path,
                            crop_x=ev_data.get("cropX"),
                            crop_y=ev_data.get("cropY"),
                            has_plate=bool(ev_data.get("hasPlate")),
                            is_plate=bool(ev_data.get("isPlate")),
                        )
            continue
        if ev_type == "FULFILL" and not ev_data.get("proofImage"):
            p_at = int(ev_data.get("proofAt") or ev_data.get("doneAt") or time.time())
            ss_path = find_latest_screenshot_for_proof(p_at, custom_dir)
            if ss_path:
                b64 = encode_proof_jpeg_b64(
                    ss_path,
                    crop_x=ev_data.get("cropX"),
                    crop_y=ev_data.get("cropY"),
                    has_plate=bool(ev_data.get("hasPlate")),
                    is_plate=bool(ev_data.get("isPlate")),
                )
                if b64:
                    ev_data = dict(ev_data)
                    ev_data["proofImage"] = b64
                    ev = dict(ev)
                    ev["data"] = ev_data
                    cache_proof_image(
                        proof_cache,
                        contract_key=str(ev_data.get("key") or ""),
                        target=str(ev_data.get("target") or "Target"),
                        hunter=str(ev_data.get("doneBy") or "Hunter"),
                        zone=str(ev_data.get("zone") or "Azeroth"),
                        reward=int(ev_data.get("reward") or 0),
                        img_b64=b64,
                    )
        events_for_api.append(ev)
    if seen_dirty:
        save_seen_state(seen_alerts)

    # 1) Write outbound events ONLY when there are actual changes (POST / TAKE_JOB / FULFILL / PAID / WITHDRAW)
    if api_url and events_for_api:
        push_res = api_request(api_url, "/api/events", {"events": events_for_api})
        if isinstance(push_res, dict) and push_res.get("ok"):
            info["pushed"] = len(events_for_api)
            for aid in push_res.get("ackIds") or []:
                s_aid = str(aid)
                if s_aid and s_aid not in existing_acks:
                    existing_acks.add(s_aid)
                    new_acks.append(s_aid)
            print(f"[Sync] Pushed {len(events_for_api)} event(s) to global server.")

    # 2) Read global board from zero-Worker-cost R2 static CDN (board.json + ETag)!
    cdn_snap = fetch_r2_board_snapshot(DEFAULT_CDN_URL) if DEFAULT_CDN_URL else None
    if isinstance(cdn_snap, dict) and cdn_snap.get("ok"):
        info["api_ok"] = True
        all_open = cdn_snap.get("contracts") or []
        all_comp = cdn_snap.get("completed") or []
        inbound_lb = cdn_snap.get("leaderboard") or []
        raw_scouts = cdn_snap.get("layerScouts") or []
        p_low = player_name.lower()
        pf_low = player_faction.lower()

        for sc in raw_scouts:
            if not isinstance(sc, dict) or not sc.get("name"):
                continue
            sf_low = str(sc.get("faction") or "Unknown").lower()
            if pf_low not in ("alliance", "horde") or sf_low == pf_low or sf_low == "unknown":
                inbound_scouts.append(sc)

        merged = {}
        for c in all_open:
            if not isinstance(c, dict) or not c.get("key"):
                continue
            tf_low = str(c.get("targetFaction") or "Unknown").lower()
            poster_low = str(c.get("poster") or "").lower()
            target_low = str(c.get("target") or "").lower()
            c_side = str(c.get("side") or "enemy").lower()
            if p_low and target_low == p_low:
                bounties_on_me.append(c)
            if pf_low in ("alliance", "horde"):
                if tf_low != pf_low:
                    # Opposite-faction target -> huntable enemy contract for this player (even if poster betrayed own faction for 2x Rep!)
                    c_out = dict(c)
                    if c_side == "friendly":
                        c_out["side"] = "enemy"
                    merged[c["key"]] = c_out
                elif c_side == "friendly" or (p_low and poster_low == p_low):
                    # Same-faction mark -> visible to ALL same-faction players as a purple warning / group-join alert (no Take Job / Hop!)
                    merged[c["key"]] = c
            else:
                merged[c["key"]] = c

        for c in all_comp:
            if not isinstance(c, dict) or not c.get("key"):
                continue
            ckey = str(c["key"])
            if c.get("proofPath"):
                _cdn_proof_paths[ckey] = str(c["proofPath"])
            poster_low = str(c.get("poster") or "").lower()
            hunter_low = str(c.get("doneBy") or "").lower()
            if p_low and (poster_low == p_low or hunter_low == p_low):
                merged[ckey] = c

        inbound_contracts = list(merged.values())
        info["contracts_in"] = len(inbound_contracts)

        for b in bounties_on_me:
            key = str(b.get("key") or "")
            if key and key not in seen_alerts:
                seen_alerts.add(key)
                save_seen_state(seen_alerts)
                rtxt = format_reward_text(int(b.get("reward") or 0))
                if show_overlay:
                    show_wanted_overlay(
                        poster=str(b.get("poster") or "Rival"),
                        reward_text=rtxt,
                        note=str(b.get("note") or ""),
                        parent_root=parent_root,
                    )
    elif api_url:
        # Fallback to Worker GET /api/bounties only if R2 CDN isn't configured/reachable
        qs = urllib.parse.urlencode({"faction": player_faction, "player": player_name})
        remote = api_request(api_url, f"/api/bounties?{qs}")
        if isinstance(remote, dict) and remote.get("ok"):
            info["api_ok"] = True
            inbound_contracts = remote.get("contracts") or []
            bounties_on_me = remote.get("bountiesOnMe") or []
            inbound_lb = remote.get("leaderboard") or []
            fulfilled_proofs = remote.get("fulfilledProofs") or []
            info["contracts_in"] = len(inbound_contracts)

            for b in bounties_on_me:
                key = str(b.get("key") or "")
                if key and key not in seen_alerts:
                    seen_alerts.add(key)
                    save_seen_state(seen_alerts)
                    rtxt = format_reward_text(int(b.get("reward") or 0))
                    if show_overlay:
                        show_wanted_overlay(
                            poster=str(b.get("poster") or "Rival"),
                            reward_text=rtxt,
                            note=str(b.get("note") or ""),
                            parent_root=parent_root,
                        )

            for pr in fulfilled_proofs:
                pkey = str(pr.get("key") or "")
                if pkey and pr.get("proofImage") and pkey not in (proof_cache.get("proofs") or {}):
                    cache_proof_image(
                        proof_cache,
                        contract_key=pkey,
                        target=str(pr.get("target") or "Target"),
                        hunter=str(pr.get("doneBy") or "Hunter"),
                        zone=str(pr.get("zone") or "Azeroth"),
                        reward=int(pr.get("reward") or 0),
                        img_b64=str(pr.get("proofImage")),
                    )

    now = int(time.time())
    # Primary Raider.IO-style bridge: write Interface\AddOns\BountyMaster\Core\CompanionData.lua
    # WoW NEVER overwrites addon .lua files during /reload, so connected=true & proofKeys persist reliably!
    if write_addon_bridge:
        bridge_paths = find_addon_companion_data_paths(custom_dir)
        if bridge_paths:
            proof_keys_map = {k: True for k in (proof_cache.get("proofs") or {}).keys()}
            bridge_payload = {
                "connected": True,
                "lastSync": now,
                "version": VERSION,
                "server": api_url or "local-bridge",
                "ackIds": new_acks[-200:],
                "contracts": inbound_contracts,
                "bountiesOnMe": bounties_on_me,
                "leaderboard": inbound_lb,
                "layerScouts": inbound_scouts,
                "proofKeys": proof_keys_map,
                "latestProof": proof_cache.get("latestProof"),
            }
            info["bridge_written"] = write_companion_data_lua(bridge_paths, bridge_payload)

    # Fallback: also update SavedVariables when running headless tests without an AddOns dir
    if not info["bridge_written"]:
        companion_meta = {
            "connected": True,
            "lastSync": now,
            "version": VERSION,
            "server": api_url or "local-bridge",
        }
        updated = replace_lua_top_table_field(content, "companion", to_lua(companion_meta, 1))
        if new_acks:
            updated = replace_lua_top_table_field(updated, "companionAck", to_lua(new_acks[-200:], 1))
        if api_url and info["api_ok"]:
            updated = replace_lua_top_table_field(updated, "companionIn", to_lua(inbound_contracts, 1))
            updated = replace_lua_top_table_field(updated, "bountiesOnMe", to_lua(bounties_on_me, 1))
            updated = replace_lua_top_table_field(updated, "companionLeaderboard", to_lua(inbound_lb, 1))
        if updated != content:
            tmp_path = sv_path + ".bm.tmp"
            try:
                with open(tmp_path, "w", encoding="utf-8") as f:
                    f.write(updated)
                os.replace(tmp_path, sv_path)
            except OSError:
                if os.path.exists(tmp_path):
                    try:
                        os.remove(tmp_path)
                    except OSError:
                        pass
    info["ok"] = True
    return info


# ---------------------------------------------------------------------------
# Obsidian & Burnished Gold Status Window + Windows System Tray
# ---------------------------------------------------------------------------
class CompanionApp:
    def __init__(self, api_url: str, interval: int, explicit_sv: str = "", start_minimized: bool = False, mutex_handle=None):
        import tkinter as tk
        from tkinter import filedialog

        self.tk = tk
        self.filedialog = filedialog
        self.api_url = api_url
        self.interval = max(4, interval)
        self.explicit_sv = explicit_sv
        self.custom_dir = ""
        self.mutex_handle = mutex_handle
        self.seen_alerts = load_seen_state()
        self.stop_event = threading.Event()
        self.tray_icon = None
        self.has_tray = False
        self.latest_release = None
        self.updating = False
        self._update_banner_visible = False
        self._announced_update_tag = ""
        self._last_update_check_ts = 0.0
        self._addon_checked_roots = set()

        self.root = tk.Tk()
        self.root.title(f"Bounty Master — Live Sync Companion v{VERSION}")
        self.root.geometry("540x380")
        self.root.resizable(False, False)
        self.root.configure(bg="#0f0c14")

        ico = resource_path("bountymaster.ico")
        if os.path.isfile(ico):
            try:
                self.root.iconbitmap(ico)
            except Exception:
                pass

        # Header
        hdr = tk.Frame(self.root, bg="#191320", height=62)
        hdr.pack(fill="x")
        hdr.pack_propagate(False)
        tk.Frame(self.root, bg="#d4a84b", height=2).pack(fill="x")

        tk.Label(
            hdr,
            text="BOUNTY MASTER  •  LIVE SYNC COMPANION",
            fg="#f4d37e",
            bg="#191320",
            font=("Segoe UI", 12, "bold"),
        ).place(x=18, y=10)
        tk.Label(
            hdr,
            text=f"v{VERSION}  •  100% Open Source (MIT)  •  Zero Memory Reading",
            fg="#a69bb0",
            bg="#191320",
            font=("Segoe UI", 9),
        ).place(x=18, y=34)

        # Auto-Update Banner (hidden until a newer GitHub Release is detected!)
        self.update_banner = tk.Frame(
            self.root, bg="#1f1810", highlightbackground="#d4a84b", highlightthickness=1,
        )
        # Pack button FIRST on the right so it ALWAYS keeps full readable width at any Windows DPI!
        self.btn_update_now = tk.Button(
            self.update_banner, text="Update Now", command=self.start_update,
            bg="#38b27a", fg="#09150f", font=("Segoe UI", 9, "bold"),
            relief="flat", padx=14, pady=8, width=11, cursor="hand2",
        )
        self.btn_update_now.pack(side="right", padx=(8, 12), pady=12)

        ub_left = tk.Frame(self.update_banner, bg="#1f1810")
        ub_left.pack(side="left", fill="both", expand=True, padx=(12, 4), pady=8)
        self.lbl_update_title = tk.Label(
            ub_left, text="", fg="#f4d37e", bg="#1f1810",
            font=("Segoe UI", 9, "bold"), anchor="w", justify="left", wraplength=340,
        )
        self.lbl_update_title.pack(fill="x")
        self.lbl_update_sub = tk.Label(
            ub_left, text="1-click updates Companion .exe + WoW AddOn (SHA256 verified)",
            fg="#d8ccb8", bg="#1f1810", font=("Segoe UI", 8), anchor="w", justify="left", wraplength=340,
        )
        self.lbl_update_sub.pack(fill="x", pady=(2, 0))

        # Status Card
        self.card = tk.Frame(self.root, bg="#17121d", highlightbackground="#5e4920", highlightthickness=1)
        self.card.pack(fill="x", padx=18, pady=(16, 10))
        card = self.card

        self.lbl_status = tk.Label(
            card, text="Scanning for WoW: Forever...", fg="#f4d37e", bg="#17121d",
            font=("Segoe UI", 10, "bold"), anchor="w",
        )
        self.lbl_status.pack(fill="x", padx=14, pady=(12, 4))

        self.lbl_wow = tk.Label(
            card, text="WoW SavedVariables: Checking...", fg="#efe8da", bg="#17121d",
            font=("Segoe UI", 9), anchor="w",
        )
        self.lbl_wow.pack(fill="x", padx=14, pady=2)

        self.lbl_char = tk.Label(
            card, text="Active Character: Waiting for WoW login...", fg="#a69bb0", bg="#17121d",
            font=("Segoe UI", 9), anchor="w",
        )
        self.lbl_char.pack(fill="x", padx=14, pady=2)

        self.lbl_server = tk.Label(
            card, text="Global Sync API: Connecting...", fg="#a69bb0", bg="#17121d",
            font=("Segoe UI", 9), anchor="w",
        )
        self.lbl_server.pack(fill="x", padx=14, pady=(2, 12))

        # Tip
        tk.Label(
            self.root,
            text="Tip: Leave running silently in your bottom-right System Tray.\nIn WoW, type /reload once to sync new bounties & see [ON] Live Sync!",
            fg="#a69bb0",
            bg="#0f0c14",
            font=("Segoe UI", 9),
            justify="left",
        ).pack(fill="x", padx=18, pady=(2, 10))

        # Startup checkbox
        self.startup_var = tk.BooleanVar(value=get_windows_startup())
        tk.Checkbutton(
            self.root,
            text="Start automatically with Windows (minimized to system tray)",
            variable=self.startup_var,
            command=lambda: set_windows_startup(self.startup_var.get()),
            fg="#efe8da",
            bg="#0f0c14",
            activebackground="#0f0c14",
            activeforeground="#f4d37e",
            selectcolor="#1d1724",
            font=("Segoe UI", 9),
        ).pack(anchor="w", padx=16, pady=(0, 12))

        # Buttons Row
        btn_row = tk.Frame(self.root, bg="#0f0c14")
        btn_row.pack(fill="x", padx=18)

        tk.Button(
            btn_row, text="Sync Now", command=self.trigger_sync,
            bg="#d4a84b", fg="#140f08", font=("Segoe UI", 9, "bold"),
            relief="flat", padx=14, pady=6, cursor="hand2",
        ).pack(side="left", padx=(0, 8))

        self.btn_check_upd = tk.Button(
            btn_row, text="Check Updates", command=lambda: self.trigger_update_check(manual=True),
            bg="#261f30", fg="#efe8da", font=("Segoe UI", 9),
            relief="flat", padx=10, pady=6, cursor="hand2",
        )
        self.btn_check_upd.pack(side="left", padx=(0, 8))

        self.btn_folder = tk.Button(
            btn_row, text="Select WoW Folder", command=self.pick_folder,
            bg="#261f30", fg="#efe8da", font=("Segoe UI", 9),
            relief="flat", padx=10, pady=6, cursor="hand2",
        )
        # Only shown if WoW: Forever was NOT auto-detected

        tk.Button(
            btn_row, text="Hide to Tray", command=self.hide_to_tray,
            bg="#261f30", fg="#f4d37e", font=("Segoe UI", 9, "bold"),
            relief="flat", padx=10, pady=6, cursor="hand2",
        ).pack(side="right")

        self._recent_proof_opens = {}
        self._recent_fulfills = {}
        self._chatlog_offsets = {}
        self._seen_screenshots = set()
        self._last_clip = ""

        self.root.protocol("WM_DELETE_WINDOW", self.on_close_window)
        self.setup_tray()
        if start_minimized and self.has_tray:
            self.root.withdraw()

        threading.Thread(target=self.sync_loop, daemon=True).start()
        threading.Thread(target=self.chatlog_watch_loop, daemon=True).start()
        threading.Thread(target=self.screenshot_watch_loop, daemon=True).start()
        threading.Thread(target=self.update_check_loop, daemon=True).start()
        self.root.after(400, self.poll_clipboard)

    def setup_tray(self):
        try:
            import pystray
            from PIL import Image
            png = resource_path("bountymaster.png")
            if os.path.isfile(png):
                img = Image.open(png).convert("RGBA")
            else:
                img = Image.new("RGBA", (64, 64), (212, 168, 75, 255))

            menu = pystray.Menu(
                pystray.MenuItem("Open Bounty Master Status", lambda _i, _m: self.show_window(), default=True),
                pystray.MenuItem("Open Latest Kill Proof", lambda _i, _m: self.open_latest_proof()),
                pystray.MenuItem("Sync Now", lambda _i, _m: self.trigger_sync()),
                pystray.MenuItem("Check for Updates", lambda _i, _m: (self.show_window(), self.trigger_update_check(manual=True))),
                pystray.Menu.SEPARATOR,
                pystray.MenuItem("Quit Companion", lambda _i, _m: self.quit_app()),
            )
            self.tray_icon = pystray.Icon("BountyMaster", img, f"Bounty Master Live Sync v{VERSION}", menu)
            threading.Thread(target=self.tray_icon.run, daemon=True).start()
            self.has_tray = True
        except Exception:
            self.has_tray = False

    def trigger_update_check(self, manual: bool = False):
        if self.updating:
            return
        if manual:
            try:
                self.btn_check_upd.config(text="Checking...", state="disabled")
            except Exception:
                pass
        threading.Thread(target=self._run_update_check, args=(manual,), daemon=True).start()

    def _run_update_check(self, manual: bool = False, on_startup: bool = False):
        self._last_update_check_ts = time.monotonic()
        rel = check_latest_github_release()
        has_new = bool(rel and is_newer_version(rel.get("tag") or "", VERSION))
        if has_new:
            self.latest_release = rel

        def _apply_ui():
            if manual:
                self.btn_check_upd.config(text="Check Updates", state="normal")
            if has_new and rel:
                tag = rel.get("tag") or "latest"
                first_for_tag = (tag != self._announced_update_tag)
                self._announced_update_tag = tag
                self.lbl_update_title.config(text=f"★ Update Available: {tag} — Please Update  (Current: v{VERSION})")
                self.lbl_update_sub.config(
                    text="Click 'Update Now' to update Companion .exe + WoW AddOn automatically.",
                    fg="#d8ccb8",
                )
                if not self._update_banner_visible:
                    self._update_banner_visible = True
                    self.root.geometry("540x462")
                    self.update_banner.pack(before=self.card, fill="x", padx=18, pady=(12, 0))
                if on_startup and first_for_tag:
                    try:
                        self.root.deiconify()
                        self.root.lift()
                        self.root.focus_force()
                    except Exception:
                        pass
                if self.tray_icon:
                    try:
                        self.tray_icon.title = f"Bounty Master v{VERSION} — Update {tag} Available!"
                        if not manual and first_for_tag:
                            self.tray_icon.notify(
                                f"Bounty Master {tag} is ready! Open Companion and click 'Update Now'.",
                                "Bounty Master Update Available",
                            )
                    except Exception:
                        pass
            elif manual:
                if rel:
                    self.lbl_status.config(text=f"✓ You are up to date! (Latest: {rel.get('tag')})", fg="#38b27a")
                else:
                    self.lbl_status.config(text="Could not reach GitHub Releases — try again later", fg="#e5a93b")
        try:
            self.root.after(0, _apply_ui)
        except Exception:
            pass

    def update_check_loop(self):
        # Immediate check right after launch (0.4s), then every 15 minutes
        if self.stop_event.wait(0.4):
            return
        first = True
        while not self.stop_event.is_set():
            if not self.updating:
                self._run_update_check(manual=False, on_startup=first)
                first = False
            if self.stop_event.wait(UPDATE_CHECK_INTERVAL_SEC):
                break

    def start_update(self):
        if self.updating or not self.latest_release:
            return
        self.updating = True
        rel = dict(self.latest_release)
        try:
            self.btn_update_now.config(text="Updating...", state="disabled", bg="#5a4e36", fg="#efe8da")
            self.btn_check_upd.config(state="disabled")
        except Exception:
            pass

        def _set_sub(msg: str, color: str = "#f4d37e"):
            try:
                self.root.after(0, lambda: self.lbl_update_sub.config(text=msg, fg=color))
            except Exception:
                pass

        def _fail(msg: str):
            self.updating = False
            def _ui():
                self.lbl_update_sub.config(text=msg, fg="#ff8a90")
                self.btn_update_now.config(text="Retry Update", state="normal", bg="#38b27a", fg="#09150f")
                self.btn_check_upd.config(state="normal")
            try:
                self.root.after(0, _ui)
            except Exception:
                pass

        def _worker():
            try:
                tag = rel.get("tag") or "latest"
                _set_sub(f"Fetching SHA256 manifest for {tag}...")
                sums = {}
                try:
                    sha_bytes = download_url_bytes(rel["sha_url"], timeout=15)
                    sums = parse_sha256sums(sha_bytes.decode("utf-8", errors="ignore"))
                except Exception:
                    sums = {}

                # 1) Update WoW AddOn automatically if WoW: Forever folder is detected
                addon_updated = 0
                if rel.get("addon_url"):
                    try:
                        _set_sub(f"Downloading WoW AddOn {tag}...")
                        zip_bytes = download_url_bytes(rel["addon_url"], timeout=45)
                        exp_zip = sums.get("bountymaster-addon.zip")
                        if exp_zip and not verify_sha256_bytes(zip_bytes, exp_zip):
                            _fail("AddOn SHA256 mismatch — update aborted for safety.")
                            return
                        addon_updated = install_addon_zip_bytes(zip_bytes, self.custom_dir)
                    except Exception:
                        pass

                # 2) If running from Python source (.py), cannot overwrite python.exe
                if not getattr(sys, "frozen", False) or os.name != "nt":
                    self.updating = False
                    note = f"AddOn updated ({addon_updated} folder)! Source mode: opening GitHub release." if addon_updated else "Running from Python source — opening GitHub release page."
                    _set_sub(note, "#38b27a")
                    try:
                        webbrowser.open(rel.get("html_url") or GITHUB_LATEST_WEB)
                    except Exception:
                        pass
                    def _reset_src():
                        self.btn_update_now.config(text="Open Release", state="normal", bg="#d4a84b", fg="#140f08")
                        self.btn_check_upd.config(state="normal")
                    self.root.after(0, _reset_src)
                    return

                # 3) Download & SHA256-verify new Companion .exe
                _set_sub(f"Downloading Companion {tag} (0%)...")
                exe_bytes = download_url_bytes(
                    rel["exe_url"],
                    timeout=90,
                    progress_cb=lambda pct: _set_sub(f"Downloading Companion {tag} ({pct}%)..."),
                )
                if len(exe_bytes) < 500_000 or not exe_bytes.startswith(b"MZ"):
                    _fail("Downloaded file is invalid (release may still be building — retry in 1 min).")
                    return
                exp_exe = sums.get("bountymaster-companion.exe")
                if exp_exe and not verify_sha256_bytes(exe_bytes, exp_exe):
                    _fail("Companion SHA256 mismatch — update aborted for safety.")
                    return

                _set_sub("SHA256 verified! Installing & restarting...", "#38b27a")
                local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
                install_dir = os.path.join(local_app, "BountyMaster")
                os.makedirs(install_dir, exist_ok=True)
                staged_exe = os.path.join(install_dir, "BountyMaster-Companion.new.exe")
                with open(staged_exe, "wb") as f:
                    f.write(exe_bytes)

                if launch_windows_self_update(staged_exe):
                    # Release mutex and exit cleanly so updater swaps exe & relaunches
                    self.root.after(150, self.quit_app)
                else:
                    _fail("Could not launch updater helper.")
            except urllib.error.HTTPError as he:
                if he.code == 404:
                    _fail("Release build still in progress on GitHub — try again in 1 minute!")
                else:
                    _fail(f"Download error (HTTP {he.code}) — please retry.")
            except Exception as e:
                _fail(f"Update failed: {str(e)[:70]}")

        threading.Thread(target=_worker, daemon=True).start()

    def open_latest_proof(self):
        cache = load_proof_cache()
        latest = cache.get("latestProof")
        if isinstance(latest, dict):
            self.open_proof_request({
                "key": latest.get("key") or "latest",
                "target": latest.get("target") or "Target",
                "hunter": latest.get("hunter") or "Hunter",
                "zone": latest.get("zone") or "Azeroth",
                "reward": int(latest.get("reward") or 0),
                "ts": int(time.time()),
            }, force=True)
        else:
            self.open_proof_request({
                "key": "latest",
                "target": "Latest Capture",
                "hunter": "Bounty Hunter",
                "zone": "Azeroth",
                "reward": 0,
                "ts": int(time.time()),
            }, force=True)

    def open_proof_request(self, req: dict, force: bool = False):
        key = str(req.get("key") or "latest")
        ts_tok = int(req.get("ts") or 0)
        dedupe_id = f"{key}:{ts_tok}"
        now_m = time.monotonic()
        if not force:
            prev = self._recent_proof_opens.get(dedupe_id, 0.0)
            if now_m - prev < 2.5:
                return
            self._recent_proof_opens[dedupe_id] = now_m
            if len(self._recent_proof_opens) > 80:
                self._recent_proof_opens = {k: v for k, v in self._recent_proof_opens.items() if now_m - v < 60}

        def _worker():
            img_path, img_b64 = resolve_proof_image_for_request(
                contract_key=key,
                target=str(req.get("target") or "Target"),
                hunter=str(req.get("hunter") or "Hunter"),
                zone=str(req.get("zone") or "Azeroth"),
                reward=int(req.get("reward") or 0),
                api_url=self.api_url,
                custom_dir=self.custom_dir,
            )
            rtxt = format_reward_text(int(req.get("reward") or 0))
            show_trophy_proof_window(
                target=str(req.get("target") or "Target"),
                hunter=str(req.get("hunter") or "Hunter"),
                zone=str(req.get("zone") or "Azeroth"),
                reward_text=rtxt,
                img_b64=img_b64,
                img_path=img_path,
                parent_root=self.root,
            )

        threading.Thread(target=_worker, daemon=True).start()

    def handle_realtime_fulfill(self, ev: dict):
        key = str(ev.get("key") or "")
        p_at = int(ev.get("proofAt") or time.time())
        dedupe_id = f"{key}:{p_at}"
        now_m = time.monotonic()
        if now_m - self._recent_fulfills.get(dedupe_id, 0.0) < 10.0:
            return
        self._recent_fulfills[dedupe_id] = now_m

        def _worker():
            # Wait up to 4.5s for WoW to finish writing the fresh Screenshot() JPEG to disk
            ss_path = None
            for _ in range(18):
                if self.stop_event.is_set():
                    return
                cand = find_latest_screenshot_for_proof(p_at, self.custom_dir)
                if cand and os.path.isfile(cand):
                    try:
                        if os.path.getsize(cand) > 2048:
                            ss_path = cand
                            break
                    except OSError:
                        pass
                time.sleep(0.25)
            if not ss_path:
                return

            cache = load_proof_cache()
            cache_proof_image(
                cache,
                contract_key=key or f"proof_{p_at}",
                target=str(ev.get("target") or "Target"),
                hunter=str(ev.get("doneBy") or "Hunter"),
                zone=str(ev.get("zone") or "Azeroth"),
                reward=int(ev.get("reward") or 0),
                img_path=ss_path,
                crop_x=ev.get("cropX"),
                crop_y=ev.get("cropY"),
                has_plate=bool(ev.get("hasPlate")),
                is_plate=bool(ev.get("isPlate")),
            )

            # Immediately upload live kill proof to Cloudflare API without waiting for Hunter /reload!
            if not ev.get("isDemo") and self.api_url and key:
                b64 = encode_proof_jpeg_b64(
                    ss_path,
                    crop_x=ev.get("cropX"),
                    crop_y=ev.get("cropY"),
                    has_plate=bool(ev.get("hasPlate")),
                    is_plate=bool(ev.get("isPlate")),
                )
                if b64:
                    api_request(self.api_url, "/api/events", {
                        "events": [{
                            "eventId": f"rt_{p_at}_{key}",
                            "type": "FULFILL",
                            "at": p_at,
                            "player": str(ev.get("doneBy") or ""),
                            "data": {
                                "key": key,
                                "victimGUID": str(ev.get("victimGUID") or ""),
                                "doneBy": str(ev.get("doneBy") or ""),
                                "killerLevel": int(ev.get("killerLevel") or 0),
                                "killerClass": str(ev.get("killerClass") or ""),
                                "doneAt": p_at,
                                "proofPhoto": True,
                                "proofImage": b64,
                            },
                        }],
                    })

        threading.Thread(target=_worker, daemon=True).start()

    def chatlog_watch_loop(self):
        """Real-time 1-click listener: tails _forever_\\Logs\\WoWChatLog.txt for silent [BMPROOF|...] & [BMFULFILL|...] tokens."""
        while not self.stop_event.is_set():
            try:
                for log_p in find_wow_chatlog_paths(self.custom_dir):
                    if not os.path.isfile(log_p):
                        continue
                    try:
                        size = os.path.getsize(log_p)
                    except OSError:
                        continue
                    if log_p not in self._chatlog_offsets:
                        # Start at EOF so historical log lines never fire on startup
                        self._chatlog_offsets[log_p] = size
                        continue
                    off = self._chatlog_offsets[log_p]
                    if size < off:
                        off = 0
                    if size > off:
                        try:
                            with open(log_p, "r", encoding="utf-8", errors="ignore") as f:
                                f.seek(off)
                                chunk = f.read()
                                self._chatlog_offsets[log_p] = f.tell()
                        except OSError:
                            continue
                        for line in chunk.splitlines():
                            if "BMPROOF|" in line:
                                req = parse_bmproof_token(line)
                                if req:
                                    self.open_proof_request(req)
                            elif "BMFULFILL|" in line:
                                ev = parse_bmfulfill_token(line)
                                if ev:
                                    self.handle_realtime_fulfill(ev)
            except Exception:
                pass
            self.stop_event.wait(0.30)

    def screenshot_watch_loop(self):
        """
        Zero-reload Screenshot watcher (polls every 0.20s):
          - CAPTURE barcode -> crops & zooms tightly onto the exact targeted character and caches JPEG.
          - OPEN barcode    -> deletes the temporary trigger file immediately and pops open the
                               Always-On-Top Kill Proof Screenshot window in TRUE 1-CLICK (no Ctrl+C)!
        """
        exts = (".jpg", ".jpeg", ".png", ".tga")
        initialized = False
        while not self.stop_event.is_set():
            try:
                for root in discover_wow_forever_roots(self.custom_dir):
                    ss_dir = os.path.join(root, "Screenshots")
                    if not os.path.isdir(ss_dir):
                        continue
                    try:
                        entries = os.listdir(ss_dir)
                    except OSError:
                        continue
                    for fn in entries:
                        if not fn.lower().endswith(exts):
                            continue
                        fp = os.path.join(ss_dir, fn)
                        norm = os.path.normcase(os.path.abspath(fp))
                        if norm in self._seen_screenshots:
                            continue
                        try:
                            st = os.stat(fp)
                            if st.st_size < 4096:
                                continue
                            # Wait briefly so WoW finishes flushing JPEG bytes
                            if (time.time() - st.st_mtime) < 0.18:
                                continue
                        except OSError:
                            continue
                        self._seen_screenshots.add(norm)
                        if not initialized and (time.time() - st.st_mtime) > 120:
                            continue
                        res = decode_any_barcode(fp)
                        if res is None:
                            continue
                        kind, payload = res
                        if kind == "CAPTURE":
                            cx, cy, hp, ip = payload
                            cache = load_proof_cache()
                            cache_proof_image(
                                cache,
                                contract_key="latest#" + str(int(st.st_mtime)),
                                target="Targeted Character",
                                hunter="Bounty Hunter",
                                zone="Azeroth",
                                reward=0,
                                img_path=fp,
                                crop_x=cx,
                                crop_y=cy,
                                has_plate=hp,
                                is_plate=ip,
                            )
                        elif kind == "OPEN":
                            h16, _is_demo = payload
                            # Delete temporary 1-click trigger file immediately so Screenshots folder stays clean!
                            try:
                                os.remove(fp)
                            except OSError:
                                pass
                            cache = load_proof_cache()
                            matched_meta = None
                            for ckey, meta in (cache.get("proofs") or {}).items():
                                if key_hash16(ckey) == h16 and isinstance(meta, dict):
                                    matched_meta = meta
                                    break
                            if matched_meta is None and isinstance(cache.get("latestProof"), dict):
                                matched_meta = cache["latestProof"]
                            if matched_meta:
                                self.open_proof_request({
                                    "key": matched_meta.get("key") or "latest",
                                    "target": matched_meta.get("target") or "Slain Target",
                                    "hunter": matched_meta.get("hunter") or "Bounty Hunter",
                                    "zone": matched_meta.get("zone") or "Azeroth",
                                    "reward": int(matched_meta.get("reward") or 0),
                                    "ts": int(time.time()),
                                }, force=True)
                            else:
                                self.open_proof_request({
                                    "key": "latest",
                                    "target": "Slain Target",
                                    "hunter": "Bounty Hunter",
                                    "zone": "Azeroth",
                                    "reward": 0,
                                    "ts": int(time.time()),
                                }, force=True)
                initialized = True
            except Exception:
                pass
            self.stop_event.wait(0.20)

    def poll_clipboard(self):
        """Hybrid Ctrl+C fallback listener: detects BMPROOF|... tokens on Windows clipboard and pops open Always-On-Top viewer."""
        if self.stop_event.is_set():
            return
        try:
            txt = self.root.clipboard_get()
            if isinstance(txt, str) and txt != self._last_clip and txt.strip().startswith("BMPROOF|"):
                self._last_clip = txt
                req = parse_bmproof_token(txt)
                if req:
                    try:
                        self.root.clipboard_clear()
                        self.root.clipboard_append("")
                        self._last_clip = ""
                    except Exception:
                        pass
                    self.open_proof_request(req)
        except Exception:
            pass
        if not self.stop_event.is_set():
            self.root.after(250, self.poll_clipboard)

    def show_window(self):
        self.root.after(0, lambda: (self.root.deiconify(), self.root.lift(), self.root.focus_force()))
        if not self.updating and (time.monotonic() - self._last_update_check_ts) > 120:
            self.trigger_update_check(manual=False)

    def hide_to_tray(self):
        if self.has_tray:
            self.root.withdraw()
        else:
            self.root.iconify()

    def on_close_window(self):
        if self.has_tray:
            self.root.withdraw()
        else:
            self.quit_app()

    def quit_app(self):
        self.stop_event.set()
        # Immediately mark disconnected in CompanionData.lua (unless restarting right now for an update!)
        if not self.updating:
            try:
                bridge_paths = find_addon_companion_data_paths(self.custom_dir)
                if bridge_paths:
                    write_companion_data_lua(bridge_paths, {
                        "connected": False,
                        "lastSync": 0,
                        "version": VERSION,
                        "server": "",
                        "ackIds": [],
                        "contracts": [],
                        "bountiesOnMe": [],
                        "leaderboard": [],
                    })
            except Exception:
                pass
        if self.tray_icon:
            try:
                self.tray_icon.stop()
            except Exception:
                pass
        if self.mutex_handle and os.name == "nt":
            try:
                ctypes.windll.kernel32.CloseHandle(self.mutex_handle)
                self.mutex_handle = None
            except Exception:
                pass
        self.root.after(0, self.root.destroy)

    def pick_folder(self):
        chosen = self.filedialog.askdirectory(title="Select WoW _forever_\\WTF\\Account folder")
        if chosen:
            self.custom_dir = chosen
            self.trigger_sync()

    def test_overlay(self):
        show_wanted_overlay(
            poster="Vexblade",
            reward_text="25g 00s",
            note="Camped me in Stranglethorn Vale — finish them!",
            duration=7.0,
            parent_root=self.root,
        )

    def trigger_sync(self):
        threading.Thread(target=self.run_one_sync, daemon=True).start()

    def run_one_sync(self):
        # Auto-install (or sync version of) BountyMaster WoW AddOn if missing in discovered _forever_ folders
        try:
            roots = [os.path.normcase(os.path.abspath(r)) for r in discover_wow_forever_roots(self.custom_dir) if _is_valid_wow_forever_root(r)]
            unseen = [r for r in roots if r not in self._addon_checked_roots]
            if unseen:
                for r in unseen:
                    self._addon_checked_roots.add(r)
                def _addon_msg(txt):
                    try:
                        self.root.after(0, lambda: self.lbl_wow.config(text=txt, fg="#f4d37e"))
                    except Exception:
                        pass
                ensure_addon_installed(self.custom_dir, status_cb=_addon_msg)
        except Exception:
            pass

        sv_files = [self.explicit_sv] if self.explicit_sv else find_wow_saved_variables(self.custom_dir)
        last_info = None
        for p in sv_files:
            res = sync_saved_vars_file(
                p, self.api_url, self.seen_alerts,
                show_overlay=True, parent_root=self.root, custom_dir=self.custom_dir,
            )
            if res.get("ok"):
                last_info = res

        # Even if SavedVariables hasn't been created yet (brand-new user!), still fetch live global
        # board and write connected=true + contracts to CompanionData.lua so first WoW login is [ON] & populated!
        if not last_info:
            bridge_paths = find_addon_companion_data_paths(self.custom_dir)
            if bridge_paths:
                now = int(time.time())
                init_contracts = []
                init_lb = []
                init_api_ok = False
                snap = fetch_r2_board_snapshot(DEFAULT_CDN_URL) if DEFAULT_CDN_URL else None
                if isinstance(snap, dict) and snap.get("ok"):
                    init_api_ok = True
                    init_contracts = snap.get("contracts") or []
                    init_lb = snap.get("leaderboard") or []
                elif self.api_url:
                    remote = api_request(self.api_url, "/api/bounties")
                    if isinstance(remote, dict) and remote.get("ok"):
                        init_api_ok = True
                        init_contracts = remote.get("contracts") or []
                        init_lb = remote.get("leaderboard") or []
                wrote = write_companion_data_lua(bridge_paths, {
                    "connected": True,
                    "lastSync": now,
                    "version": VERSION,
                    "server": self.api_url or "local-bridge",
                    "ackIds": [],
                    "contracts": init_contracts,
                    "bountiesOnMe": [],
                    "leaderboard": init_lb,
                })
                if wrote:
                    last_info = {
                        "ok": True,
                        "sv_path": bridge_paths[0],
                        "bridge_written": True,
                        "player": "",
                        "faction": "Unknown",
                        "contracts_in": len(init_contracts),
                        "api_ok": init_api_ok,
                    }

        ts = time.strftime("%H:%M:%S")
        def _update_ui():
            if last_info:
                self.btn_folder.pack_forget()
                self.lbl_status.config(text=f"● CONNECTED & SYNCING  (Last sync: {ts})", fg="#38b27a")
                self.lbl_wow.config(text="WoW: Forever Auto-Detected  (Linked to BountyMaster AddOn)", fg="#38b27a")
                if last_info["player"]:
                    self.lbl_char.config(text=f"Active Character: {last_info['player']} ({last_info['faction']})", fg="#f4d37e")
                else:
                    self.lbl_char.config(text="Active Character: Type /reload in WoW once to sync character", fg="#a69bb0")
                if self.api_url:
                    if last_info["api_ok"]:
                        self.lbl_server.config(text=f"Global API: Online ({last_info['contracts_in']} active global contracts)", fg="#38b27a")
                    else:
                        self.lbl_server.config(text=f"Global API: Retrying {self.api_url}...", fg="#e5a93b")
                else:
                    self.lbl_server.config(text="Global API: Local AddOn Bridge Active (Ready for Cloud URL)", fg="#38b27a")
            else:
                self.btn_folder.pack(side="left", padx=(0, 8))
                self.lbl_status.config(text="WoW: Forever folder not auto-detected", fg="#e5a93b")
                self.lbl_wow.config(text="Click 'Select WoW Folder' and pick your _forever_ folder", fg="#ff8a90")
        try:
            self.root.after(0, _update_ui)
        except Exception:
            pass

    def _snapshot_sv_mtimes(self):
        mtimes = {}
        sv_files = [self.explicit_sv] if self.explicit_sv else find_wow_saved_variables(self.custom_dir)
        for p in sv_files:
            try:
                mtimes[p] = os.path.getmtime(p)
            except OSError:
                pass
        return mtimes

    def sync_loop(self):
        prev_wow = is_wow_running()
        last_mtimes = self._snapshot_sv_mtimes()
        while not self.stop_event.is_set():
            self.run_one_sync()
            last_mtimes = self._snapshot_sv_mtimes()
            prev_wow = is_wow_running()
            target_wait = self.interval if prev_wow else max(self.interval, IDLE_POLL_INTERVAL_SEC)
            elapsed = 0.0
            while elapsed < target_wait and not self.stop_event.is_set():
                step = min(4.0, target_wait - elapsed)
                if self.stop_event.wait(step):
                    return
                elapsed += step
                now_wow = is_wow_running()
                # Wake up IMMEDIATELY when WoW launches so CompanionData.lua is fresh before login!
                if now_wow and not prev_wow:
                    break
                prev_wow = now_wow
                # Wake up IMMEDIATELY when /reload or logout flushes SavedVariables to disk!
                cur_mtimes = self._snapshot_sv_mtimes()
                if cur_mtimes != last_mtimes:
                    break

    def run(self):
        self.root.mainloop()


def acquire_single_instance_mutex():
    if os.name != "nt":
        return None
    try:
        mutex = ctypes.windll.kernel32.CreateMutexW(None, False, "Global\\BountyMasterLiveSyncCompanion")
        if ctypes.windll.kernel32.GetLastError() == 183:
            return False
        return mutex
    except Exception:
        return None


def main():
    parser = argparse.ArgumentParser(description="Bounty Master Open-Source Live Sync Companion")
    parser.add_argument("--api", default=DEFAULT_API_URL, help="Bounty Master Global Sync API URL")
    parser.add_argument("--sv", default="", help="Optional explicit SavedVariables\\BountyMaster.lua path")
    parser.add_argument("--interval", type=int, default=POLL_INTERVAL_SEC, help="Sync interval in seconds")
    parser.add_argument("--once", action="store_true", help="Run a single headless sync pass and exit")
    parser.add_argument("--minimized", action="store_true", help="Start minimized in system tray")
    parser.add_argument("--no-overlay", action="store_true", help="Disable desktop overlay (for headless/testing)")
    parser.add_argument("--test-overlay", action="store_true", help="Preview the WANTED desktop alert overlay")
    parser.add_argument("--test-proof", action="store_true", help="Preview the Always-On-Top Kill Proof Screenshot window")
    args = parser.parse_args()

    if args.test_overlay:
        show_wanted_overlay(
            poster="Vexblade",
            reward_text="25g 00s",
            note="Camped me in Stranglethorn Vale — finish them!",
            duration=7.0,
        )
        time.sleep(7.5)
        return

    if args.test_proof:
        ss = find_newest_wow_screenshot()
        import tkinter as tk
        r = tk.Tk()
        r.withdraw()
        show_trophy_proof_window(
            target="Skullbreaker",
            hunter="Lyra Dawn",
            zone="Stranglethorn Vale",
            reward_text="25g",
            img_path=ss or "",
            parent_root=r,
        )
        def _watch():
            if _active_trophy_win is None or not _active_trophy_win.winfo_exists():
                r.destroy()
            else:
                r.after(200, _watch)
        r.after(400, _watch)
        r.mainloop()
        return

    if args.once:
        seen = set()
        sv_files = [args.sv] if args.sv else find_wow_saved_variables()
        for p in sv_files:
            sync_saved_vars_file(p, args.api, seen, show_overlay=not args.no_overlay, write_addon_bridge=(not args.sv))
        return

    mutex = acquire_single_instance_mutex()
    if mutex is False:
        try:
            ctypes.windll.user32.MessageBoxW(
                0,
                "Bounty Master Live Sync Companion is already running!\n\nLook for the golden Bounty Master icon in your bottom-right Windows System Tray (near the clock).",
                "Bounty Master — Already Running",
                0x40,
            )
        except Exception:
            print("Bounty Master Live Sync Companion is already running.")
        return

    # Install to %LocalAppData%\BountyMaster and create Desktop + Start Menu shortcuts on .exe launch
    ensure_installed_and_shortcuts()

    app = CompanionApp(
        api_url=args.api,
        interval=args.interval,
        explicit_sv=args.sv,
        start_minimized=args.minimized,
        mutex_handle=mutex,
    )
    app.run()


if __name__ == "__main__":
    main()
