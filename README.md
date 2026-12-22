# eldr

Look up Elden Ring bosses, weapons, armor, items, places, characters and lore
from the terminal. Runs on Linux, macOS and Windows. Works offline: the data
is built into the program.

```
$ eldr margit
Margit, the Fell Omen
Boss

Margit the Fell Omen is a boss in Elden Ring.

Race           Numen (Golden Lineage)
Affiliation    Golden Order
HP             4,174
Runes          12,000
Found at       Stormveil Castle, Capital Outskirts
...
Hidden (spoilers): Relations, Encounters
To see them: eldr --spoilers Margit, the Fell Omen
```

## Install

### 1. Get the Odin compiler

eldr is written in [Odin](https://odin-lang.org) and is built on your machine.

| OS      | Install Odin                                                                 |
|---------|------------------------------------------------------------------------------|
| Arch    | `sudo pacman -S odin`                                                        |
| macOS   | `brew install odin`                                                          |
| Others  | see [odin-lang.org/docs/install](https://odin-lang.org/docs/install/)        |
| Windows | see the link above; Odin also needs Visual Studio Build Tools with "Desktop development with C++" |

### 2. Run the installer

From the project folder:

**Linux, macOS**

```
./install.sh
```

**Windows** (PowerShell)

```
powershell -ExecutionPolicy Bypass -File install.ps1
```

The installer:

1. builds `eldr`;
2. copies it to `~/.local/bin` (Windows: `%LOCALAPPDATA%\Programs\eldr`, which
   it adds to your PATH);
3. sets up Tab completion for the shells you have. fish and bash need no
   changes to your config. zsh needs a line in `~/.zshrc`, and PowerShell a
   line in your profile: the installer asks before adding them.

Open a new terminal afterwards.

**Installer options**

| install.sh        | install.ps1   | What it does                                          |
|-------------------|---------------|-------------------------------------------------------|
| `--yes`, `-y`     | `-Yes`        | Add the zsh / PowerShell profile line without asking  |
| `--uninstall`     | `-Uninstall`  | Remove everything the installer added                 |
| `--help`, `-h`    |               | Show the options                                      |
| `BIN_DIR=/dir ./install.sh` |     | Install somewhere other than `~/.local/bin`           |

If `~/.local/bin` isn't on your PATH (common on macOS), the installer says so
and shows the line to add.

To install by hand instead, see [completions/README.md](completions/README.md).

## Usage

```
eldr [options] <name>
eldr [options]            # no name: search as you type
```

| Option              | What it does                                                  |
|---------------------|---------------------------------------------------------------|
| `-s`, `--spoilers`  | Also show lore and story sections (hidden by default)         |
| `-h`, `--help`      | Show the help                                                 |
| `--complete WORD`   | Print the names that start with WORD, one per line. Used by the Tab completion scripts |

Options can go before or after the name: `eldr -s margit` and
`eldr margit -s` are the same.

### Looking something up

- Case and punctuation don't matter: `eldr malenias armor` finds
  "Malenia's Armor", and `eldr o flame` finds "O, Flame!".
- Short names work: `eldr margit`, `eldr godrick`.
- Quotes are only needed for characters your shell treats as special,
  such as `'` or `&`: `eldr "Ymir's Bell Bearing"`.
- If nothing matches, eldr lists the closest names:

  ```
  $ eldr malena
  No results. Did you mean:
  Malenia, Blade of Miquella
  Melina
  ...
  ```

### Search as you type

Run `eldr` with no name. A list of matches updates with every key.

| Key           | What it does                         |
|---------------|--------------------------------------|
| ↑ ↓           | Choose a match                       |
| Enter         | Show the card and quit               |
| Tab           | Fill in the chosen name              |
| Backspace     | Delete a letter                      |
| Ctrl-U        | Clear what you typed                 |
| Esc, Ctrl-D   | Quit                                 |
| Ctrl-C        | Quit                                 |

`eldr -s` opens it with spoilers on.

### Tab completion

After installing, type part of a name and press Tab: `eldr zwei` + Tab
becomes `eldr Zweihander`. For names with spaces, start with a quote:
`eldr 'malenia, b` + Tab.

### Spoilers

By default a card shows only basic information. Story sections, lore,
relations and questlines are hidden, and the card ends with a list of what was
hidden and the command to see it:

```
Hidden (spoilers): Relations, Encounters
To see them: eldr --spoilers Margit, the Fell Omen
```

### Exit codes

| Code | Meaning                                         |
|------|-------------------------------------------------|
| 0    | Card shown (or `--help`)                        |
| 1    | Nothing found, or the picker was closed         |
| 2    | Wrong usage (unknown option, or no name outside a terminal) |
| 130  | Ctrl-C in the picker                            |

Messages go to stderr, so `eldr margit > margit.txt` saves only the card.
Colors are used only in a terminal, and never when `NO_COLOR` is set.

## How it works

### The data

1. `tools/extract.py` downloads pages from the
   [Elden Ring Wiki on Fandom](https://eldenring.fandom.com) through its API.
   This happens once, when the data is updated, never when you run eldr.
2. It reads each page's infobox and sections and turns them into one record
   per thing: a weapon, a boss, a place. Each record gets a kind (weapon, armor,
   item, location, character, lore), the fields for that kind (HP, scaling,
   weight...), its sections, and links to other records (where it's found,
   what it drops).
3. Every section is marked basic or spoiler. That's what `--spoilers` uses.
4. The result is `data/entities.json`: about 3,600 records.

### The program

1. **Built in.** `data/entities.json` is embedded into the program when it's
   compiled (Odin's `#load`), so eldr is one file and needs nothing else.
2. **Loading.** At start, eldr reads the records into Odin structs and
   checks them. Bad data stops it with a message instead of showing wrong
   information. Links between records become direct references.
3. **Search.** A name is looked up in this order:
   1. the exact name, ignoring capitals;
   2. an alias (another name for the same thing);
   3. the name with punctuation ignored;
   4. otherwise, the closest names are listed.

   The picker and "Did you mean" share one ranking: exact match, then names
   that start with what you typed, then a later word that does, then names
   that contain it, then one-letter typos. Real names come before aliases.
   Things mentioned often in the game data come first, so `male` shows
   Malenia before Malenia's Gauntlet.
4. **Card.** The card shows the header, the description, the facts for that
   kind of record, and the sections allowed by the spoiler setting.
5. **Platforms.** Everything is shared except reading single keys for the
   picker and reading the command line: `app/platform_posix.odin` (Linux,
   macOS) and `app/platform_windows.odin`.

### Project layout

```
app/                 the program (Odin)
  main.odin          loading the data, options, lookup
  match.odin         search ranking, --complete
  card.odin          the card
  interactive.odin   the search-as-you-type picker
  resolve.odin       links between records
  helpers.odin       reading JSON values
  platform_*.odin    per-OS keyboard and command line
data/entities.json   the data
tools/extract.py     builds the data from the wiki
completions/         Tab completion for bash, zsh, fish, PowerShell
install.sh           installer for Linux, macOS
install.ps1          installer for Windows
```

### Building by hand

```
odin build app -out:eldr          # Linux, macOS
odin build app -out:eldr.exe      # Windows
```

### Updating the data

Needs [uv](https://docs.astral.sh/uv/). From the project folder:

```
uv run --python 3.11 tools/extract.py                   # download and rebuild
uv run --python 3.11 tools/extract.py --normalize-only  # rebuild from the saved pages
```

Then rebuild eldr. See [tools/README.md](tools/README.md).

## Licence

eldr is two kinds of work with two licences:

| Part | Licence |
|------|---------|
| The code: `app/`, `tools/`, `completions/`, the install scripts | [GNU GPL version 3 or later](LICENSE) |
| The game data: `data/`, `tools/cache/` | [CC BY-SA 3.0](data/LICENSE), from the [Elden Ring Wiki](https://eldenring.fandom.com) |

The data comes from the Elden Ring Wiki on Fandom and its authors.
[data/SOURCES.txt](data/SOURCES.txt) links each entry to its wiki page, and
[data/README.md](data/README.md) says what was changed. The `eldr` program has
the data built in, so it carries both licences; `eldr --help` says so.

Copyright (C) 2026 Bill

This program is free software: you can redistribute it and/or modify it
under the terms of the GNU General Public License as published by the Free
Software Foundation, either version 3 of the License, or (at your option)
any later version. It is distributed WITHOUT ANY WARRANTY; see
[LICENSE](LICENSE) for details.

Elden Ring is a trademark of FromSoftware and Bandai Namco. This project is
not affiliated with them or with Fandom.
