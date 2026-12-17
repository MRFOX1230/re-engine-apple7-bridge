#!/usr/bin/env python3
"""Safely auto-configure Steam LaunchOptions & NotProton runner for RE Engine titles on Apple7."""
from __future__ import annotations

import glob
import os
import pathlib
import re
import shutil
import sys

TARGET_APPIDS = ("4003800", "3357650", "3764200")
DEFAULT_LAUNCH_OPTS = (
    "NOTPROTON_D3DMETAL_APPLE7=1 WINEMSYNC=1 D3DM_ENABLE_METALFX=1 "
    "CX_GRAPHICS_BACKEND=d3dmetal %command%"
)


def runner_supports_d3dmetal(
    target_home: pathlib.Path, compat_dir: pathlib.Path, runner_name: str
) -> bool:
    runner_dir = compat_dir / runner_name
    if not runner_dir.is_dir():
        return False
    if runner_name.startswith("notproton-fex-rosetta-") or runner_name.startswith("notproton-26"):
        return True
    if runner_name.startswith("notproton-fex-"):
        build_file = runner_dir / "build"
        if build_file.is_file():
            build = build_file.read_text(encoding="utf-8", errors="ignore").strip()
            arm64_gptk = (
                target_home
                / "Library/Application Support/notproton/runners"
                / f"crossover-{build}"
                / "CrossOver/lib/apple_gptk/wine/aarch64-unix"
            )
            return arm64_gptk.is_dir()
    return False


def detect_best_runner(target_home: pathlib.Path, steam_dir: pathlib.Path) -> str | None:
    compat_dir = steam_dir / "compatibilitytools.d"
    if not compat_dir.is_dir():
        return None
    fex_arm64 = sorted(
        (
            p.name
            for p in compat_dir.glob("notproton-fex-[0-9]*")
            if runner_supports_d3dmetal(target_home, compat_dir, p.name)
        ),
        reverse=True,
    )
    if fex_arm64:
        return fex_arm64[0]
    rosetta_4x = sorted(
        (p.name for p in compat_dir.glob("notproton-fex-rosetta-*") if p.is_dir()),
        reverse=True,
    )
    if rosetta_4x:
        return rosetta_4x[0]
    if (compat_dir / "notproton-26.3").is_dir():
        return "notproton-26.3"
    any_np = sorted(p.name for p in compat_dir.glob("notproton-*") if p.is_dir())
    return any_np[0] if any_np else None


def find_subblock_span(text: str, parent_key: str, child_key: str) -> tuple[int, int, str] | None:
    """Locate `"child_key" { ... }` directly inside `"parent_key" { ... }`.

    Returns (open_brace_idx, close_brace_idx, child_indent) or None.
    """
    token_re = re.compile(r'"([^"\\]*(?:\\.[^"\\]*)*)"|\{|\}')
    pos = 0
    n = len(text)

    # Scan for parent_key followed immediately by '{'
    while pos < n:
        m = token_re.search(text, pos)
        if not m:
            return None
        tok = m.group(0)
        pos = m.end()
        if tok.startswith('"') and m.group(1).lower() == parent_key.lower():
            # Look at next token; must be '{' (meaning block, not key-value pair)
            m2 = token_re.search(text, pos)
            if not m2:
                return None
            if m2.group(0) != "{":
                pos = m2.end()
                continue

            parent_depth = 1
            p = m2.end()
            last_str: str | None = None
            last_str_start = 0
            while p < n and parent_depth > 0:
                tm = token_re.search(text, p)
                if not tm:
                    return None
                t = tm.group(0)
                if t == "{":
                    if parent_depth == 1 and last_str == child_key:
                        # Found child_key block at depth 1 of parent_key!
                        open_idx = tm.start()
                        line_start = text.rfind("\n", 0, last_str_start) + 1
                        indent = text[line_start:last_str_start]
                        c_depth = 1
                        cp = tm.end()
                        while cp < n and c_depth > 0:
                            cm = token_re.search(text, cp)
                            if not cm:
                                return None
                            if cm.group(0) == "{":
                                c_depth += 1
                            elif cm.group(0) == "}":
                                c_depth -= 1
                                if c_depth == 0:
                                    return (open_idx, cm.start(), indent)
                            cp = cm.end()
                        return None
                    parent_depth += 1
                    last_str = None
                elif t == "}":
                    parent_depth -= 1
                    last_str = None
                else:
                    if parent_depth == 1:
                        # Check if this string is key or value by checking next token
                        nm = token_re.search(text, tm.end())
                        if nm and nm.group(0) == "{":
                            last_str = tm.group(1)
                            last_str_start = tm.start()
                            p = tm.end()
                            continue
                        elif nm and nm.group(0).startswith('"'):
                            # Key-value pair at depth 1; skip value token too
                            last_str = None
                            p = nm.end()
                            continue
                    last_str = None
                p = tm.end()
    return None


def backup_once(path: pathlib.Path) -> None:
    bak = path.with_name(path.name + ".re-apple7-bak")
    if not bak.exists():
        shutil.copy2(path, bak)


def patch_localconfig(vdf_path: pathlib.Path, enable: bool) -> list[str]:
    text = vdf_path.read_text(encoding="utf-8", errors="surrogateescape")
    orig = text
    touched: list[str] = []

    for appid in TARGET_APPIDS:
        span = find_subblock_span(text, "apps", appid)
        if not span:
            continue
        open_idx, close_idx, indent = span
        block = text[open_idx:close_idx]
        lo_re = re.compile(r'^([ \t]*"LaunchOptions"[ \t]*")([^"]*)(")', re.MULTILINE)
        m = lo_re.search(block)

        if enable:
            if m:
                cur = m.group(2)
                if "NOTPROTON_D3DMETAL_APPLE7=1" not in cur:
                    cleaned = re.sub(r"\bNOTPROTON_UE_MESH_BRIDGE=\S+\s*", "", cur).strip()
                    if "%command%" not in cleaned:
                        cleaned = (cleaned + " %command%").strip()
                    new_opts = f"NOTPROTON_D3DMETAL_APPLE7=1 {cleaned}".strip()
                    block = block[: m.start(2)] + new_opts + block[m.end(2) :]
                    touched.append(appid)
            else:
                inner_indent = indent + "\t"
                insert = f'\n{inner_indent}"LaunchOptions"\t\t"{DEFAULT_LAUNCH_OPTS}"'
                block = "{" + insert + block[1:]
                touched.append(appid)
        else:
            if m and "NOTPROTON_D3DMETAL_APPLE7=" in m.group(2):
                new_opts = re.sub(r"\bNOTPROTON_D3DMETAL_APPLE7=\S+\s*", "", m.group(2)).strip()
                block = block[: m.start(2)] + new_opts + block[m.end(2) :]
                touched.append(appid)

        text = text[:open_idx] + block + text[close_idx:]

    if text != orig:
        backup_once(vdf_path)
        vdf_path.write_text(text, encoding="utf-8", errors="surrogateescape")
    return touched


def patch_compat_mapping(
    target_home: pathlib.Path, steam_dir: pathlib.Path, config_vdf: pathlib.Path, runner: str
) -> list[str]:
    if not config_vdf.is_file():
        return []
    compat_dir = steam_dir / "compatibilitytools.d"
    text = config_vdf.read_text(encoding="utf-8", errors="surrogateescape")
    orig = text
    touched: list[str] = []

    for appid in TARGET_APPIDS:
        span = find_subblock_span(text, "CompatToolMapping", appid)
        if not span:
            continue
        open_idx, close_idx, _ = span
        block = text[open_idx:close_idx]
        name_re = re.compile(r'^([ \t]*"name"[ \t]*")([^"]*)(")', re.MULTILINE)
        m = name_re.search(block)
        if m:
            cur_runner = m.group(2)
            # Preserve the user's explicit runner choice if it already supports D3DMetal
            if cur_runner and runner_supports_d3dmetal(target_home, compat_dir, cur_runner):
                continue
            if cur_runner != runner:
                block = block[: m.start(2)] + runner + block[m.end(2) :]
                text = text[:open_idx] + block + text[close_idx:]
                touched.append(appid)

    if text != orig:
        backup_once(config_vdf)
        config_vdf.write_text(text, encoding="utf-8", errors="surrogateescape")
    return touched


def main() -> int:
    mode = sys.argv[1] if len(sys.argv) > 1 else "enable"
    target_home = pathlib.Path(os.environ.get("TARGET_USER_HOME", str(pathlib.Path.home())))
    steam_dir = target_home / "Library/Application Support/Steam"
    if not steam_dir.is_dir():
        print("[i] Steam directory not found; skipping Steam auto-configuration.")
        return 0

    enable = mode != "disable"
    runner = detect_best_runner(target_home, steam_dir) if enable else None

    all_apps: set[str] = set()
    for vdf_str in glob.glob(str(steam_dir / "userdata/*/config/localconfig.vdf")):
        all_apps.update(patch_localconfig(pathlib.Path(vdf_str), enable=enable))

    mapped: list[str] = []
    if enable and runner and runner.startswith("notproton-fex-"):
        mapped = patch_compat_mapping(target_home, steam_dir, steam_dir / "config/config.vdf", runner)

    if enable:
        if all_apps or mapped:
            print(
                f"[+] Auto-configured Steam RE Engine titles: "
                f"apps={sorted(all_apps)} runner={runner or 'unchanged'}"
            )
        else:
            print("[i] RE Engine titles already configured in Steam (or not yet launched once).")
    else:
        if all_apps:
            print(f"[-] Removed NOTPROTON_D3DMETAL_APPLE7 from Steam apps: {sorted(all_apps)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
