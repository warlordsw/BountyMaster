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
import io
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request

VERSION = "1.1.0"
# Updated automatically once your Cloudflare Workers API is deployed
DEFAULT_API_URL = os.environ.get("BM_API_URL", "").strip()
POLL_INTERVAL_SEC = 10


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
        for rel in (
            r"Program Files (x86)\World of Warcraft\_forever_",
            r"Program Files\World of Warcraft\_forever_",
            r"World of Warcraft\_forever_",
            r"Games\World of Warcraft\_forever_",
        ):
            cand = os.path.join(drive + "\\", rel)
            if os.path.isdir(cand):
                roots.append(cand)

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


def load_proof_slot_state() -> dict:
    """Persist rotating 1..20 in-game WoW TGA proof slots."""
    try:
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        p = os.path.join(local_app, "BountyMaster", "proof_slots.json")
        if os.path.isfile(p):
            data = json.load(open(p, "r", encoding="utf-8"))
            if isinstance(data, dict):
                data.setdefault("nextSlot", 1)
                data.setdefault("slots", {})
                return data
    except Exception:
        pass
    return {"nextSlot": 1, "slots": {}, "latestProof": None}


def save_proof_slot_state(state: dict):
    try:
        local_app = os.environ.get("LOCALAPPDATA") or os.path.expanduser("~")
        d = os.path.join(local_app, "BountyMaster")
        os.makedirs(d, exist_ok=True)
        p = os.path.join(d, "proof_slots.json")
        with open(p, "w", encoding="utf-8") as f:
            json.dump(state, f)
    except Exception:
        pass


def find_addon_media_dirs(custom_dir: str = ""):
    out, seen = [], set()
    for root in discover_wow_forever_roots(custom_dir):
        media_dir = os.path.join(root, "Interface", "AddOns", "BountyMaster", "Media")
        if os.path.isdir(media_dir):
            norm = os.path.normcase(os.path.abspath(media_dir))
            if norm not in seen:
                seen.add(norm)
                out.append(media_dir)
    return out


def allocate_and_write_ingame_tga(
    slot_state: dict,
    contract_key: str,
    target: str,
    hunter: str,
    zone: str,
    reward: int,
    custom_dir: str = "",
    img_path: str = "",
    img_b64: str = "",
    crop_x=None,
    crop_y=None,
    has_plate: bool = False,
    is_plate: bool = False,
):
    """
    Write a zoomed 512x256 uncompressed 32-bit RGBA TGA directly into the next
    pre-allocated slot (Media/proof_slot_1..20.tga) so WoW renders it natively in-game!
    """
    media_dirs = find_addon_media_dirs(custom_dir)
    if not media_dirs:
        return None
    try:
        from PIL import Image
        if img_b64:
            im = Image.open(io.BytesIO(base64.b64decode(img_b64))).convert("RGBA")
        elif img_path and os.path.isfile(img_path):
            im = load_zoomed_proof_image(
                img_path, crop_x=crop_x, crop_y=crop_y, has_plate=has_plate, is_plate=is_plate
            ).convert("RGBA")
        else:
            return None
        # WoW requires exact power-of-2 uncompressed 32-bit RGBA TGA (512x256)
        tga_im = im.resize((512, 256), Image.Resampling.LANCZOS)
    except Exception:
        return None

    slot = int(slot_state.get("nextSlot") or 1)
    if slot < 1 or slot > 20:
        slot = 1

    wrote = False
    for mdir in media_dirs:
        dst = os.path.join(mdir, f"proof_slot_{slot}.tga")
        tmp = dst + ".bm.tmp"
        try:
            tga_im.save(tmp, format="TGA", compression=None)
            os.replace(tmp, dst)
            wrote = True
        except OSError:
            if os.path.exists(tmp):
                try:
                    os.remove(tmp)
                except OSError:
                    pass
    if not wrote:
        return None

    slot_state["slots"][contract_key] = slot
    slot_state["nextSlot"] = (slot % 20) + 1
    slot_state["latestProof"] = {
        "key": contract_key,
        "slot": slot,
        "target": target,
        "hunter": hunter,
        "zone": zone,
        "reward": int(reward or 0),
        "at": int(time.time()),
    }
    save_proof_slot_state(slot_state)
    print(f"[Proof] Wrote zoomed 512x256 in-game TGA to proof_slot_{slot}.tga ({target} slain by {hunter})")
    return slot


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


def load_zoomed_proof_image(img_path: str, crop_x=None, crop_y=None, has_plate: bool = False, is_plate: bool = False):
    """
    Crop & zoom tightly onto ONLY the targeted character + their floating Nameplate/Name,
    stripping away WoW chat, action bars, minimap, and quest tracker!
    """
    from PIL import Image
    im = Image.open(img_path).convert("RGB")
    w, h = im.size

    if has_plate and crop_x is not None and crop_y is not None:
        cx = max(0.05, min(0.95, float(crop_x))) * w
        # If coordinate came from Nameplate (above head), shift slightly down; if from direct corpse click, center on character + name above
        y_shift = 0.055 if is_plate else -0.025
        cy = max(0.05, min(0.95, float(crop_y) + y_shift)) * h
        box_w = int(w * 0.24)
        box_h = int(h * 0.30)
    else:
        cx = w * 0.50
        cy = h * 0.48
        box_w = int(w * 0.34)
        box_h = int(h * 0.40)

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
_active_toast_win = None


def show_proof_ready_toast(target: str, hunter: str, zone: str, reward_text: str, img_b64: str = "", img_path: str = "", duration: float = 8.5, parent_root=None):
    """
    Non-intrusive 8.5s clickable toast banner on screen when a kill proof photo arrives:
      - Click banner -> opens the zoomed Kill Proof photo immediately (no /reload wait!)
      - Ignore banner -> fades away gently; photo is already written to WoW's in-game proof_slot_N.tga for next /reload!
    """
    try:
        import tkinter as tk
    except Exception:
        return

    def _build(win):
        global _active_toast_win
        try:
            if _active_toast_win is not None and _active_toast_win.winfo_exists():
                _active_toast_win.destroy()
        except Exception:
            pass
        _active_toast_win = win

        win.overrideredirect(True)
        win.attributes("-topmost", True)
        try:
            win.attributes("-alpha", 0.96)
        except Exception:
            pass
        w, h = 492, 86
        sw = win.winfo_screenwidth()
        x = (sw - w) // 2
        y = 96
        win.geometry(f"{w}x{h}+{x}+{y}")
        win.configure(bg="#f4d37e")

        border = tk.Frame(win, bg="#38b27a", bd=0)
        border.place(x=1, y=1, width=w - 2, height=h - 2)

        inner = tk.Frame(border, bg="#141118", bd=0, cursor="hand2")
        inner.place(x=1, y=1, width=w - 4, height=h - 4)

        tk.Frame(inner, bg="#38b27a", width=4).pack(side="left", fill="y")

        emblem_holder = tk.Frame(inner, bg="#141118", width=52)
        emblem_holder.pack(side="left", fill="y", padx=(8, 4))
        emblem_holder.pack_propagate(False)
        try:
            from PIL import Image, ImageTk
            png = resource_path("bountymaster.png")
            if os.path.isfile(png):
                im = Image.open(png).convert("RGBA").resize((42, 42), Image.Resampling.LANCZOS)
                photo = ImageTk.PhotoImage(im)
                lbl_img = tk.Label(emblem_holder, image=photo, bg="#141118", bd=0, cursor="hand2")
                lbl_img.image = photo
                lbl_img.place(relx=0.5, rely=0.5, anchor="center")
        except Exception:
            pass

        body = tk.Frame(inner, bg="#141118", padx=6, pady=9, cursor="hand2")
        body.pack(side="left", fill="both", expand=True)

        l1 = tk.Label(
            body,
            text="CONTRACT FULFILLED  •  KILL PROOF PHOTO READY!",
            fg="#38b27a",
            bg="#141118",
            font=("Segoe UI", 8, "bold"),
            anchor="w",
            cursor="hand2",
        )
        l1.pack(fill="x")

        l2 = tk.Label(
            body,
            text=f"{target} slain by {hunter}  ({zone} • {reward_text})",
            fg="#f4d37e",
            bg="#141118",
            font=("Segoe UI", 10, "bold"),
            anchor="w",
            cursor="hand2",
        )
        l2.pack(fill="x", pady=(1, 1))

        l3 = tk.Label(
            body,
            text="Click to view photo now  •  or /reload in WoW to view inside the AddOn",
            fg="#b8aec4",
            bg="#141118",
            font=("Segoe UI", 8),
            anchor="w",
            cursor="hand2",
        )
        l3.pack(fill="x")

        def _open_now(_e=None):
            try:
                win.destroy()
            except Exception:
                pass
            show_trophy_proof_window(
                target=target,
                hunter=hunter,
                zone=zone,
                reward_text=reward_text,
                img_b64=img_b64,
                img_path=img_path,
                parent_root=parent_root,
            )

        for widget in (inner, body, l1, l2, l3):
            widget.bind("<Button-1>", _open_now)

        close_lbl = tk.Label(
            inner, text="×", fg="#a69bb0", bg="#141118",
            font=("Segoe UI", 11, "bold"), cursor="hand2", padx=8,
        )
        close_lbl.pack(side="right", anchor="n", pady=3)
        close_lbl.bind("<Button-1>", lambda _e: win.destroy())

        win.after(int(duration * 1000), lambda: win.destroy() if win.winfo_exists() else None)

    if parent_root is not None:
        parent_root.after(0, lambda: _build(tk.Toplevel(parent_root)))
    else:
        def _run():
            r = tk.Tk()
            _build(r)
            r.mainloop()
        threading.Thread(target=_run, daemon=True).start()


def show_trophy_proof_window(target: str, hunter: str, zone: str, reward_text: str, img_b64: str = "", img_path: str = "", parent_root=None):
    """Display an Obsidian & Gold 'YOUR BOUNTY WAS FULFILLED' window with the zoomed corpse screenshot (never stacks multiple windows!)."""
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
        win.title(f"Bounty Master — Kill Proof: {target} Slain!")
        win.geometry("820x572")
        win.resizable(False, False)
        win.configure(bg="#0f0c14")
        win.attributes("-topmost", True)
        win.after(1500, lambda: win.attributes("-topmost", False))

        ico = resource_path("bountymaster.ico")
        if os.path.isfile(ico):
            try:
                win.iconbitmap(ico)
            except Exception:
                pass

        # Header
        hdr = tk.Frame(win, bg="#1b1420", height=64)
        hdr.pack(fill="x")
        hdr.pack_propagate(False)
        tk.Frame(win, bg="#d4a84b", height=2).pack(fill="x")

        tk.Label(
            hdr,
            text="CONTRACT FULFILLED  •  VERIFIED CORPSE PROOF PHOTO",
            fg="#38b27a",
            bg="#1b1420",
            font=("Segoe UI", 9, "bold"),
        ).place(x=18, y=9)

        tk.Label(
            hdr,
            text=f"{target}  slain by  {hunter}   ({zone}  •  {reward_text})",
            fg="#f4d37e",
            bg="#1b1420",
            font=("Segoe UI", 13, "bold"),
        ).place(x=18, y=28)

        # Framed Screenshot Canvas
        frame_border = tk.Frame(win, bg="#d4a84b", padx=2, pady=2)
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
                text="Screenshot preview unavailable",
                fg="#a69bb0",
                bg="#08060a",
                font=("Segoe UI", 11),
            ).place(relx=0.5, rely=0.5, anchor="center")

        # Footer
        foot = tk.Frame(win, bg="#0f0c14")
        foot.pack(fill="x", padx=18, pady=(0, 12))

        tk.Label(
            foot,
            text="No manual approval needed — open any Mailbox in WoW to pay the hunter in 1 click!",
            fg="#a69bb0",
            bg="#0f0c14",
            font=("Segoe UI", 9),
        ).pack(side="left")

        tk.Button(
            foot,
            text="Close",
            command=win.destroy,
            bg="#d4a84b",
            fg="#140f08",
            font=("Segoe UI", 9, "bold"),
            relief="flat",
            padx=18,
            pady=6,
            cursor="hand2",
        ).pack(side="right")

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

        desktop = os.path.join(os.path.expanduser("~"), "Desktop")
        start_menu = os.path.join(
            os.environ.get("APPDATA", ""),
            r"Microsoft\Windows\Start Menu\Programs",
        )
        shortcuts = []
        if os.path.isdir(desktop):
            shortcuts.append(os.path.join(desktop, "Bounty Master Live Sync.lnk"))
        if os.path.isdir(start_menu):
            shortcuts.append(os.path.join(start_menu, "Bounty Master Live Sync.lnk"))

        ps_lines = ["$ws = New-Object -ComObject WScript.Shell"]
        for lnk in shortcuts:
            esc_lnk = lnk.replace("'", "''")
            esc_exe = installed_exe.replace("'", "''")
            esc_dir = install_dir.replace("'", "''")
            esc_ico = installed_ico.replace("'", "''")
            ps_lines.append(
                f"$s = $ws.CreateShortcut('{esc_lnk}');"
                f"$s.TargetPath = '{esc_exe}';"
                f"$s.WorkingDirectory = '{esc_dir}';"
                f"$s.IconLocation = '{esc_ico}';"
                f"$s.Description = 'Bounty Master Live Sync Companion for WoW: Forever';"
                f"$s.Save()"
            )
        if len(ps_lines) > 1:
            flags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
            subprocess.run(
                ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", "\n".join(ps_lines)],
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

    # Auto-attach real WoW corpse proof screenshot to FULFILL events & write DEMO_PROOF straight into in-game TGA slots!
    slot_state = load_proof_slot_state()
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
                        slot = allocate_and_write_ingame_tga(
                            slot_state,
                            contract_key=str(ev_data.get("key") or ("demo#" + aid)),
                            target=str(ev_data.get("target") or "Target"),
                            hunter=str(ev_data.get("doneBy") or "Hunter"),
                            zone=str(ev_data.get("zone") or "Azeroth"),
                            reward=int(ev_data.get("reward") or 0),
                            custom_dir=custom_dir,
                            img_path=ss_path,
                            crop_x=ev_data.get("cropX"),
                            crop_y=ev_data.get("cropY"),
                            has_plate=bool(ev_data.get("hasPlate")),
                            is_plate=bool(ev_data.get("isPlate")),
                        )
                        if show_overlay and slot:
                            copper = int(ev_data.get("reward") or 0)
                            rtxt = f"{copper // 10000}g" if copper >= 10000 else "2x REP"
                            b64 = encode_proof_jpeg_b64(
                                ss_path,
                                crop_x=ev_data.get("cropX"),
                                crop_y=ev_data.get("cropY"),
                                has_plate=bool(ev_data.get("hasPlate")),
                                is_plate=bool(ev_data.get("isPlate")),
                            )
                            show_proof_ready_toast(
                                target=str(ev_data.get("target") or "Target"),
                                hunter=str(ev_data.get("doneBy") or "Hunter"),
                                zone=str(ev_data.get("zone") or "Azeroth"),
                                reward_text=rtxt,
                                img_b64=b64,
                                parent_root=parent_root,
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
        events_for_api.append(ev)
    if seen_dirty:
        save_seen_state(seen_alerts)

    if api_url:
        if events_for_api:
            push_res = api_request(api_url, "/api/events", {"events": events_for_api})
            if isinstance(push_res, dict) and push_res.get("ok"):
                info["pushed"] = len(events_for_api)
                for aid in push_res.get("ackIds") or []:
                    s_aid = str(aid)
                    if s_aid and s_aid not in existing_acks:
                        existing_acks.add(s_aid)
                        new_acks.append(s_aid)
                print(f"[Sync] Pushed {len(events_for_api)} event(s) to global server.")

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
                    copper = int(b.get("reward") or 0)
                    rtxt = f"{copper // 10000}g" if copper >= 10000 else "2x REP"
                    if show_overlay:
                        show_wanted_overlay(
                            poster=str(b.get("poster") or "Rival"),
                            reward_text=rtxt,
                            note=str(b.get("note") or ""),
                            parent_root=parent_root,
                        )

            # Write fulfilled proof photos into WoW's in-game TGA slots (1..20) AND show a 1-click toast!
            for pr in fulfilled_proofs:
                pkey = "proof:" + str(pr.get("key") or "")
                if pkey != "proof:" and pkey not in seen_alerts and pr.get("proofImage"):
                    seen_alerts.add(pkey)
                    save_seen_state(seen_alerts)
                    allocate_and_write_ingame_tga(
                        slot_state,
                        contract_key=str(pr.get("key") or ""),
                        target=str(pr.get("target") or "Target"),
                        hunter=str(pr.get("doneBy") or "Hunter"),
                        zone=str(pr.get("zone") or "Azeroth"),
                        reward=int(pr.get("reward") or 0),
                        custom_dir=custom_dir,
                        img_b64=str(pr.get("proofImage")),
                    )
                    if show_overlay:
                        copper = int(pr.get("reward") or 0)
                        rtxt = f"{copper // 10000}g" if copper >= 10000 else "2x REP"
                        show_proof_ready_toast(
                            target=str(pr.get("target") or "Target"),
                            hunter=str(pr.get("doneBy") or "Hunter"),
                            zone=str(pr.get("zone") or "Azeroth"),
                            reward_text=rtxt,
                            img_b64=str(pr.get("proofImage")),
                            parent_root=parent_root,
                        )

    now = int(time.time())
    # Primary Raider.IO-style bridge: write Interface\AddOns\BountyMaster\Core\CompanionData.lua
    # WoW NEVER overwrites addon .lua files during /reload, so connected=true & proofSlots persist reliably!
    if write_addon_bridge:
        bridge_paths = find_addon_companion_data_paths(custom_dir)
        if bridge_paths:
            bridge_payload = {
                "connected": True,
                "lastSync": now,
                "version": VERSION,
                "server": api_url or "local-bridge",
                "ackIds": new_acks[-200:],
                "contracts": inbound_contracts,
                "bountiesOnMe": bounties_on_me,
                "leaderboard": inbound_lb,
                "proofSlots": slot_state.get("slots") or {},
                "latestProof": slot_state.get("latestProof"),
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
    def __init__(self, api_url: str, interval: int, explicit_sv: str = "", start_minimized: bool = False):
        import tkinter as tk
        from tkinter import filedialog

        self.tk = tk
        self.filedialog = filedialog
        self.api_url = api_url
        self.interval = max(4, interval)
        self.explicit_sv = explicit_sv
        self.custom_dir = ""
        self.seen_alerts = load_seen_state()
        self.stop_event = threading.Event()
        self.tray_icon = None
        self.has_tray = False

        self.root = tk.Tk()
        self.root.title(f"Bounty Master — Live Sync Companion v{VERSION}")
        self.root.geometry("500x366")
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

        # Status Card
        card = tk.Frame(self.root, bg="#17121d", highlightbackground="#5e4920", highlightthickness=1)
        card.pack(fill="x", padx=18, pady=(16, 10))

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
            text="Tip: Leave running silently in your bottom-right System Tray.\nIn WoW, type /reload once to see [ON] Live Sync & unlock Cross-Faction 2x Rep!",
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

        self.root.protocol("WM_DELETE_WINDOW", self.on_close_window)
        self.setup_tray()
        if start_minimized and self.has_tray:
            self.root.withdraw()

        threading.Thread(target=self.sync_loop, daemon=True).start()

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
                pystray.MenuItem("Sync Now", lambda _i, _m: self.trigger_sync()),
                pystray.Menu.SEPARATOR,
                pystray.MenuItem("Quit Companion", lambda _i, _m: self.quit_app()),
            )
            self.tray_icon = pystray.Icon("BountyMaster", img, f"Bounty Master Live Sync v{VERSION}", menu)
            threading.Thread(target=self.tray_icon.run, daemon=True).start()
            self.has_tray = True
        except Exception:
            self.has_tray = False

    def show_window(self):
        self.root.after(0, lambda: (self.root.deiconify(), self.root.lift(), self.root.focus_force()))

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
        # Immediately mark disconnected in CompanionData.lua so WoW reflects [OFF] on /reload!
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
        sv_files = [self.explicit_sv] if self.explicit_sv else find_wow_saved_variables(self.custom_dir)
        last_info = None
        for p in sv_files:
            res = sync_saved_vars_file(
                p, self.api_url, self.seen_alerts,
                show_overlay=True, parent_root=self.root, custom_dir=self.custom_dir,
            )
            if res.get("ok"):
                last_info = res

        # Even if SavedVariables hasn't been created yet, still write connected=true to CompanionData.lua
        if not last_info:
            bridge_paths = find_addon_companion_data_paths(self.custom_dir)
            if bridge_paths:
                now = int(time.time())
                wrote = write_companion_data_lua(bridge_paths, {
                    "connected": True,
                    "lastSync": now,
                    "version": VERSION,
                    "server": self.api_url or "local-bridge",
                    "ackIds": [],
                    "contracts": [],
                    "bountiesOnMe": [],
                    "leaderboard": [],
                })
                if wrote:
                    last_info = {"ok": True, "sv_path": bridge_paths[0], "bridge_written": True, "player": "", "faction": "Unknown", "contracts_in": 0, "api_ok": False}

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

    def sync_loop(self):
        while not self.stop_event.is_set():
            self.run_one_sync()
            self.stop_event.wait(self.interval)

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
    )
    app.run()


if __name__ == "__main__":
    main()
