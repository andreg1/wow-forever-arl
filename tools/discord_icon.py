#!/usr/bin/env python3
"""`make icon`: the addon's icon from the guild's Discord server icon, and a patch release with it.

  python3 tools/discord_icon.py [--guild <server id>] [--invite <code or link>] [--no-release] [--notes file.md]
                                [--out file.tga]

1. Finds the server's icon:
   * in the local caches of any Discord-family client on this machine (Discord, Canary, PTB, Vesktop,
     Equibop, Legcord/ArmCord; native and Flatpak on Linux, %APPDATA% on Windows, Application Support
     on macOS): the newest cached https://cdn.discordapp.com/icons/<server id>/<hash> entry. Only those
     image entries are read: nothing else, never a login token;
   * else, with an invite (--invite / DISCORD_INVITE), Discord's public invite endpoint
     (https://discord.com/api/v10/invites/<code>, no login) gives the server's id and icon hash.
   With the id and hash, the icon comes from Discord's public CDN at 256 px; offline, the cached picture.
2. Crops it to a centred square, resizes it to 64 x 64 (WoW wants power-of-two textures) and writes
   ARLExtensions/Media/Icon.tga (32-bit, uncompressed, origin bottom left), which every toc's
   IconTexture and the /arl window's title band show.
3. If the picture changed (and not --no-release): `make patch`, a commit, `git pull --rebase`, a push of
   main and of the tag v<version>, and `gh release create` with player-word notes, as AGENTS.md's
   release steps say.

The server id is in tools/discord-guild.txt (Discord: Developer Mode, right-click the server, Copy
Server ID), or --guild / DISCORD_GUILD. Needs Pillow (python3-pillow) to read the icon (WebP/PNG/GIF).
"""
import argparse
import glob
import json
import os
import re
import struct
import subprocess
import sys
import urllib.request
from io import BytesIO

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SIZE = 64
OUT = os.path.join(ROOT, "ARLExtensions", "Media", "Icon.tga")
GUILD_FILE = os.path.join(ROOT, "tools", "discord-guild.txt")
API = "https://discord.com/api/v10/invites/{code}"
CDN = "https://cdn.discordapp.com/icons/{guild}/{icon}.png?size=256"
UA = "ARLExtensions-icon/1.0"
EOF_MAGIC = struct.pack("<Q", 0xF4FA6F45970D41D8)  # Chromium simple cache: end of a stream
SIGNATURES = (b"RIFF", b"\x89PNG", b"GIF8", b"\xff\xd8\xff")
# Each client's profile folder, relative to the platform's config folder; the HTTP cache is Cache/Cache_Data.
CLIENTS = ["discord", "discordcanary", "discordptb", "vesktop/sessionData", "Vesktop/sessionData",
           "equibop/sessionData", "legcord", "ArmCord"]


def config_dirs():
    home = os.path.expanduser("~")
    dirs = []
    if sys.platform.startswith("win"):
        dirs += [os.environ.get("APPDATA", ""), os.environ.get("LOCALAPPDATA", "")]
    elif sys.platform == "darwin":
        dirs.append(os.path.join(home, "Library", "Application Support"))
    else:
        dirs.append(os.environ.get("XDG_CONFIG_HOME") or os.path.join(home, ".config"))
        for app in ("com.discordapp.Discord", "com.discordapp.DiscordCanary", "dev.vencord.Vesktop",
                    "io.github.equibop.Equibop", "app.legcord.Legcord"):
            dirs.append(os.path.join(home, ".var", "app", app, "config"))
    return [d for d in dirs if d and os.path.isdir(d)]


def cache_dirs():
    out = []
    for base in config_dirs():
        for client in CLIENTS:
            d = os.path.join(base, client, "Cache", "Cache_Data")
            if os.path.isdir(d):
                out.append(d)
    return out


def cached_icon(guild):
    """The newest cached icon of the server: (hash, image bytes) or (None, None)."""
    key = re.compile(rb"cdn\.discordapp\.com/icons/" + guild.encode() + rb"/(a?_?[0-9a-f]{32})\.")
    best = None  # (mtime, size, hash, body)
    for d in cache_dirs():
        for f in glob.glob(os.path.join(d, "*_0")):
            try:
                with open(f, "rb") as fh:
                    head = fh.read(1024)
                    m = key.search(head)
                    if not m:
                        continue
                    data = head + fh.read()
            except OSError:
                continue
            start = min((i for i in (data.find(s, m.end()) for s in SIGNATURES) if i >= 0), default=-1)
            if start < 0:
                continue
            body = data[start:]
            end = body.find(EOF_MAGIC)
            if end > 0:
                body = body[:end]
            mtime = os.path.getmtime(f)
            cand = (mtime, len(body), m.group(1).decode(), body)
            if best is None or cand[:2] > best[:2]:
                best = cand
    if not best:
        return None, None
    return best[2], best[3]


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=20) as r:
        return r.read()


def invite_code(text):
    m = re.search(r"(?:discord(?:app)?\.com/invite/|discord\.gg/)([A-Za-z0-9-]+)", text)
    return m.group(1) if m else text.strip()


def to_tga(image_bytes, path):
    from PIL import Image

    im = Image.open(BytesIO(image_bytes))
    im.seek(0)
    im = im.convert("RGBA")
    w, h = im.size
    side = min(w, h)
    left, top = (w - side) // 2, (h - side) // 2
    im = im.crop((left, top, left + side, top + side)).resize((SIZE, SIZE), Image.LANCZOS)
    rgba = im.tobytes()
    body = bytearray()
    for y in range(SIZE - 1, -1, -1):  # TGA: bottom row first
        row = rgba[y * SIZE * 4:(y + 1) * SIZE * 4]
        for x in range(SIZE):
            r, g, b, a = row[x * 4:x * 4 + 4]
            body += bytes((b, g, r, a))
    data = struct.pack("<BBBHHBHHHHBB", 0, 0, 2, 0, 0, 0, 0, 0, SIZE, SIZE, 32, 8) + bytes(body)
    old = open(path, "rb").read() if os.path.exists(path) else None
    if old == data:
        return False
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(data)
    return True


def run(*cmd, check=True, capture=False):
    print("+ " + " ".join(cmd))
    return subprocess.run(cmd, cwd=ROOT, check=check, text=True, capture_output=capture)


def version():
    with open(os.path.join(ROOT, "ARLExtensions", "ARLExtensions.toc"), encoding="utf-8") as f:
        m = re.search(r"^## Version: ([0-9.]+)", f.read(), re.M)
    return m.group(1)


def release(notes_file=None):
    make = os.environ.get("MAKE", "make")
    run("git", "pull", "--rebase", "--autostash")
    run(make, "--no-print-directory", "patch")
    v = version()
    run("git", "add", "-A", "ARLExtensions", "tools")
    for toc in glob.glob(os.path.join(ROOT, "ARLE*", "*.toc")):
        run("git", "add", os.path.relpath(toc, ROOT))
    run("git", "commit", "-m", "The addon's icon follows the guild's Discord server icon (%s)\n\n"
        "Made by make icon (tools/discord_icon.py).\n\n"
        "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" % v)
    run("git", "pull", "--rebase")
    run("git", "push", "origin", "HEAD")
    sha = run("git", "rev-parse", "HEAD", capture=True).stdout.strip()
    run("git", "tag", "v" + v, sha)
    run("git", "push", "origin", "v" + v)
    notes = notes_file
    if not notes:
        notes = os.path.join(ROOT, "dist", "notes-%s.md" % v)
        with open(notes, "w", encoding="utf-8") as f:
            f.write("**Install:** extract into your `Interface\\AddOns` folder, replacing the old ARL folders. "
                    "**Restart the game client** to see the new icon (the game reads addon icons at start).\n\n"
                    "**Changed**\n- ARL's icon in the addon list and in the `/arl` window is our guild's Discord "
                    "server icon again: it changed on Discord.\n")
    run("gh", "release", "create", "v" + v, os.path.join("dist", "ARLExtensions-%s.zip" % v), "--verify-tag",
        "--title", "ARL Extensions " + v, "--notes-file", notes)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--guild", default=os.environ.get("DISCORD_GUILD", ""))
    ap.add_argument("--invite", default=os.environ.get("DISCORD_INVITE", ""))
    ap.add_argument("--out", default=OUT)
    ap.add_argument("--no-release", action="store_true")
    ap.add_argument("--notes", default=os.environ.get("ICON_NOTES", ""),
                    help="release notes file (default: a line about the new icon)")
    a = ap.parse_args()
    guild = a.guild.strip()
    if not guild and os.path.exists(GUILD_FILE):
        guild = open(GUILD_FILE, encoding="utf-8").read().strip()
    icon, image = (None, None)
    if guild:
        icon, image = cached_icon(guild)
        print("cached icon of server %s: %s" % (guild, icon or "none found in %d client caches" % len(cache_dirs())))
    if a.invite:
        info = json.loads(fetch(API.format(code=invite_code(a.invite))))
        g = info.get("guild") or {}
        guild, icon = g.get("id") or guild, g.get("icon") or icon
        print("invite: server %s (%s), icon %s" % (g.get("name", "?"), guild, icon))
    if not guild:
        sys.exit("no server id: put it in tools/discord-guild.txt, or pass DISCORD_GUILD= / DISCORD_INVITE=")
    if not icon:
        sys.exit("no icon for server %s: open the server once in a Discord client here, or pass DISCORD_INVITE="
                 % guild)
    try:
        image = fetch(CDN.format(guild=guild, icon=icon))
        print("downloaded the icon at 256 px")
    except Exception as e:  # offline: the cached picture
        if not image:
            sys.exit("couldn't download the icon (%s) and none is cached" % e)
        print("offline: using the cached picture (%s)" % e)
    if not to_tga(image, a.out):
        print("%s is already this icon: nothing to release" % os.path.relpath(a.out, ROOT))
        return
    print("wrote %s" % os.path.relpath(a.out, ROOT))
    if a.no_release:
        return
    release(a.notes or None)


if __name__ == "__main__":
    main()
