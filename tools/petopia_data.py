#!/usr/bin/env python3
"""Build ARLE_QoL/PetHelper/Data.lua from Petopia's Forever pages.

Petopia (https://www.wow-petopia.com/forever/) lists every hunter pet ability,
its ranks (pet level, training points) and the wild beasts that teach each
rank. Its pages say "All rights reserved"; the data is copied into ARL by the
user's choice (2026-12-21), with Petopia credited in the file it writes.

    python tools/petopia_data.py            fetch the pages and write Data.lua
    python tools/petopia_data.py <dir>      read abilities.html and fam_<id>.html from <dir>

Standard library only. Run it again when Petopia updates its pages.
"""
import datetime
import html
import os
import re
import sys
import urllib.request

BASE = "https://www.wow-petopia.com/forever/"
FAMILIES = [
    "bat", "bear", "birdofprey", "boar", "carrionbird", "cat", "corehound", "crab", "crocolisk", "fox",
    "gorilla", "hyena", "raptor", "scorpid", "spider", "tallstrider", "turtle", "windserpent", "wolf",
]
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "ARLE_QoL", "PetHelper", "Data.lua")


def fetch(page, cache):
    if cache:
        name = page.replace("family.php?id=", "fam_").replace(".php", "") + ".html"
        with open(os.path.join(cache, name), encoding="utf-8") as f:
            return f.read()
    req = urllib.request.Request(BASE + page, headers={"User-Agent": "Mozilla/5.0 (ARL data build)"})
    with urllib.request.urlopen(req, timeout=60) as r:
        return r.read().decode("utf-8")


def text(s):
    s = re.sub(r"<[^>]+>", "", s)
    return re.sub(r"\s+", " ", html.unescape(s)).strip()


def key(s):
    return re.sub(r"[^a-z]", "", s.lower())


def icon(src):
    m = re.search(r"/icons/([\w\-]+)\.\w+", src or "")
    return m.group(1) if m else None


def lua(v, indent=""):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(v)
    if isinstance(v, str):
        return '"' + v.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
    if isinstance(v, list):
        if all(isinstance(x, (int, str)) for x in v):
            return "{ " + ", ".join(lua(x) for x in v) + " }" if v else "{}"
        inner = indent + "  "
        return "{\n" + "".join(inner + lua(x, inner) + ",\n" for x in v) + indent + "}"
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if x is None:
                continue
            ks = k if isinstance(k, str) and re.fullmatch(r"[A-Za-z_]\w*", k) else "[" + lua(k) + "]"
            parts.append(ks + " = " + lua(x, indent))
        one = "{ " + ", ".join(parts) + " }"
        if len(one) < 110 and "\n" not in one:
            return one
        inner = indent + "  "
        out = []
        for k, x in v.items():
            if x is None:
                continue
            ks = k if isinstance(k, str) and re.fullmatch(r"[A-Za-z_]\w*", k) else "[" + lua(k) + "]"
            out.append(inner + ks + " = " + lua(x, inner) + ",\n")
        return "{\n" + "".join(out) + indent + "}"
    raise TypeError(type(v))


def parse_abilities(h):
    abilities, beasts = {}, {}
    order = []
    levels = {}  # "dismember5" -> 40, from the "Pet Level / Abilities" table at the top
    for row in re.finditer(r"<tr><td>(\d+)</td><td>(.*?)</td></tr>", h, re.S):
        for a in re.findall(r"href='#([^']+)'", row.group(2)):
            levels[key(a) + re.sub(r"\D", "", a)] = int(row.group(1))
    heads = list(re.finditer(r"<h3 class='guide_heading[^']*' id='([^']+)'>(.*?)</h3>", h, re.S))
    for n, m in enumerate(heads):
        end = heads[n + 1].start() if n + 1 < len(heads) else len(h)
        body = h[m.end():end]
        head = m.group(2)
        k = key(m.group(1))
        name = text(re.sub(r"<div class='abilityrankstats.*?</div>|<div class='abilitymaindesc.*?</div>", "", head, flags=re.S))
        cost = re.search(r"<div class='abilityrankstats[^']*'>(.*?)</div>", head, re.S)
        desc = re.search(r"<div class='abilitymaindesc[^']*'>(.*?)</div>", head, re.S)
        fams = re.findall(r"family\.php\?id=(\w+)", body.split("<table", 1)[0])
        a = {
            "name": name,
            "icon": icon(re.search(r"src='([^']+)'", head).group(1)) if "src=" in head else None,
            "cost": text(cost.group(1)) if cost else None,
            "desc": text(desc.group(1)) if desc else None,
            "families": fams,
            "ranks": [],
        }
        for t in re.finditer(r"<table class='petopiatable[^']*abilities' id='ability_table_[^']*'>(.*?)</table>", body, re.S):
            tb = t.group(1)
            rh = re.search(r"<tr class='abilityrank[^']*'><td colspan='3'>(.*?)<div class='abilityrankdesc[^']*'>(.*?)</div>", tb, re.S)
            if not rh:
                continue
            rname = text(rh.group(1))
            rm = re.search(r"(\d+)\s*$", rname)
            rank = {"rank": int(rm.group(1)) if rm else 1, "effect": text(rh.group(2))}
            sp = re.search(r"wowhead\.com/forever/spell=(\d+)", tb)
            if sp:
                rank["spell"] = int(sp.group(1))
            src = re.search(r"<tr class='abilitysource[^']*'><td colspan='4'>(.*?)</td>", tb, re.S)
            st = text(src.group(1)) if src else ""
            lv = re.search(r"pet level (\d+)", st)
            tp = re.search(r"Costs (\d+) TP", st)
            rank["petLevel"] = int(lv.group(1)) if lv else None
            rank["tp"] = int(tp.group(1)) if tp else None
            if "trainers" in st:
                rank["trainer"] = True
            if "No known training source" in tb:
                rank["unknown"] = True
            if rank["petLevel"] is None:  # no source row: the page's pet level table
                rank["petLevel"] = levels.get(k + str(rank["rank"]))
            teachers = []
            for row in re.finditer(r"<tr class='petstats[^']*'>(.*?)</tr>", tb, re.S):
                r = row.group(1)
                npc = re.search(r"npc=(\d+)'>(.*?)</a>", r)
                if not npc:
                    continue
                nid = int(npc.group(1))
                fam = text(re.search(r"<td class='family'>(.*?)</td>", r).group(1))
                lvl = text(re.search(r"<td class='level'>(.*?)</td>", r).group(1))
                zone = text(re.search(r"<td class='zone'>(.*?)</td>", r).group(1))
                nums = [int(x) for x in re.findall(r"\d+", lvl)]
                b = {"name": text(npc.group(2)), "family": key(fam), "min": nums[0] if nums else None,
                     "max": nums[-1] if nums else None}
                if "Rare" in lvl:
                    b["rare"] = True
                if "Elite" in lvl:
                    b["elite"] = True
                im = re.match(r"(.*) \((Dungeon|Raid)\)$", zone)
                if im:
                    zone = im.group(1)
                    b["instance"] = im.group(2).lower()
                b["zone"] = zone
                beasts[nid] = b
                if nid not in teachers:
                    teachers.append(nid)
            rank["teachers"] = teachers
            a["ranks"].append(rank)
        a["ranks"].sort(key=lambda r: r["rank"])
        abilities[k] = a
        order.append(k)
    return abilities, beasts, order


def parse_family(fid, h):
    m = re.search(r"<h1 class='familyheadingname[^']*'>\s*<img src='([^']+)'\s*/>(.*?)</h1>", h, re.S)
    if not m:
        return None  # (a family with no page of its own lands on the family browser)
    f = {"name": text(m.group(2)), "icon": icon(m.group(1))}
    for part in ("active", "passive"):
        sec = re.search(r"familydetailsabilities classic forever " + part + r"'>(.*?)</div></div>", h, re.S)
        f[part] = [key(x) for x in re.findall(r"abilities\.php#([^']+)'", sec.group(1))] if sec else []
    diet = re.search(r"familydetailsheading diet'>Diet</div>.*?familydetailsdata'>(.*?)</div>", h, re.S)
    if diet:
        f["diet"] = [d.strip() for d in re.split(r" - |,", text(diet.group(1))) if d.strip()]
    return f


def main():
    cache = sys.argv[1] if len(sys.argv) > 1 else None
    abilities, beasts, order = parse_abilities(fetch("abilities.php", cache))
    families, roles = {}, {}
    for fid in FAMILIES:
        try:
            page = fetch("family.php?id=" + fid, cache)
        except Exception as e:  # a family page that's gone is left out, not fatal
            print("family", fid, "skipped:", e, file=sys.stderr)
            continue
        for role, rid in re.findall(r"family_panel_item (\w+) [^']*'><a href='family\.php\?id=(\w+)", page):
            roles[rid] = {"offensive": "Offense", "general": "General", "defensive": "Defense"}.get(role, role)
        f = parse_family(fid, page)
        if f:
            families[fid] = f
    # Families without a page (Core Hounds): what the ability lists name them
    # for, plus the passives every other family shares.
    shared = None
    for f in families.values():
        shared = set(f["passive"]) if shared is None else shared & set(f["passive"])
    for fid in FAMILIES:
        own = [k for k in order if fid in abilities[k]["families"]]
        if fid not in families and own:
            families[fid] = {"name": {"corehound": "Core Hounds"}.get(fid, fid), "icon": None,
                             "active": sorted(set(own + ["growl"]) - (shared or set())),
                             "passive": sorted(shared or []), "derived": True}
    for fid, f in families.items():
        if fid in roles:
            f["role"] = roles[fid]
    ranks = sum(len(a["ranks"]) for a in abilities.values())
    today = datetime.date.today().isoformat()
    out = [
        "-- Pet Helper data, generated by tools/petopia_data.py on " + today + ". Do not edit by hand:",
        "-- run the script again.",
        "--",
        "-- Source: Petopia, https://www.wow-petopia.com/forever/ (abilities.php and the family pages).",
        "-- (c) 2004-2026 Petopia, all rights reserved. Copied into ARL by the guild's choice",
        "-- (2026-12-21); every place ARL shows it credits Petopia.",
        "--",
        "-- ABILITIES[key] = { name, icon, cost, desc, families = { family key, ... }, ranks = {",
        "--   { rank, effect, spell (Wowhead Forever spell ID), petLevel, tp, trainer = learned at the",
        "--     pet trainer, unknown = no known source, teachers = { npcID, ... } } } }",
        "-- BEASTS[npcID] = { name, family, min, max (levels), rare, elite, instance = dungeon | raid, zone }",
        "-- FAMILIES[key] = { name, icon, active = { ability key }, passive = { ability key }, diet, role,",
        "--   derived = no page of its own: its abilities read from the ability lists }",
        "local _, ns = ...",
        "local D = {}",
        "ns.PetData = D",
        "",
        'D.SOURCE = "Petopia (wow-petopia.com/forever)"',
        'D.BUILT = "' + today + '"',
        "D.ORDER = " + lua(order),
        "",
        "D.ABILITIES = {",
    ]
    for k in order:
        out.append("  " + k + " = " + lua(abilities[k], "  ") + ",")
    out.append("}")
    out.append("")
    out.append("D.BEASTS = {")
    for nid in sorted(beasts):
        out.append("  [" + str(nid) + "] = " + lua(beasts[nid], "  ") + ",")
    out.append("}")
    out.append("")
    out.append("D.FAMILIES = {")
    for fid in FAMILIES:
        if fid in families:
            out.append("  " + fid + " = " + lua(families[fid], "  ") + ",")
    out.append("}")
    out.append("")
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out))
    print("%d abilities, %d ranks, %d beasts, %d families -> %s" % (len(order), ranks, len(beasts), len(families), os.path.normpath(OUT)))


if __name__ == "__main__":
    main()
