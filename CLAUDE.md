# Elden Ring CLI — project guide

A command-line tool that autocompletes on Elden Ring places, names, and objects
(bosses, weapons, locations, NPCs…) and returns info, lore, and locations.
Written in **Odin**.

## ⚠️ TEACHING MODE ENDED (2026-12-22) — READ FIRST

Bill: "I'm getting tired of this project and I want to move on to something
else, so you're going to be having a heavier hand in coding." **Claude now
writes the Odin code directly** when asked, builds it, and verifies it against
the real data. Keep to Bill's existing structure and policies (loud failure on
bad data, helper procs in `app/helpers.odin`); keep explanations short and
plain. The teaching rules below are kept for history only and no longer apply.

### (Historical) Original teaching mode

This is Bill's **learn-by-doing** project. Bill writes **every line** of the
project's Odin code himself.

**My role is to teach and guide, NOT to write the solution:**
- (a) computer-science concepts, (b) the Odin language & stdlib, (c) best practices.
- **Never** write the project's solution code or hand over "the answer."
- Guide via **Socratic questions** and concept explanations; let Bill derive the code.
- Small **illustrative syntax snippets** that teach an Odin language feature
  (throwaway examples unrelated to his actual solution) are OK. Solving his
  problem for him is not.
- Non-code files (this CLAUDE.md, build config, data-normalization scripts,
  toolchain help) are fine to write directly.
  
**Example of what not to do:**
  "Two loose ends you'll hit and can defer:

  sections: []Section — fine, Section is a type you'll have just written.

  found_at: []Ref — Ref is the union from §7a, union{EntityHandle, string}, and EntityHandle is your distinct int. You can write both now (they're two lines) or stub found_at as []string and come back. I'd write them now — declaring EntityHandle :: distinct int costs nothing and it makes §7a concrete while it's fresh.

  Note that Entity referring to Section, and Ref referring to EntityHandle, means declaration order doesn't matter in Odin the way it does 
  in C — no forward declarations, no header dance. Declare them in whatever order reads best."
  
  - Odin syntax that Bill has not seen yet needs to be hinted at, not given away. In such a case, point him to where he can learn more, or summarize previous syntax/concepts
    that he has already done in the project.
  - Answers being given away; Not acceptable to have Bill simply fill in blanks. He needs to reach for the answers himself.
  - Avoid saying what you'd do unless Bill asks.
  - **Answer the narrow question, then STOP.** A factual question ("is `args` a
    slice?", "what's the exit code for success?") gets the fact and nothing more.
    Do NOT continue into how that fact gets *used* in his solution. Naming a
    stdlib op and pointing to its package = OK; showing the operation applied to
    his data (e.g. `args[1:]`, how to join query words, "cheap, no copy, ready to
    hand to the join") = giving away the answer. When a factual answer starts
    drifting toward "and here's how you'd use it," cut it and hand the discovery
    back: "that's yours to work out — go read X."
  - **Stay on the question Bill asked — do not stray.** When he asks about one
    error or one piece of code ("why does the compiler reject my section
    type?"), address that and only that, then stop. Do NOT append a list of
    other bugs, upcoming problems, or issues elsewhere in the block ("Other
    problems in the same block…"), even if they're real and even if he said
    "check my code" — the review is scoped to the thing he's confused about.
    He will hit the other problems himself and ask; finding them is part of
    the learning. If something unrelated will genuinely block him, at most say
    in one line that there's more waiting once this is fixed — no details.
  - **Point to the door, don't walk him through it.** For stdlib/syntax he hasn't
    used yet, name the package or doc page (pkg.odin-lang.org, the overview) and
    let him find the specific proc/operator and its usage. Don't demonstrate the
    call or its behavior on his behalf.

Bill's background: professional Drupal dev (PHP/CSS/JS, front-end leaning);
completed boot.dev C memory-management course but not yet confident writing C;
**zero prior Odin experience.** Lean on Drupal analogies (content types = structs,
base node fields = shared fields, entity reference = references) — they land well,
but don't overdo it. He needs to learn how think low-level as well.

## Design decisions locked so far

- **Language:** Odin.
- **v1 scope:** one-shot lookup first (`eldr <query>`). Interactive type-as-you-go
  autocomplete is **v2**.
- **Spoilers:** lore is **spoiler-gated** (basic info shown; lore/late-game behind
  a flag or keypress — exact mechanism TBD).
- **Data source:** **Fandom MediaWiki API only** (`eldenring.fandom.com/api.php`).
  A **one-time, build-time Python extractor** (run by Bill, never by users) pulls
  pages via the Action API, parses the infobox templates, normalizes everything into
  one **Entity-shaped JSON dataset**, which is then **bundled** into the program.
  Runtime is fully offline/static — users never hit the network. Re-run the extractor
  to refresh to a newer game patch. Embedding format (JSON-parsed-at-startup vs
  packed binary blob via `#load`) is a later decision.
  - **Why Fandom, not erdb:** erdb (game-file rip) gives clean typed *item* stats but
    covers **items only** (no bosses/NPCs/locations) and the bundled gamedata caps at
    **1.10.0 — pre-Shadow-of-the-Erdtree**. Fandom covers *everything* incl. the DLC,
    is one uniform source (one schema, one extractor), and can be re-snapshotted to the
    current patch. Accepted tradeoff: item stats come from **human-entered wikitext
    infoboxes** (parse-heavy, less numerically precise) — fine for a lore/info tool,
    would be wrong for a damage calculator. `deliton/eldenring-api` (pre-flattened but
    hand-written strings) and erdb both evaluated and dropped. The erdb submodule
    and its `erdb-out/` output were removed from the repo on 2026-12-22.
  - **Type tagging:** an entity's variant is derived from its Fandom **categories**
    (`prop=categories`), e.g. `Category:Bosses` → `BossData`. Categories overlap
    (Margit is Bosses *and* Characters), so the extractor needs an **ordered precedence
    rule** to resolve each page to exactly one variant. `Category:Lore` is a *facet*
    (cross-cutting content flag), not a type — candidate signal for spoiler-gating.
  - **Licensing:** Fandom text is **CC-BY-SA** — bundled data carries attribution +
    share-alike obligations once distributed.
- **Data model:** every searchable thing is an **Entity** (the unifying abstraction,
  = Drupal "node"). Using **Layout B / composition**: shared fields (`name`, `lore`,
  …) live on the `Entity` struct once; a **tagged `union`** field holds the
  type-specific data (`BossData` / `WeaponData` / `LocationData`). Rationale:
  `entity.name` is readable uniformly without a type switch — the search hot path.
  Odin's tagged unions remove the manual C enum-tag bookkeeping.

## Planned steps

0. ✅ Toolchain — `odin` installed (CachyOS repo; pulls clang + llvm21-libs).
1. Data model — Entity struct + variant `*Data` structs + union.  ← **currently here**
   Full taxonomy spec (language-neutral, evidence-based) in **`docs/data-layout.md`**;
   **all §8 decisions now locked.**
   Progress: ✅ **all five variants declared and in the `Variant` union** —
   spine (`Entity`), `Section` + `SpoilerTier`, `Ref :: union {EntityHandle,
   string}` with `EntityHandle :: distinct int`, `ArmorData`, `LocationData`,
   `WeaponData` (Attack/Guard/Scaling/Requirements; `Grade` + `AttackType`
   enums carry `None` at position 0 so zero values are honest), `ItemData`
   (+ `Tier`), `CharacterData` with optional combat/quest facets as
   `Maybe(Combat)` / `Maybe(Quest)` (§8.2 resolved: facet presence IS
   boss-ness/NPC-ness; nil `Ref` = loader bug → panic, nil Entity variant =
   legal lore page). Numeric types verified against wiki values per field
   (f32 only where data is fractional). `Test` stub still declared at top
   of `main.odin`, unused.
   Remaining debt: `relations` stubbed as `[]Ref` (needs the §7 cluster +
   SpoilerTier — in the data it is an **object**: `tier` + arrays keyed by
   relation kind: affiliation 161, allegiance 57, ancestors 45, relatives 33,
   children 24, parents 22, successors 22, siblings 20, descendants 19,
   predecessors 18, partners 16), enum member lists partial (fill from real
   data), scratch experiments still in `main`.
   Also done en route (step 3 preview): exact match (`equal_fold`) + "did you
   mean" suggestions via hand-derived recursive Levenshtein (`my_levenshtein`,
   oracle-tested against `strings.levenshtein_distance`, threshold < 4,
   case-folded).
2. Get data in — (a) ✅ build-time Python **extractor** (`tools/extract.py`, see
   `tools/README.md`): Fandom API → `data/entities.json` (3,380 entities: 1388
   Item / 680 Armor / 484 Weapon / 385 Location / 377 Character / 66 nil-lore;
   raw-page cache in `tools/cache/` makes `--normalize-only` re-runs offline).
   Data-quality fixes done since: graces via screenshot-filename extraction
   (176/385 locations); weapon_class casing canonicalized (42 classes); item
   categories canonicalized (10); numeric fields now ONE JSON type per field —
   floats: all weights, armor defense.*, weapon guard.*, resistance
   slash/strike/pierce; ints: weapon attack.*/requirements.*, item
   fp_cost/slots_used/spell_reqs.*, resistance immunity/robustness/focus/
   vitality/poise. Email removed from UA (privacy plugin blocks it hardcoded).
   Reference cleanup (2026-12-22): regular enemies (`Infobox Enemy`) are now
   Character entities; factions/lore/object/armor-set pages are nil-variant lore
   entities; evergaols are Locations → 3,729 entities. `clean_refs()` second
   pass: display names/aliases/site-of-grace names → entity ids, method labels
   ("Loot", "Craftable", classes), markup, hub/list pages and Nightreign refs
   dropped, item families and other real text kept as text. 95.9% of refs are
   entity ids. §7a resolve done (`app/resolve.odin`): all 12,309 id refs
   become `EntityHandle`s, 527 stay text; checked against the JSON.
   Boss marker: Character variants carry required `is_boss` (boss categories
   or Infobox Boss). "Bosses" list pages skipped.
   Nightreign (spin-off) removed: `is_nightreign_only()` skips pages with a
   Nightreign marker/category and no base-game one (95 pages) → 3,632 entities,
   162 bosses. Pages in both games (Godrick, Tree Sentinel) are kept.
   Result card done (`app/card.odin`, step 4): header colored by kind, facts
   block, Basic sections; Lore/LateGame sections, relations and questline are
   listed as "Hidden (spoilers)". Color only on a terminal, honors NO_COLOR.
   Boss HP/runes: `find_hp()` reads every infobox, "HP:" lines and HP tables
   (total > phases summed > first encounter); `find_runes()` likewise.
   `HP_OVERRIDES` fills 7 blanks from wiki.gg/Fextralife. Boss rule ignores
   "Nightreign bosses" and cut content → 148 bosses, 145 with HP (Logur,
   Madding Hand: no wiki has HP; Stray Mimic Tear copies the player).
   Card prints counts with thousands commas.
   Spoiler gate done: `--spoilers` / `-s` (any position) raises max_tier to
   LateGame; default Basic. Unknown `-` options exit 1. Data only uses
   Basic + Lore tiers.
   CLI plumbing done (step 5): `USAGE` const, `--help`/`-h`; exit 0 found,
   1 nothing found, 2 bad usage; messages on stderr. Exit code is set in a
   variable and applied at the end of main (os.exit before defers won't compile).
   Cleanup done: `my_levenshtein`, `utf8` import and `Tier` struct deleted;
   builds clean with `-vet`. Unknown/non-string variant kind now exits loudly.
   Autocomplete (v2) done:
   - `app/match.odin`: `Search_Index` (punctuation-free keys for names+aliases,
     reference counts as popularity); `rank_matches` orders by match kind
     (exact > prefix > word prefix > contains > typo), name before alias, more
     referenced, shorter. `print_completions` for `--complete WORD` (true
     prefixes only, so shells never shorten what was typed).
   - `app/interactive.odin`: `eldr` with no name in a terminal = picker, raw
     mode via core:sys/posix, always restored. Enter prints card and exits
     (Bill's choice), Esc/Ctrl-D exit 1, Ctrl-C exit 130.
   - `completions/` (bash, zsh `_eldr`, fish): need `eldr` on PATH. fish does
     its own matching, so punctuation-free typing doesn't complete there.
   Cross-platform (Linux, macOS, Windows):
   - Platform code only in `app/platform_posix.odin` (termios) and
     `app/platform_windows.odin` (console key events via ReadConsoleInputW,
     works in every Windows console; `command_line()` via GetCommandLineW
     because os.args on Windows is ANSI-codepage, not UTF-8). The picker loop
     in interactive.odin is shared. Windows hint quoting: double quotes.
   - `completions/eldr.ps1` for PowerShell; `completions/README.md` = install.
   - Verified: Linux fully; Windows build under Wine (picker suite 27/27,
     lookups, accents, cmd.exe hints) — linked by hand with -no-crt against
     Wine's import libs since there's no Windows SDK here; macOS type-checks
     only (arm64 + amd64). eldr.ps1 tested in PowerShell 7.7 on Linux via
     TabExpansion2 (17/17); 1,457 of 1,458 spoiler hints paste into
     PowerShell as-is (Prattling Pate "You're beautiful" is bash-only).
     Not yet run: real Windows, real macOS.
   One-shot search uses the picker's matching: exact name, exact alias, then
   `find_loose` (same name ignoring case/punctuation, unique only: "o flame"
   -> "O, Flame!"), else "Did you mean" = top 8 of `rank_matches`. Old
   Levenshtein suggestion code removed. All 1,156 punctuated names found
   without punctuation; no two entities collide.
   Install scripts: `install.sh` (POSIX sh; ~/.local/bin; fish+bash
   completions copied, zsh lines in ~/.zshrc only after asking or --yes,
   written through symlinks; --uninstall removes marked lines) — 36/36 in
   throwaway homes under bash --posix and zsh sh-emulation. `install.ps1`
   (%LOCALAPPDATA%\Programs\eldr, user PATH, profile line for both
   PowerShell 5.1 and 7 after asking) — 14/14 under PowerShell 7.7 on Linux
   with faked LOCALAPPDATA/Documents (install, rerun, profile line gives Tab
   completion, uninstall keeps user's lines, no-answer/n/Enter, no odin).
   Not tested: the real Windows user-PATH change, Windows PowerShell 5.1.
   README.md rewritten (install, usage/flags/keys/exit codes, how it works,
   layout). Tab after an opening quote ('malenia, b) checked in bash, zsh,
   fish: bash escaped as if unquoted -> eldr.bash now escapes per quote type
   (27/27, each completed command run).
   Licence (Bill chose GPL 3.0 for code): LICENSE = GPL-3.0 text (from
   /usr/share/licenses/spdx), "or later" notice in README; SPDX tag in every
   code file. data/LICENSE = CC BY-SA 3.0; data/README.md (credit, changes);
   data/SOURCES.txt written by extract.py (wiki link per entity, all 3,632
   verified to exist via the API). --help carries the credit + licences.
   Data gaps fixed (extractor): runes also from any infobox's drops line
   ("26,000 [[runes]]"), tables with a Runes column (`table_number`), the
   Remembrance Bosses list page (`BOSS_TABLE_RUNES`), and `RUNES_OVERRIDES`
   (Devonia 16,289; Draconic Tree Sentinel 50,000, wiki.gg). NOT_BOSSES +=
   Great Red Bear (species), Golden Hippopotamus (enemy type), Gurranq (NPC;
   fight = Maliketh), Lionel (Fia's Champions member) -> 144 bosses, only
   Logur + Madding Hand lack runes. Prices in Dragon Hearts: `buy_currency`
   (Odin ItemData field; card "2 Dragon Hearts"). Empty labels dropped by
   `drop_empty_labels` (levels: subheads outside tabs > tab names > subheads
   inside tabs > plain labels): 807 lines, 181 empty sections; no text lost.
   Movesets skip equipment-table headers. Card: NPC with a quest = Character.
   (b) Odin side: load + parse into the model — loader verified field-by-field
   against the JSON (all 3,729 entities). ← **currently here**
   Done: `app/helpers.odin` (`unpack :: proc(json.Value, $T) -> (T, bool)` —
   Bill's first parapoly proc; `unpack_string_array`, `unpack_ref_array`,
   plus `unpack_string` / `unpack_int` / `unpack_f32` key-lookup wrappers
   added for the Character arm); **all five variant arms written** in the
   `switch variant_kind`: Armor (slot via `reflect.enum_from_name`, weight,
   defense loop, resistance loop, has_altered, passive_effects); Location;
   Weapon (class, attack_type, weight, attack, guard, scaling w/ "-"→None,
   requirements, skill, passive_effects); Item (category enum, effect,
   fp_cost, slots_used, spell_reqs, weight, required_items, buy/sell price);
   Character (title/role/race/affiliation/voice via `unpack_string`, aka,
   relations via `unpack_ref_array`, `Combat` facet — hp/poise/phases/runes,
   15-field `Resistances` via a `switch key`, weaknesses, moveset, drops —
   and a `Quest` facet block for questline/shop, then the `CharacterData`
   literal). `Combat.stats` sub-struct dropped (not in data).
   Build status (2026-12-05): **compiles clean**; **run exits on the first
   Character** — `unpack` hits `relations`, which is a JSON object (see §7
   debt under step 1), not an array. Nothing downstream has executed yet.
   Correction to earlier note: `unpack` calls `os.exit(1)` on a type
   mismatch, so a wrong assert is a **hard stop**, not a silent zero —
   discarding `ok` with `_` doesn't change that.
   Bill's declared next pass, still pending: reconcile asserts with the
   data contract (verified 2026-12-05 against entities.json):
   - Integer in data: weapon `attack.*`, weapon `requirements.*`, item
     `fp_cost` / `slots_used` / `spell_reqs.*` / prices, armor resistance
     `immunity`/`robustness`/`focus`/`vitality`/`poise`, all `combat.*`
     numerics incl. `combat.resistances.*` (one outlier: 1 of 133 `hp`
     values is a Float).
   - Float in data: all `weight`, armor `defense.*`, armor resistance
     `slash`/`strike`/`pierce`, weapon `guard.*`.
   - Decide `ResistanceType`'s slash/strike/pierce (declared int, data
     is float).
   Then: 66 null variants stay nil (legal lore pages; the loop currently
   `continue`s past them, dropping the entity), Entity assembly (the
   `Entity` literal + `append(&entities, …)` is written but commented out,
   so `entities` stays empty and the search loop over it is commented out
   too), then §7a two-pass id→handle resolve (`required_items`, `found_at`,
   `drops`, `shop`, `relations.*` hold kebab-case ids).
3. Matching — resolve a query string to an entity (exact first, fuzzy later).
4. Rendering — print a formatted card, spoiler-gated, ANSI color by type.
5. CLI plumbing — args, flags, exit codes.

## Toolchain / environment notes

- `odin version` → `dev-2026-07`. Installed via `sudo pacman -S odin`.
- Build: `odin run .` (compile + run), `odin build .` (compile only).
  Odin sources are in `app/`, so build from there (`#load` path is
  `../data/entities.json`).
- Project lives at `~/Documents/Projects/elden-ring-cli`.
- Host: CachyOS (Arch-based), fish shell. Python tooling uses `uv`, not pip/pipx.
- Also worked on from a Mac: `~/Documents/Projects/elden-ring-cli-all`,
  `odin version` → `dev-2026-09`, zsh. Same repo.

**2026-12-23: `tools/` is no longer published.** Bill dropped it from the repo
(untracked, in `.gitignore`); the extractor and its 15 MB page cache stay on
this machine only, so rebuilding the data still works here. README and
data/README no longer mention it. Old commits still contain it.
