# Installing eldr by hand

The install scripts (`install.sh`, `install.ps1` in the project root) do all
of this for you. These are the same steps, done by hand.

## 1. Build and put eldr on your PATH

Build on the machine you'll use it on (Odin can't link for another OS
without that OS's SDK). The data is built into the program, so the single
file is all you need to copy.

| OS            | Build                              | Copy to (any folder on PATH)   |
|---------------|------------------------------------|--------------------------------|
| Linux         | `odin build app -out:eldr`         | `~/.local/bin/`                |
| macOS         | `odin build app -out:eldr`         | `~/.local/bin/` or `/usr/local/bin/` |
| Windows       | `odin build app -out:eldr.exe` (needs Visual Studio Build Tools, "Desktop development with C++") | a folder listed in your user `Path` |

## 2. Tab completion (optional)

`eldr` alone, with no name, opens the search-as-you-type picker in every
terminal. Tab completion is an extra for your shell:

| Shell                 | File              | Install                                          |
|-----------------------|-------------------|--------------------------------------------------|
| fish                  | `eldr.fish`       | copy to `~/.config/fish/completions/`            |
| zsh (macOS default)   | `_eldr`           | copy to `~/.zsh/completions/`, then in `~/.zshrc`, before `compinit`: `fpath=(~/.zsh/completions $fpath)` |
| bash                  | `eldr.bash`       | copy to `~/.local/share/bash-completion/completions/eldr` (needs the bash-completion package; on macOS `brew install bash-completion@2`), or add `source /path/to/eldr.bash` to `~/.bashrc` |
| PowerShell (Windows, macOS, Linux) | `eldr.ps1` | add `. C:\path\to\eldr.ps1` to your profile (`notepad $PROFILE`) |
| cmd.exe               | none              | cmd has no custom Tab completion; use the picker |
