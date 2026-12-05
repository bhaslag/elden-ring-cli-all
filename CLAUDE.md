# Elden Ring CLI — project guide

A command-line tool that autocompletes on Elden Ring places, names, and objects
(bosses, weapons, locations, NPCs…) and returns info, lore, and locations.
Written in **Odin**.

## ⚠️ TEACHING MODE — READ FIRST (overrides default behavior)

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
    hand-written strings) and erdb both evaluated and dropped.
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
   (b) Odin side: load + parse into the model — in progress. ← **currently here**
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
