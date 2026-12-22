#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""
Elden Ring CLI — build-time data extractor.

Pulls pages from the Fandom MediaWiki API (eldenring.fandom.com), normalizes them
into the Entity shape defined in docs/data-layout.md, and writes ONE combined JSON
file that the Odin program will bundle via #load.

This is the messy half of the pipeline (network, wikitext parsing, normalization),
run once by Bill at build time — never by end users. Odin only ever sees clean JSON.

Usage:
    uv run --python 3.11 tools/extract.py                 # full crawl (uses cache)
    uv run --python 3.11 tools/extract.py --limit 15      # 15 pages/category (fast test)
    uv run --python 3.11 tools/extract.py --refresh       # ignore cache, re-crawl
    uv run --python 3.11 tools/extract.py --normalize-only # re-normalize from cache

Stdlib only — no external deps, so plain `python3 tools/extract.py` also works.

Coverage & limits: this is a solid first pass, not perfect. Wikitext is dirty;
heuristics won't catch every edge case. Sections default to the `Lore` tier when
unrecognized (spoiler-safe). See the stats printed at the end.
"""
from __future__ import annotations
import argparse, json, os, re, sys, time, unicodedata, urllib.parse, urllib.request

API = "https://eldenring.fandom.com/api.php"
UA = "elden-ring-cli-extractor/0.1 (learning project)"
HERE = os.path.dirname(os.path.abspath(__file__))
CACHE = os.path.join(HERE, "cache", "raw_pages.json")
ALIAS_CACHE = os.path.join(HERE, "cache", "aliases.json")
DEFAULT_OUT = os.path.join(os.path.dirname(HERE), "data", "entities.json")
RATE = 0.12  # seconds between API calls (be polite)

# ── what to crawl ────────────────────────────────────────────────────────────
# Category name on the wiki -> nothing; classification is by the page's OWN
# categories + infobox template (see classify()). Missing categories are skipped.
SOURCE_CATEGORIES = [
    # characters
    "Bosses", "NPCs",
    # locations
    "Locations", "Legacy Dungeons",
    # items
    "Weapons", "Shields", "Armor", "Ashes of War", "Spirit Ashes",
    "Talismans", "Sorceries", "Incantations", "Tools", "Key Items",
    "Bolstering Materials", "Crafting Materials",
    # lore / concept (spine-only, nil variant)
    "Lore",
]

# ── section heading -> spoiler tier (docs/data-layout.md §2a) ─────────────────
CHROME = {  # discarded, never stored
    "gallery", "references", "navigation", "see also", "external links",
    "notes & tips",  # keep 'notes' though
}
TIER_BASIC = {
    "description", "overview", "notes", "acquisition", "effect", "effects",
    "skills", "skill", "upgrades", "upgrading", "upgrade information",
    "sites of grace", "notable loot", "enemies", "npcs", "characters",
    "walkthrough", "requirements", "shop inventory", "moveset", "boss fight",
    "combat information", "character information", "stats", "location", "locations",
    "required items", "landmarks", "objects", "items", "materials", "map fragments",
    "bosses",  # same names as the location's bosses field, which the card shows
}
TIER_LORE = {
    "background", "game events", "game progress", "questline progression",
    "dialogue", "characteristics", "lore", "story", "role in the story", "quests",
}
# unrecognized headings default to Lore (spoiler-safe)

# infobox templates -> entity kind. "Skip" = not a game entity (nav/list/hub page).
def classify(templates: list[str], categories: set[str], title: str = "") -> str:
    if title in LIST_PAGES:
        return "Skip"
    t = " ".join(templates).lower().replace("_", " ")  # unify Infobox_X / Infobox X
    if "infobox weapon" in t:
        return "Weapon"
    if "infobox armor" in t:
        return "Armor"
    if "infobox item" in t:
        return "Item"
    if "infobox character" in t or "infobox boss" in t:
        return "Character"
    if any(k in t for k in ("infobox location", "infobox region",
                            "infobox subregion", "infobox legacy dungeon",
                            "infobox evergaol")):
        return "Location"
    # no recognized entity infobox -> lean on categories (precedence Location > Character)
    if "locations" in categories or "legacy dungeons" in categories:
        return "Location"
    if categories & {"bosses", "npcs", "characters", "demigods"}:
        return "Character"
    # regular enemies (Scarab, Glintstone Sorcerer): fightable characters
    if "infobox enemy" in t:
        return "Character"
    if not t and "enemies" in categories:
        return "Character"
    if "lore" in categories:
        return "Concept"   # spine-only, nil variant (genuine lore/concept page)
    # groups, factions, armor sets, lore topics and world objects: lore pages
    if any(k in t for k in ("infobox faction", "infobox lore", "infobox object")):
        return "Concept"
    if not t and categories & {"factions", "concepts", "armor sets"}:
        return "Concept"
    # list/hub/nav pages ("Weapons", "Chest", "Bestiary"), Nightreign heroes,
    # starting classes, incantation schools — not entities; refs to them are dropped
    return "Skip"

# Elden Ring Nightreign (the spin-off) is out of scope. The wiki marks the game
# with {{ER}} / {{SotE}} / {{ERN}} templates and "Nightreign ..." categories.
# A page about something in both games (Godrick, Tree Sentinel) has a base-game
# marker or category and is kept.
NIGHTREIGN_BASE_CATS = {"bosses", "enemies", "npcs", "demigods", "remembrance bosses",
                        "shadow of the erdtree bosses", "legacy dungeons"}
# Nightreign-only pages whose {{ER}} is just trivia ("oldest entity in the {{ER}} universe")
NIGHTREIGN_ONLY_PAGES = {"Libra, Creature of Night", "Maris, Fathom of Night",
                         "Limveld", "Night Giant"}

def is_nightreign_only(title: str, wt: str, categories: set[str]) -> bool:
    if title in NIGHTREIGN_ONLY_PAGES:
        return True
    names = {m.strip().lower() for m in re.findall(r"\{\{\s*([^|{}\n]+?)\s*[|}]", wt)}
    nightreign = "ern" in names or any("nightreign" in c for c in categories)
    base_game = bool(names & {"er", "sote"}) or bool(categories & NIGHTREIGN_BASE_CATS)
    return nightreign and not base_game

# list pages whose categories would otherwise make them an entity
LIST_PAGES = {"Bestiary", "Bosses", "Bosses (Shadow of the Erdtree)"}

# Boss = in a boss category or built on the boss template. The template catches
# bosses the wiki forgot to categorize (Golden Hippopotamus, Moonrithyll).
# "Minibosses" alone isn't enough: it includes ordinary enemies.
BOSS_CATEGORIES = {"bosses", "shadow of the erdtree bosses", "remembrance bosses"}
# in a boss category but not one boss fight of their own
NOT_BOSSES = {
    "Miquella of the Haligtree",
    "Great Red Bear",            # the species; the bosses are Ralva and Rugalea
    "Golden Hippopotamus",       # the enemy type; the boss is "Golden Hippopotamus (boss)"
    "Gurranq, Beast Clergyman",  # the NPC; his boss fight is Maliketh, the Black Blade
    "Lionel the Lionhearted",    # a summon in the Radahn fight; no runes
}

def is_boss(title: str, templates: list[str], categories: set[str]) -> bool:
    if title in NOT_BOSSES or "unused content" in categories:   # cut from the game
        return False
    t = " ".join(templates).lower().replace("_", " ")
    return bool(categories & BOSS_CATEGORIES) or "infobox boss" in t

# Boss HP the Fandom page leaves blank, from the other two Elden Ring wikis
# (checked 2026-12-22). Base game (NG) values; phases added up like find_hp.
# Logur and Madding Hand are missing: no wiki publishes their HP.
HP_OVERRIDES = {
    "Crucible Knight Devonia": 11051,     # eldenring.wiki.gg
    "Draconic Tree Sentinel": 8398,       # eldenring.wiki.gg (RankedBoost agrees)
    "Scadutree Avatar": 34776,            # eldenring.wiki.gg: 7,560 + 13,608 + 13,608
    "Godefroy the Grafted": 12419,        # Fextralife
    "Godskin Duo": 26350,                 # Fextralife: the shared health bar
}

# Boss runes no Fandom page gives (checked on eldenring.wiki.gg 2026-12-22).
# Draconic Tree Sentinel: the Capital Outskirts fight, like its HP above.
# Logur and Madding Hand: no wiki publishes their runes.
RUNES_OVERRIDES = {
    "Crucible Knight Devonia": 16289,
    "Draconic Tree Sentinel": 50000,
}

# Runes from the wiki's boss list pages ({{Boss table|row}}), by boss title.
# Filled in main() from the cache; used when a boss's own page has none.
BOSS_TABLE_RUNES: dict[str, int] = {}

def boss_table_runes(pages: dict) -> dict[str, int]:
    found = {}
    for page in pages.values():
        for row in re.findall(r"\{\{Boss table\|row(.*?)\}\}", page["wikitext"], re.S):
            name = re.search(r"\|\s*name\s*=\s*\[\[([^\]|]+)", row)
            runes = re.search(r"\|\s*runes\s*=\s*([\d,]+)", row)
            if name and runes:
                found.setdefault(name.group(1).strip(), int(runes.group(1).replace(",", "")))
    return found

# ── HTTP ─────────────────────────────────────────────────────────────────────
def api_get(params: dict) -> dict:
    params = {**params, "format": "json", "formatversion": "2"}
    url = f"{API}?{urllib.parse.urlencode(params)}"
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=60) as r:
        return json.load(r)

def list_category(cat: str, visited: set[str], depth: int = 0, max_depth: int = 3) -> set[str]:
    """Recursively enumerate ns0 page titles under a category, following subcategories."""
    if cat in visited or depth > max_depth:
        return set()
    visited.add(cat)
    titles: set[str] = set()
    subcats: list[str] = []
    cont: dict = {}
    while True:
        params = {"action": "query", "list": "categorymembers",
                  "cmtitle": f"Category:{cat}", "cmlimit": "500",
                  "cmtype": "page|subcat", **cont}
        try:
            d = api_get(params)
        except Exception as e:
            print(f"    ! {cat}: {e}")
            break
        for m in d.get("query", {}).get("categorymembers", []):
            if m["ns"] == 14:
                subcats.append(m["title"].removeprefix("Category:"))
            elif m["ns"] == 0:
                titles.add(m["title"])
        cont = d.get("continue", {})
        time.sleep(RATE)
        if not cont:
            break
    for sc in subcats:
        titles |= list_category(sc, visited, depth + 1, max_depth)
    return titles

def fetch_pages(titles: list[str]) -> dict[str, dict]:
    """Batch-fetch content + categories for page titles (50 per request)."""
    out: dict[str, dict] = {}
    for i in range(0, len(titles), 50):
        batch = titles[i:i + 50]
        cont: dict = {}
        while True:
            params = {"action": "query", "titles": "|".join(batch),
                      "prop": "revisions|categories", "rvprop": "content",
                      "rvslots": "main", "cllimit": "max", "redirects": "1", **cont}
            try:
                d = api_get(params)
            except Exception as e:
                print(f"    ! batch @{i}: {e}")
                break
            for p in d.get("query", {}).get("pages", []):
                title = p.get("title")
                revs = p.get("revisions") or []
                if not title or not revs:
                    continue
                wt = revs[0].get("slots", {}).get("main", {}).get("content", "")
                cats = {c["title"].removeprefix("Category:").lower()
                        for c in p.get("categories", [])}
                if title in out:
                    out[title]["categories"] = sorted(set(out[title]["categories"]) | cats)
                else:
                    out[title] = {"title": title, "wikitext": wt, "categories": sorted(cats)}
            cont = d.get("continue", {})
            time.sleep(RATE)
            if not cont:
                break
        print(f"    fetched {min(i + 50, len(titles))}/{len(titles)}", end="\r", flush=True)
    print()
    return out

def fetch_aliases(titles: list[str]) -> dict[str, str]:
    """Map every redirect title -> its canonical page title (prop=redirects)."""
    alias: dict[str, str] = {}
    for i in range(0, len(titles), 50):
        batch = titles[i:i + 50]
        cont: dict = {}
        while True:
            params = {"action": "query", "titles": "|".join(batch),
                      "prop": "redirects", "rdlimit": "max", "rdnamespace": "0", **cont}
            try:
                d = api_get(params)
            except Exception as e:
                print(f"    ! aliases @{i}: {e}")
                break
            for p in d.get("query", {}).get("pages", []):
                canon = p.get("title")
                for r in p.get("redirects", []) or []:
                    alias[r["title"]] = canon
            cont = d.get("continue", {})
            time.sleep(RATE)
            if not cont:
                break
        print(f"    aliases {min(i + 50, len(titles))}/{len(titles)}", end="\r", flush=True)
    print()
    return alias

# ── wikitext parsing ─────────────────────────────────────────────────────────
def split_top(s: str) -> list[str]:
    parts, buf, db, dbr, i = [], [], 0, 0, 0
    while i < len(s):
        two = s[i:i + 2]
        if two == "{{": db += 1; buf.append(two); i += 2; continue
        if two == "}}": db -= 1; buf.append(two); i += 2; continue
        if two == "[[": dbr += 1; buf.append(two); i += 2; continue
        if two == "]]": dbr -= 1; buf.append(two); i += 2; continue
        c = s[i]
        if c == "|" and db == 0 and dbr == 0:
            parts.append("".join(buf)); buf = []; i += 1; continue
        buf.append(c); i += 1
    parts.append("".join(buf))
    return parts

def all_infobox_templates(wt: str) -> list[str]:
    return [m.group(1).strip() for m in re.finditer(r"\{\{\s*(Infobox[ _][^\n|}]*)", wt, re.I)]

def parse_infobox(wt: str) -> tuple[str | None, dict]:
    m = re.search(r"\{\{\s*Infobox", wt, re.I)
    if not m:
        return None, {}
    idx, i, depth = m.start(), m.start() + 2, 1
    while i < len(wt) and depth > 0:
        if wt[i:i + 2] == "{{": depth += 1; i += 2; continue
        if wt[i:i + 2] == "}}": depth -= 1; i += 2; continue
        i += 1
    params = split_top(wt[idx + 2:i - 2])
    name = params[0].strip().replace("\n", " ")
    name = re.sub(r"<!--.*?-->", "", name).strip()
    kv: dict[str, str] = {}
    for p in params[1:]:
        if "=" in p:
            k, v = p.split("=", 1)
            k = re.sub(r"\s+", "_", k.strip().lower())
            v = v.strip()
            if k:
                kv[k] = v
    return name, kv

def strip_templates(s: str) -> str:
    out, depth, i = [], 0, 0
    while i < len(s):
        two = s[i:i + 2]
        if two == "{{": depth += 1; i += 2; continue
        if two == "}}": depth = max(0, depth - 1); i += 2; continue
        if depth == 0: out.append(s[i])
        i += 1
    return "".join(out)

def strip_tables(s: str) -> str:
    prev = None
    while prev != s:
        prev = s
        s = re.sub(r"\{\|(?:[^{}]|\{\{[^{}]*\}\})*?\|\}", "", s, flags=re.S)
    return s

# Interlanguage links ([[ru:Древо Эрд]], [[it:Albero Madre]]) point at the same
# article on another-language wiki; MediaWiki never renders them as text, so
# they are neither prose nor refs. (Interwiki links like [[wp:...]] are kept.)
LANG_CODES = "ar|de|es|fr|it|ja|ko|pl|pt|pt-br|ru|tr|uk|vi|zh|zh-tw"
LANG_PREFIX_RE = re.compile(rf"\s*(?:{LANG_CODES})\s*:", re.I)
LANG_LINK_RE = re.compile(rf"\[\[\s*(?:{LANG_CODES})\s*:[^\]]*\]\]", re.I)

def clean_text(s: str) -> str:
    s = re.sub(r"<!--.*?-->", "", s, flags=re.S)
    s = re.sub(r"<ref[^>]*/>", "", s, flags=re.S)
    s = re.sub(r"<ref[^>]*>.*?</ref>", "", s, flags=re.S)
    s = strip_templates(s)
    s = strip_tables(s)
    # links: drop File/Image/Category + interlanguage; [[a|b]]->b ; [[a]]->a
    s = re.sub(r"\[\[(?:File|Image|Category):[^\]]*\]\]", "", s, flags=re.I)
    s = LANG_LINK_RE.sub("", s)
    s = re.sub(r"\[\[[^\]|]*\|([^\]]*)\]\]", r"\1", s)
    s = re.sub(r"\[\[([^\]]*)\]\]", r"\1", s)
    s = re.sub(r"\[https?://\S+\s+([^\]]*)\]", r"\1", s)
    s = re.sub(r"\[https?://\S+\]", "", s)
    s = s.replace("'''", "").replace("''", "")
    s = s.replace("|-|", "\n")                          # tabber separators
    s = re.sub(r"={2,}\s*(.*?)\s*={2,}", r"\1:", s)     # leftover ===subheads=== -> "x:"
    s = re.sub(r"<br\s*/?>", "\n", s, flags=re.I)
    s = re.sub(r"<[^>]+>", "", s)
    s = re.sub(r"^[\*\#:;]+\s*", "", s, flags=re.M)     # list/def markers
    s = re.sub(r"[ \t]+", " ", s)
    s = re.sub(r"\s+([.,;:!?])", r"\1", s)              # space before punctuation
    s = re.sub(r"\(\s*\)", "", s)                       # empty parens from stripped links
    s = re.sub(r"\b(in|from|at|of)\s+(and|\.|,)", r"\2", s)  # "found in ." -> "found."
    s = re.sub(r"[ \t]{2,}", " ", s)
    s = re.sub(r"\n{3,}", "\n\n", s)
    return s.strip()

def parse_links(s: str) -> list[tuple[str, str]]:
    out = []
    for m in re.finditer(r"\[\[([^\]|]+)(?:\|([^\]]*))?\]\]", s):
        target = m.group(1).strip()
        if re.match(r"(File|Image|Category):", target, re.I) or LANG_PREFIX_RE.match(target):
            continue
        out.append((target, (m.group(2) or target).strip()))
    return out

HEADING_RE = re.compile(r"^==\s*([^=].*?)\s*==\s*$", re.M)

def split_sections(wt: str) -> tuple[str, list[dict]]:
    """Return (lead_text, [{heading, level2_body_raw}])."""
    matches = list(HEADING_RE.finditer(wt))
    lead = wt[:matches[0].start()] if matches else wt
    secs = []
    for i, m in enumerate(matches):
        start = m.end()
        end = matches[i + 1].start() if i + 1 < len(matches) else len(wt)
        secs.append({"heading": m.group(1).strip(), "raw": wt[start:end]})
    return lead, secs

def tier_for(heading: str) -> str:
    h = heading.lower()
    if h in TIER_BASIC:
        return "Basic"
    if h in TIER_LORE:
        return "Lore"
    return "Lore"  # spoiler-safe default

# ── value helpers ────────────────────────────────────────────────────────────
def coerce_number(raw: str):
    if raw is None:
        return None
    s = clean_text(raw)
    s = s.replace(",", "")
    m = re.search(r"-?\d+(?:\.\d+)?", s)
    return None if not m else (float(m.group()) if "." in m.group() else int(m.group()))

def slugify(t: str) -> str:
    t = t.split("#")[0].strip()
    t = re.sub(r"\s*\[\d+\]$", "", t)  # strip stackable [N] suffix
    t = unicodedata.normalize("NFKD", t).encode("ascii", "ignore").decode()
    t = re.sub(r"[^a-z0-9]+", "-", t.lower()).strip("-")
    return t

def resolve_slug(target: str, id_set: set[str], alias: dict[str, str]) -> str | None:
    """Link target -> canonical entity slug (via redirect alias map), or None."""
    s = slugify(target)
    if s in id_set:
        return s
    a = alias.get(s)
    if a and a in id_set:
        return a
    return None

def refs_from(raw: str, id_set: set[str], alias: dict[str, str]) -> list[str]:
    """[[links]] -> canonical slug if resolvable (incl. redirects) else literal text."""
    if not raw:
        return []
    links = parse_links(raw)
    out = []
    if links:
        for target, disp in links:
            r = resolve_slug(target, id_set, alias)
            out.append(r if r else clean_text(disp))
    else:  # no links: split plain text on <br>/commas as literals
        for piece in re.split(r"<br\s*/?>|,|\n", raw):
            p = clean_text(piece)
            if p:
                out.append(p)
    # dedup preserve order
    seen, uniq = set(), []
    for r in out:
        if r and r not in seen:
            seen.add(r); uniq.append(r)
    return uniq

def sec_link_refs(raw: str, id_set: set[str], alias: dict[str, str]) -> list[str] | None:
    """Resolve all [[links]] in a section body to canonical slugs / literals."""
    out = [resolve_slug(t, id_set, alias) or clean_text(d) for t, d in parse_links(raw)]
    return out or None

def clean_field(raw: str | None):
    if raw is None:
        return None
    v = clean_text(raw)
    return v or None

def list_field(raw: str | None):
    if raw is None:
        return None
    parts = [clean_text(p) for p in re.split(r"<br\s*/?>|\n", raw)]
    parts = [p for p in parts if p]
    return parts or None

DESC_TPL = re.compile(r"\{\{Description\b(.*?)\}\}", re.S | re.I)

def description_template_text(wt: str):
    """In-game flavor text from a {{Description}} template: the EN / EN_line1..N
    params, joined. Used only when a page has no prose at all."""
    m = DESC_TPL.search(wt)
    if not m:
        return None
    parts = []
    for pm in re.finditer(r"\|\s*EN(?:_line\d+)?\s*=\s*(.*?)(?=\n\s*\||\Z)",
                          m.group(1), re.S | re.I):
        # bullet lines are item lists, not prose (and their "[3]"-style link
        # labels break the link stripper) — keep only the running text
        prose = "\n".join(l for l in pm.group(1).splitlines()
                          if not l.lstrip().startswith("*"))
        t = body_to_text(prose)
        if t:
            parts.append(t)
    return " ".join(parts) or None

def name_list_field(raw: str | None):
    """list_field, minus entries that are bare counts (infobox 'graces = 5')."""
    parts = [p for p in (list_field(raw) or []) if not p.strip().isdigit()]
    return parts or None

# Grace screenshots are uniformly named "ER Site of Grace <Name>.png" across
# every page format the wiki uses (tabbers, {{grace}} bullet lists, galleries).
GRACE_IMG = re.compile(r"ER Site of Grace ([^.|\]\n]+?)\s*\.(?:png|jpe?g)", re.I)

def grace_names_from(text: str):
    names = []
    for n in GRACE_IMG.findall(text):
        n = re.sub(r"\s+\d+$", "", n.strip())  # "Elden Throne 2" screenshot variants
        if n and "{" not in n and n not in names:
            names.append(n)
    return names or None

SUBHEAD = "\x01"  # marks a "===Sub-heading===" line, followed by its depth
TAB = "\x02"      # marks a <tabber> tab name

TAB_LEVEL = 10

def mark_subheads(raw: str) -> str:
    """Turns "===Name===" into a marked line carrying its level, for
    drop_empty_labels: the depth (2 for ==x==), or below the tab names
    when it sits inside a <tabber>, since it then belongs to a tab."""
    out, inside = [], False
    for part in re.split(r"(</?tabber>)", raw):
        if part in ("<tabber>", "</tabber>"):
            inside = part == "<tabber>"
            out.append(part)
            continue
        offset = TAB_LEVEL if inside else 0
        out.append(re.sub(r"(?m)^(={2,})\s*(.*?)\s*\1\s*$",
                          lambda m: f"{SUBHEAD}{len(m.group(1)) + offset:02d}{m.group(2)}=", part))
    return "".join(out)

def drop_empty_labels(body: str) -> str:
    """Removes labels left with nothing under them, usually a table's
    caption once the table is stripped ("Moveset:", "Equipment:"). A label is
    kept when text follows before the next label at its level or above:
    sub-headings outside tabs, then tab names, then sub-headings inside a
    tab, then plain labels like "EN:". The level markers are removed."""
    lines = body.split("\n")

    def level(line: str) -> int | None:
        if line.startswith(SUBHEAD):
            return int(line[1:3])
        if line.startswith(TAB):
            return TAB_LEVEL
        if re.fullmatch(r"[^.!?:\n]{1,60}:", line.strip()):
            return 99
        return None

    keep = []
    for i, line in enumerate(lines):
        lv = level(line)
        if lv is not None:
            has_text = False
            for later in lines[i + 1:]:
                if not later.strip():
                    continue
                later_lv = level(later)
                if later_lv is None:
                    has_text = True
                    break
                if later_lv <= lv:
                    break
            if not has_text:
                continue
            line = re.sub(r"^\x01\d\d|^\x02", "", line)
        keep.append(line)
    text = "\n".join(keep)
    return re.sub(r"\n{3,}", "\n\n", text).strip()

def body_to_text(raw: str) -> str:
    return clean_text(raw)

def prune(d: dict) -> dict:
    return {k: v for k, v in d.items() if v not in (None, [], {}, "")}

# ── per-variant normalization ────────────────────────────────────────────────
RES_KEYS = ["standard", "slash", "strike", "pierce", "magic", "fire", "lightning",
            "holy", "poison", "rot", "bleed", "frost", "sleep", "madness", "death"]
STAT_KEYS = ["str", "dex", "int", "fai", "arc", "vig", "mnd", "end"]

# A parenthetical holding any CJK character is wiki translation cruft
# ("Iron Fist Alexander (鉄拳のアレキサンダー, Tekken no Arekisandā)");
# English parentheticals like "(birth name)" are kept.
CJK_PAREN = re.compile(r"\s*[(（][^)）]*[　-ヿ㐀-鿿豈-﫿][^)）]*[)）]")

def aka_field(raw: str | None):
    out = []
    for p in list_field(raw) or []:
        p = CJK_PAREN.sub("", p).strip()
        if p and p not in out:
            out.append(p)
    return out or None

# column headers of an equipment table, which some pages put under "Moveset"
EQUIPMENT_HEADERS = {"armaments", "armor", "spells", "right hand", "left hand",
                     "items", "talismans", "ammo", "spirit ashes"}

def moveset_names(raw: str) -> list[str]:
    """Attack names from a moveset table: the first header cell of each row
    ("!Upward Slash and Overhead Strike" / "! Axe Swing !! Phase 1 & 2").
    The phase column and the table title are not attacks."""
    names = []
    for line in raw.splitlines():
        line = line.strip()
        if not line.startswith("!"):
            continue
        cell = re.split(r"!!|\s!\s", line[1:])[0]
        cell = cell.split("|")[-1] if "colspan" in cell or "style=" in cell else cell
        name = body_to_text(cell).strip()
        if (not name or re.match(r"(?i)phase\b|moveset|attack$|name$|description$", name)
                or name.lower() in EQUIPMENT_HEADERS or name in names):
            continue
        names.append(name)
    return names

# A number as the wiki writes HP: "6,080", "4174", or "14.778" (European
# thousands; HP is never fractional).
HP_NUMBER = re.compile(r"(?<![\w.,])(\d{1,3}(?:[.,]\d{3})+|\d+)(?![\w.,]*\d)")

def hp_values(raw: str) -> list[tuple[str, int]]:
    """(label, number) pairs from one HP value: "18,473 (phase 1)<br/>14.778
    (phase 2)", "Limgrave:\\n*4174", "6,461 (Shield)<br>5,384 (Torch)"."""
    text = re.sub(r"\{\{[^{}]*\}\}", " ", raw)        # {{icon|hp}}
    text = re.sub(r"<br\s*/?>|\n|\*", "\n", text)
    text = re.sub(r"<[^>]+>|'{2,3}", " ", text)
    out, label = [], ""
    for line in text.split("\n"):
        line = line.strip()
        if not line:
            continue
        stripped = re.sub(r"(?i)phase\s*\d+", "", line)
        nums = [int(re.sub(r"[.,]", "", n)) for n in HP_NUMBER.findall(stripped)]
        nums = [n for n in nums if n >= 10]               # "x2", footnote digits
        if not nums:
            label = line.rstrip(":")                      # "Limgrave:" heads the next line
            continue
        out.append(((label + " " + line).lower(), nums[0]))
        label = ""
    return out

def pick_hp(values: list[tuple[str, int]]) -> int | None:
    """One HP per character: a stated total, else the phases added up (each
    phase is its own health bar), else the first encounter listed."""
    if not values:
        return None
    for label, n in values:
        if "total" in label:
            return n
    phases = [n for label, n in values if "phase" in label]
    if len(phases) > 1:
        return sum(phases)
    return values[0][1]

def find_hp(kv: dict, wt: str) -> int | None:
    """HP from the first infobox, else from any infobox on the page (many boss
    pages keep the stats in a second infobox under "Boss Fight"), else from
    an "HP: 33,251 (total)" line in the text."""
    # one-line templates ({{icon|hp|link=HP}}) hold "|" that would end the value early
    flat = re.sub(r"\{\{[^{}\n]*\}\}", " ", wt)
    raws = [m.group(1) for m in re.finditer(r"\|\s*hp\s*=(.*?)(?=\n\s*\||\|\s*\w+\s*=|\}\})", flat, re.S)]
    raws.append(kv.get("hp") or "")
    for raw in raws:
        hp = pick_hp(hp_values(raw))
        if hp:
            return hp
    lines = []
    for m in re.finditer(r"(?im)^[*:\s]*'*\s*HP\s*'*\s*:\s*(.+)$", wt):
        lines += hp_values(m.group(1))
    return pick_hp(lines) or table_hp(wt)

def find_runes(wt: str) -> int | None:
    """Runes from the first infobox on the page with a value; where several
    encounters are listed ("Limgrave: 12,000 / Capital Outskirts: 16,800"),
    the first one, matching how HP picks an encounter."""
    flat = re.sub(r"\{\{[^{}\n]*\}\}", " ", wt)
    for m in re.finditer(r"\|\s*runes\s*=(.*?)(?=\n\s*\||\|\s*\w+\s*=|\}\})", flat, re.S):
        values = hp_values(m.group(1))
        if values:
            return values[0][1]
    # "|drops = 26,000 [[runes]]<br/>..." in any infobox
    for m in re.finditer(r"\|\s*drops\s*=(.*?)(?=\n\s*\||\|\s*\w+\s*=|\}\})", flat, re.S):
        rm = re.search(r"(\d[\d,]*)\s*(?:\[\[\s*)?runes?\b", m.group(1), re.I)
        if rm:
            return int(rm.group(1).replace(",", ""))
    return table_number(wt, "runes")

def table_hp(wt: str) -> int | None:
    return table_number(wt, "hp")

def table_number(wt: str, column: str) -> int | None:
    """A number from a wiki table with that column ("!Location !HP !Runes"):
    the first row that has a number there."""
    for table in re.findall(r"\{\|.*?\|\}", wt, re.S):
        rows = re.split(r"\n\|-[^\n]*", table)
        header = [c.strip().lower() for c in re.split(r"!!|\n!|^!", rows[0].split("\n", 1)[-1]) if c.strip()]
        header = [re.sub(r".*\|", "", c).strip() for c in header]
        if column not in header:
            continue
        col = header.index(column)
        for row in rows[1:]:
            cells = [c.strip() for c in re.split(r"\|\||\n\|", "\n" + row.strip()) if c.strip()]
            if col < len(cells):
                values = hp_values(cells[col])
                if values:
                    return values[0][1]
    return None

def build_character(kv, sections, id_set, alias, wt=""):
    identity = prune({
        "title": clean_field(kv.get("title")),
        "aka": aka_field(kv.get("aka")),
        "role": clean_field(kv.get("role")),
        "race": clean_field(kv.get("race")),
        "affiliation": clean_field(kv.get("affiliation")),
        "classification": clean_field(kv.get("classification")),
        "voice": clean_field(kv.get("voice")),
    })
    # relations (spoiler-gated group)
    rel = {}
    for key in ("parents", "siblings", "children", "descendants", "ancestors",
                "predecessors", "successors", "partners", "relatives",
                "allegiance", "affiliation"):
        if key in kv:
            r = refs_from(kv[key], id_set, alias)
            if r:
                rel[key] = r
    relations = {"tier": "Lore", **rel} if rel else None

    # combat facet
    # player-style stat blocks (STAT_KEYS) are not captured: exactly one wiki
    # page (Okina) ever filled them in — not worth a schema field.
    resistances = prune({k: coerce_number(kv.get(f"res_{k}")) for k in RES_KEYS})
    drops_raw = kv.get("drops", "")
    runes = find_runes(wt)
    rm = re.search(r"([\d,]+)\s*Runes?", drops_raw, re.I)
    if rm and not runes:
        runes = int(rm.group(1).replace(",", ""))
    drops_raw = re.sub(r"[\d,]+\s*Runes?", "", drops_raw, flags=re.I)
    moveset = None
    for s in sections:
        if s["heading"].lower() in ("boss fight", "moveset"):
            moveset = moveset_names(s["raw"]) or None
            break
    combat = prune({
        "hp": find_hp(kv, wt),
        "poise": coerce_number(kv.get("poise")),
        "resistances": resistances or None,
        "weaknesses": list_field(kv.get("weakness")) or list_field(kv.get("weak_spot")),
        "phases": coerce_number(kv.get("phases")),
        "moveset": moveset,
        "drops": refs_from(drops_raw, id_set, alias) or None,
        "runes": runes,
    })
    # quest facet
    questline = None
    shop = None
    for s in sections:
        h = s["heading"].lower()
        if "questline" in h or h.endswith("'s quest") or h == "quests":
            questline = list_field(s["raw"]) or [body_to_text(s["raw"])]
        if "shop" in h:
            shop = sec_link_refs(s["raw"], id_set, alias)
    quest = prune({"questline": questline, "shop": shop})

    v = {"kind": "Character", **identity}
    if combat:
        v["combat"] = combat
    if quest:
        v["quest"] = quest
    if relations:
        v["relations"] = relations
    return v

def build_location(kv, sections, id_set, alias, wt=""):
    def sec_refs(*names):
        for s in sections:
            if s["heading"].lower() in names:
                return sec_link_refs(s["raw"], id_set, alias)
        return None
    def sec_raw(*names):
        for s in sections:
            if s["heading"].lower() in names:
                return s["raw"]
        return ""
    return prune({
        "kind": "Location",
        "region": (refs_from(kv["region"], id_set, alias) or [None])[0] if "region" in kv else None,
        "sub_regions": refs_from(kv.get("sub-regions", kv.get("sub_regions", "")), id_set, alias) or None,
        "graces": name_list_field(kv.get("graces"))
                  or grace_names_from(sec_raw("sites of grace", "site of grace"))
                  or grace_names_from(wt),
        "is_legacy_dungeon": True if kv.get("legacy-dungeon") or kv.get("legacy_dungeon") else None,
        "is_optional": True if str(kv.get("optional", "")).strip().lower() in ("yes", "true", "1") else None,
        "map_fragment": clean_field(kv.get("map_fragment")),
        "bosses": refs_from(kv.get("bosses", ""), id_set, alias) or sec_refs("bosses"),
        "npcs": refs_from(kv.get("npcs", ""), id_set, alias) or sec_refs("npcs", "characters"),
        "notable_loot": sec_refs("notable loot"),
    })

def coerce_float(raw: str):
    """coerce_number, but whole values become floats so the JSON type is stable
    across entities (a 7.0 weight next to a 6.5 one, never a bare 7)."""
    v = coerce_number(raw)
    return float(v) if v is not None else None

def struct(kv, keys, float_keys=()):
    """float_keys=True floats every field; a set floats just those fields."""
    out = {}
    for out_key, src in keys:
        v = coerce_number(kv.get(src))
        if v is not None and (float_keys is True or out_key in float_keys):
            v = float(v)
        out[out_key] = v
    return prune(out)

SCALING_GRADES = {"S", "A", "B", "C", "D", "E", "-"}

def scale_struct(kv, keys):
    # only real grades: Celebrant's Skull's page has requirement numbers
    # ("18") typed into its scaling slots
    out = {}
    for out_key, src in keys:
        v = clean_field(kv.get(src))
        out[out_key] = v.upper() if v and v.upper() in SCALING_GRADES else None
    return prune(out)

def canon_class(raw):
    """Weapon class with wiki casing slips fixed ('colossal weapon' -> 'Colossal Weapon').
    Only all-lowercase values are touched, so 'Hand-to-Hand' keeps its casing."""
    v = clean_field(raw)
    return v.title() if v and v.islower() else v

ATTACK_TYPE_ORDER = ["Standard", "Strike", "Slash", "Pierce"]

def canon_attack_type(raw):
    """One spelling for physical damage types: title case, '/'-joined, in
    game order ('slash / pierce', 'Slash, Pierce' -> 'Slash/Pierce').
    'None' (no physical damage) is kept as-is."""
    v = clean_field(raw)
    if not v:
        return v
    parts = {p.strip().capitalize() for p in re.split(r"[/,]", v) if p.strip()}
    if parts == {"None"}:
        return "None"
    known = [t for t in ATTACK_TYPE_ORDER if t in parts]
    return "/".join(known) if known and len(known) == len(parts) else v

def build_weapon(kv, sections, id_set, alias, wt=""):
    return prune({
        "kind": "Weapon",
        "weapon_class": canon_class(kv.get("type")),
        "attack_type": canon_attack_type(kv.get("attack_type")),
        "weight": coerce_float(kv.get("weight")),
        "attack": struct(kv, [("physical", "physical_power"), ("magic", "magic_power"),
                              ("fire", "fire_power"), ("lightning", "lightning_power"),
                              ("holy", "holy_power"), ("critical", "critical")]),
        "guard": struct(kv, [("physical", "physical_guarded"), ("magic", "magic_guarded"),
                             ("fire", "fire_guarded"), ("lightning", "lightning_guarded"),
                             ("holy", "holy_guarded"), ("boost", "guard_boost")],
                        float_keys=True),
        "scaling": scale_struct(kv, [("str", "str_scale"), ("dex", "dex_scale"),
                                     ("int", "int_scale"), ("fai", "fai_scale"),
                                     ("arc", "arc_scale")]),
        "requirements": struct(kv, [("str", "str_req"), ("dex", "dex_req"),
                                    ("int", "int_req"), ("fai", "fai_req"),
                                    ("arc", "arc_req")]),
        "skill": clean_field(kv.get("skills")),
        "passive_effects": list_field(kv.get("effects")),
    })

def build_armor(kv, sections, id_set, alias, wt=""):
    return prune({
        "kind": "Armor",
        "slot": (clean_field(kv.get("type")) or "").capitalize() or None,
        "weight": coerce_float(kv.get("weight")),
        "defense": struct(kv, [("physical", "physical"), ("magic", "magic"),
                               ("fire", "fire"), ("lightning", "lightning"), ("holy", "holy")],
                          float_keys=True),
        "resistance": struct(kv, [("slash", "vs_slash"), ("strike", "vs_strike"),
                                  ("pierce", "vs_pierce"), ("immunity", "immunity"),
                                  ("robustness", "robustness"), ("focus", "focus"),
                                  ("vitality", "vitality"), ("poise", "poise")],
                             float_keys={"slash", "strike", "pierce"}),
        "has_altered": True if kv.get("altered") else None,
        "passive_effects": list_field(kv.get("effects")),
    })

ITEM_CATEGORY_CANON = {
    # wiki variants (lowercased) -> canonical category
    "key item": "Key Item",
    "tool": "Tool",
    "talisman": "Talisman",
    "incantation": "Incantation",
    "sorcery": "Sorcery",
    "crafting material": "Crafting Material",
    "material": "Crafting Material",
    "bolstering material": "Bolstering Material",
    "ash of war": "Ash of War",
    "spirit ashes": "Spirit Ashes",
    "ashes": "Spirit Ashes",
    "ammo": "Ammo",
    "ammunition": "Ammo",
    "bolt": "Ammo",
    "greatbolt": "Ammo",
}

def canon_category(raw):
    v = clean_field(raw)
    return ITEM_CATEGORY_CANON.get(v.lower(), v) if v else v

def build_item(kv, sections, id_set, alias, wt=""):
    # tiers for stackable/combined pages: rows like "* [1] ..." are hard to parse
    # reliably; capture a light tier table only if an obvious list is present.
    return prune({
        "kind": "Item",
        "category": canon_category(kv.get("type")),
        "effect": clean_field(kv.get("item_effect")),
        "fp_cost": coerce_number(kv.get("fp_cost")),
        "slots_used": coerce_number(kv.get("slots_used")),
        "spell_reqs": struct(kv, [("int", "int_req"), ("fai", "fai_req"), ("arc", "arc_req")]),
        "weight": coerce_float(kv.get("weight")),
        "required_items": refs_from(kv.get("required_items", ""), id_set, alias) or None,
        "buy_price": coerce_number(kv.get("buy_price")),
        "buy_currency": price_currency(kv.get("buy_price")),
        "sell_price": coerce_number(kv.get("sell_price")),
    })

def price_currency(raw: str | None) -> str | None:
    """The item a price is paid in when it isn't runes: "1 [[Dragon Heart]]"
    -> "Dragon Heart". None for runes, the usual case."""
    m = re.search(r"\d\s*\[\[([^\]|]+)", raw or "")
    if not m or m.group(1).strip().lower().startswith("rune"):
        return None
    return re.sub(r"(?<!s)s$", "", m.group(1).strip())  # "Dragon Hearts" -> "Dragon Heart"

BUILDERS = {
    "Character": build_character, "Location": build_location,
    "Weapon": build_weapon, "Armor": build_armor, "Item": build_item,
}

# ── entity assembly ──────────────────────────────────────────────────────────
_alias_inv: dict[str, list[str]] | None = None

def aliases_for(title: str, alias: dict[str, str]) -> list[str] | None:
    """Wiki redirect names pointing at this page ('Malenia' -> 'Malenia, Blade
    of Miquella'). The alias map passed around is slugified for ref resolution,
    so the display-form names are re-read from the raw cache, inverted once,
    keyed by canonical slug."""
    global _alias_inv
    if _alias_inv is None:
        _alias_inv = {}
        for redirect, canon in (load_alias_cache() or {}).items():
            _alias_inv.setdefault(slugify(canon), []).append(redirect)
    # search is case-insensitive, so "Rauh Ruins"/"Rauh ruins" redirects are one name
    names, seen = [], {title.lower()}
    for a in sorted(_alias_inv.get(slugify(title), [])):
        if a.lower() not in seen:
            names.append(a)
            seen.add(a.lower())
    return names or None

# Story reveals the cross-entity rule below can't detect (the alias is a title,
# not another entity's full name). Keyed by entity id, aliases lowercased.
ALIAS_EXCLUDE = {
    "maliketh-the-black-blade": {"beast clergyman"},  # Gurranq's title
}

def keep_aliases_specific(entities: list[dict]) -> None:
    """Drop every alias that could point at more than one entity: aliases equal
    to another entity's name (with or without punctuation) and aliases shared
    by several entities. Wiki redirects like Gurranq -> Maliketh or
    Margit -> Morgott are story reveals, and an alias must find one entity."""
    def key(s):
        return unpunctuate(s).lower()
    name_owner = {}
    for e in entities:
        name_owner.setdefault(e["name"].lower(), set()).add(e["id"])
        name_owner.setdefault(key(e["name"]), set()).add(e["id"])
    alias_owner = {}
    for e in entities:
        for a in e.get("aliases") or []:
            alias_owner.setdefault(key(a), set()).add(e["id"])
    for e in entities:
        if not e.get("aliases"):
            continue
        kept = []
        for a in e["aliases"]:
            other_names = (name_owner.get(a.lower(), set()) | name_owner.get(key(a), set())) - {e["id"]}
            if other_names or len(alias_owner[key(a)]) > 1:
                continue
            if a.lower() in ALIAS_EXCLUDE.get(e["id"], set()):
                continue
            kept.append(a)
        if kept:
            e["aliases"] = kept
        else:
            del e["aliases"]

# Words scraped from "how to obtain" text that name a method, not a place or
# thing: "Loot", "Craftable", a starting class. Never references.
REF_LABELS = {
    "loot", "craftable", "crafting", "crafted", "runes", "purchase", "journey",
    "origin", "unobtainable", "various", "unknown", "none", "cut content",
    "unused content", "cut", "keepsake", "keepsakes", "character creation",
    "relics", "exceedingly rare to find", "online", "invasion", "altering",
    "adjusting", "armor adjustment", "list", "class", "adversary", "illusory wall",
    "astrologer", "bandit", "confessor", "hero", "prisoner", "prophet",
    "samurai", "vagabond", "warrior", "wretch",
}
# Skipped list pages that name a real item family ("drops Smithing Stones"):
# no single entity, but worth printing as text.
ITEM_FAMILY_PAGES = {
    "smithing-stones": "Smithing Stones", "somber-smithing-stones": "Somber Smithing Stones",
    "golden-runes": "Golden Runes", "grave-glovewort": "Grave Glovewort",
    "ghost-glovewort": "Ghost Glovewort", "crystal-tear": "Crystal Tears",
}
# Entities that prose links to generically ("rest at a [[Sites of Grace|Site of
# Grace]]"): searchable, but never where something is found.
GENERIC_REF_TARGETS = {"sites-of-grace"}
REF_MARKUP = re.compile(r"<!--|-->|\{\{|\}\}|\[\[|\]\]|[<>]")
REF_ID_SHAPE = re.compile(r"[a-z0-9]+(?:-[a-z0-9]+)*")

def clean_refs(entities: list[dict], skipped: set[str]) -> dict[str, int]:
    """Second pass over every reference field, once all entities exist:
    resolve display names, aliases and site-of-grace names to entity ids,
    drop non-references (method labels, markup, list/hub pages, stray link
    fragments), and keep anything else as plain text for the card to print."""
    ids = {e["id"] for e in entities}
    names: dict[str, set[str]] = {}
    for e in entities:
        for n in [e["name"]] + list(e.get("aliases") or []):
            names.setdefault(n.lower(), set()).add(e["id"])
    graces: dict[str, set[str]] = {}
    for e in entities:
        if e["id"] == "sites-of-grace":          # list page holding every grace
            continue
        for g in (e["variant"] or {}).get("graces") or []:
            graces.setdefault(g.lower(), set()).add(e["id"])
    # a grace listed by both a place and its region belongs to the place
    region_of = {e["id"]: (e["variant"] or {}).get("region") for e in entities}
    def ancestors(i, seen=()):
        r = region_of.get(i)
        return set() if not r or r in seen else {r} | ancestors(r, seen + (i,))
    for g, owners in graces.items():
        parents = set().union(*(ancestors(o) for o in owners))
        graces[g] = (owners - parents) or owners
    stats = {"entity": 0, "text": 0, "dropped": 0}

    def fix(r: str):
        low = r.strip().lower()
        if r in ids:
            out = r
        elif not low or low in REF_LABELS or REF_MARKUP.search(r):
            out = None
        elif len(names.get(low, ())) == 1:
            out = next(iter(names[low]))
        elif slugify(r) in ids:
            out = slugify(r)
        elif len(graces.get(low, ())) == 1:
            out = next(iter(graces[low]))          # a grace stands for its location
        elif slugify(r) in ITEM_FAMILY_PAGES:
            out = ITEM_FAMILY_PAGES[slugify(r)]
        elif slugify(r) in skipped or REF_ID_SHAPE.fullmatch(r):
            out = None                             # hub page / link fragment
        else:
            out = r.strip()                        # real text: printed as-is
        if out in GENERIC_REF_TARGETS:
            out = None
        stats["dropped" if out is None else "entity" if out in ids else "text"] += 1
        return out

    def fix_list(xs, self_id):
        out = []
        for x in xs or []:
            y = fix(x)
            if y is not None and y != self_id and y not in out:
                out.append(y)
        return out or None

    for e in entities:
        e["found_at"] = fix_list(e.get("found_at"), e["id"])
        v = e["variant"]
        if not v:
            continue
        for k in ("sub_regions", "bosses", "npcs", "notable_loot", "required_items"):
            if k in v:
                v[k] = fix_list(v[k], e["id"])
        if v.get("region"):
            v["region"] = fix(v["region"])
        for facet, k in (("combat", "drops"), ("quest", "shop")):
            if v.get(facet) and k in v[facet]:
                v[facet][k] = fix_list(v[facet][k], e["id"])
        if v.get("relations"):
            for k in list(v["relations"]):
                if k != "tier":
                    v["relations"][k] = fix_list(v["relations"][k], e["id"])
        for k in [k for k, x in v.items() if x is None and k != "kind"]:
            del v[k]
        for facet in ("combat", "quest", "relations"):
            if isinstance(v.get(facet), dict):
                for k in [k for k, x in v[facet].items() if x is None]:
                    del v[facet][k]
                if facet == "relations" and set(v[facet]) == {"tier"}:
                    del v[facet]
    for e in entities:
        if e.get("found_at") is None:
            e.pop("found_at", None)
    return stats

def unpunctuate(name: str) -> str:
    """The name as people type it without punctuation: apostrophes, periods,
    commas, colons and brackets dropped; hyphens and slashes become spaces.
    "Malenia's Armor" -> "Malenias Armor", "Hammer-Helm" -> "Hammer Helm"."""
    s = re.sub(r"[-/]", " ", name)
    s = re.sub(r"['’.,:;!?()\[\]\"]", "", s)
    return re.sub(r"\s+", " ", s).strip()

def normalize(page: dict, id_set: set[str], alias: dict[str, str]) -> dict | None:
    title, wt = page["title"], page["wikitext"]
    if ":" in title and title.split(":")[0] in ("Category", "Template", "File", "User"):
        return None
    wt = re.sub(r"\{\{\s*(?:subst:)?PAGENAME\s*\}\}", title, wt, flags=re.I)
    wt = re.sub(r"<!--.*?-->", "", wt, flags=re.S)  # editor comments, never content
    cats = set(page.get("categories", []))
    if is_nightreign_only(title, wt, cats):
        return None
    # game-name templates would otherwise be stripped ("is a boss in.")
    wt = re.sub(r"\{\{\s*ER\s*\}\}", "Elden Ring", wt)
    wt = re.sub(r"\{\{\s*sote\s*(\|[^}]*)?\}\}", "Shadow of the Erdtree", wt, flags=re.I)
    wt = re.sub(r"\{\{\s*(\d+\.\d+(?:\.\d+)?)\s*\}\}", r"patch \1", wt)  # {{1.00}} = game version
    # Nightreign is out of scope: drop "... and Bosses in {{ERN}}" clauses and
    # "It also appears in {{ERN}}." sentences on pages kept for the base game
    wt = re.sub(r" and [^.,\n]*?\{\{\s*ERN\s*\}\}", "", wt)
    wt = re.sub(r"(?:(?<=[.!?])|(?<=^[*#]))[ \t]*[^.!?\n]*\{\{\s*ERN\s*\}\}[^.!?\n]*[.!?]", "", wt, flags=re.M)
    templates = all_infobox_templates(wt)
    kind = classify(templates, cats, title)
    if kind == "Skip":
        return None
    name_kv, kv = parse_infobox(wt)
    lead, secs = split_sections(wt)

    # description: prefer lead paragraph, else Description/Overview section,
    # else the {{Description |EN=...}} template (stub pages have only that)
    desc = clean_text(lead)
    if not desc:
        for s in secs:
            if s["heading"].lower() in ("description", "overview"):
                desc = body_to_text(s["raw"]); break
    if not desc:
        desc = description_template_text(wt)
    if not desc:
        qm = re.search(r"\{\{\s*quote\s*\|\s*text\s*=\s*(.*?)(?=\n?\s*\||\}\})", wt, re.S | re.I)
        if qm:
            desc = body_to_text(qm.group(1))

    used_headings = {"description", "overview"}
    sections_out = []
    for s in secs:
        h = s["heading"]
        hl = h.lower()
        if hl in CHROME or hl in used_headings or "nightreign" in hl:  # spin-off: out of scope
            continue
        body = body_to_text(mark_subheads(s["raw"]))
        body = re.sub(r"(?m)^(?!" + SUBHEAD + r")(\S.*?)\s*=\s*$", TAB + r"\1:", body)  # <tabber> tab "Name ="
        body = re.sub(SUBHEAD + r"(\d\d)(.*?)\s*=\s*$", SUBHEAD + r"\1\2:", body, flags=re.M)
        body = drop_empty_labels(body)
        if body:
            sections_out.append({"heading": h, "tier": tier_for(h), "body": body})

    found_at = refs_from(kv.get("location", ""), id_set, alias)
    for s in secs:
        if s["heading"].lower() == "acquisition":
            found_at += sec_link_refs(s["raw"], id_set, alias) or []
    if kv.get("obtained"):
        found_at += refs_from(kv["obtained"], id_set, alias)

    entity = {
        "id": slugify(title),
        "name": title,
        "image": clean_field(kv.get("image")),
        "aliases": aliases_for(title, alias),
        "description": CJK_PAREN.sub("", re.split(r"\s*\|\s*\w+\s*=", desc)[0]).strip() or None,
        "sections": sections_out or None,
        "found_at": list(dict.fromkeys(found_at)) or None,
        "variant": None if kind == "Concept" else BUILDERS[kind](kv, secs, id_set, alias, wt),
    }
    if kind == "Character":
        entity["variant"]["is_boss"] = is_boss(title, templates, cats)
        if title in HP_OVERRIDES and not (entity["variant"].get("combat") or {}).get("hp"):
            entity["variant"].setdefault("combat", {})["hp"] = HP_OVERRIDES[title]
        runes = BOSS_TABLE_RUNES.get(title) or RUNES_OVERRIDES.get(title)
        if runes and not (entity["variant"].get("combat") or {}).get("runes"):
            entity["variant"].setdefault("combat", {})["runes"] = runes
    # character aka names are search names too: fold them into aliases,
    # then add a punctuation-free spelling of every name ("malenias armor")
    names = list(entity["aliases"] or [])
    seen = {n.lower() for n in names} | {title.lower()}
    for a in (entity["variant"] or {}).get("aka") or []:
        if a.lower() not in seen:
            names.append(a)
            seen.add(a.lower())
    for n in [title] + list(names):
        bare = unpunctuate(n)
        if bare and bare.lower() not in seen:
            names.append(bare)
            seen.add(bare.lower())
    entity["aliases"] = sorted(names) or None
    return prune(entity) | {"variant": entity["variant"]}  # keep variant even if None

# ── main ─────────────────────────────────────────────────────────────────────
def load_cache() -> dict | None:
    if os.path.exists(CACHE):
        with open(CACHE) as f:
            return json.load(f)
    return None

def save_cache(pages: dict):
    os.makedirs(os.path.dirname(CACHE), exist_ok=True)
    with open(CACHE, "w") as f:
        json.dump(pages, f)

def load_alias_cache() -> dict | None:
    if os.path.exists(ALIAS_CACHE):
        with open(ALIAS_CACHE) as f:
            return json.load(f)
    return None

def save_alias_cache(alias: dict):
    os.makedirs(os.path.dirname(ALIAS_CACHE), exist_ok=True)
    with open(ALIAS_CACHE, "w") as f:
        json.dump(alias, f)

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=None, help="max pages per category (testing)")
    ap.add_argument("--refresh", action="store_true", help="ignore cache, re-crawl")
    ap.add_argument("--normalize-only", action="store_true", help="skip crawl, use cache")
    ap.add_argument("--out", default=DEFAULT_OUT)
    args = ap.parse_args()

    pages = None if args.refresh else load_cache()
    if pages is None and not args.normalize_only:
        visited: set[str] = set()
        all_titles: set[str] = set()
        for cat in SOURCE_CATEGORIES:
            print(f"  enumerating Category:{cat} (+subcats) ...", flush=True)
            got = list_category(cat, visited)
            all_titles |= got
            print(f"    {len(got)} pages (total {len(all_titles)})")
        titles = sorted(all_titles)
        if args.limit:
            titles = titles[:args.limit]
        print(f"  fetching content for {len(titles)} pages ...", flush=True)
        pages = fetch_pages(titles)
        save_cache(pages)
    elif pages is None:
        sys.exit("No cache found; run without --normalize-only first.")
    else:
        print(f"  using cached {len(pages)} pages")

    # redirect alias map: {redirect-title-slug -> canonical-title-slug}
    raw_alias = None if args.refresh else load_alias_cache()
    if raw_alias is None and not args.normalize_only:
        print(f"  fetching redirect aliases for {len(pages)} pages ...", flush=True)
        raw_alias = fetch_aliases(sorted(pages))
        save_alias_cache(raw_alias)
    raw_alias = raw_alias or {}
    alias = {slugify(a): slugify(c) for a, c in raw_alias.items()}
    print(f"  {len(alias)} redirect aliases loaded")

    id_set = {slugify(t) for t in pages}
    BOSS_TABLE_RUNES.update(boss_table_runes(pages))
    entities, by_kind, skipped = [], {}, set()
    for page in pages.values():
        e = normalize(page, id_set, alias)
        if e is None:
            skipped.add(slugify(page["title"]))
            continue
        entities.append(e)
        k = e["variant"]["kind"] if e["variant"] else "Concept(nil)"
        by_kind[k] = by_kind.get(k, 0) + 1

    keep_aliases_specific(entities)
    ref_stats = clean_refs(entities, skipped)
    print("  references: " + ", ".join(f"{k} {v}" for k, v in ref_stats.items()))
    entities.sort(key=lambda e: e["id"])
    os.makedirs(os.path.dirname(args.out), exist_ok=True)
    with open(args.out, "w") as f:
        json.dump(entities, f, ensure_ascii=False, indent=2)

    write_sources(entities, os.path.join(os.path.dirname(args.out), "SOURCES.txt"))

    print(f"\n  wrote {len(entities)} entities -> {args.out}")
    for k in sorted(by_kind):
        print(f"    {k:16} {by_kind[k]}")

def write_sources(entities: list[dict], path: str) -> None:
    """The wiki page each entity was built from: the attribution CC BY-SA
    asks for. Each page's history lists its authors."""
    with open(path, "w") as f:
        f.write("Sources of data/entities.json\n\n"
                "Each entry was built from the Elden Ring Wiki page below\n"
                "(Fandom, CC BY-SA 3.0). The authors of each page are listed\n"
                "in its history: add ?action=history to the link.\n\n")
        for e in sorted(entities, key=lambda e: e["name"].lower()):
            url = "https://eldenring.fandom.com/wiki/" + urllib.parse.quote(
                e["name"].replace(" ", "_"), safe="/:,()'!*-._~")
            f.write(f"{e['name']}\t{url}\n")
    print(f"  wrote sources -> {path}")

if __name__ == "__main__":
    main()
