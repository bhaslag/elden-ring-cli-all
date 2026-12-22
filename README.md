# eldr

Look up Elden Ring bosses, weapons, armor, items, places and characters from
the terminal. Works offline: the data is built into the program.

```
eldr margit            # show a card
eldr --spoilers margit # include lore and story sections
eldr                   # search as you type: arrows choose, Enter shows
```

## Install

You need the [Odin compiler](https://odin-lang.org/docs/install/)
(Arch: `sudo pacman -S odin`, macOS: `brew install odin`). On Windows, Odin
also needs Visual Studio Build Tools with "Desktop development with C++".

From the project folder:

**Linux, macOS**

```
./install.sh
```

**Windows** (PowerShell)

```
powershell -ExecutionPolicy Bypass -File install.ps1
```

The installer builds `eldr`, puts it on your PATH and sets up Tab
completion for your shells (bash, zsh, fish, PowerShell). It asks before
changing `~/.zshrc` or your PowerShell profile. To remove everything it
added: `./install.sh --uninstall` or `install.ps1 -Uninstall`.

Manual install steps: [completions/README.md](completions/README.md).

## Data

Built from the [Elden Ring Wiki on Fandom](https://eldenring.fandom.com),
text under CC-BY-SA. `tools/extract.py` rebuilds `data/entities.json`.
