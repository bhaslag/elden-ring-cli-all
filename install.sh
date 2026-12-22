#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds eldr and installs it for the current user (Linux, macOS).
#   ./install.sh              build, install to ~/.local/bin, set up Tab completion
#   ./install.sh --yes        don't ask before adding the zsh lines to ~/.zshrc
#   ./install.sh --uninstall  remove everything this script added
#   BIN_DIR=/other/dir ./install.sh   install somewhere else
set -eu

cd "$(dirname "$0")"

BIN_DIR="${BIN_DIR:-$HOME/.local/bin}"
BASH_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/bash-completion/completions/eldr"
FISH_FILE="${XDG_CONFIG_HOME:-$HOME/.config}/fish/completions/eldr.fish"
ZSH_DIR="$HOME/.zsh/completions"
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
MARK="# added by eldr install.sh"

yes=no
uninstall=no
for arg in "$@"; do
	case $arg in
	--yes | -y) yes=yes ;;
	--uninstall) uninstall=yes ;;
	--help | -h)
		sed -n '3,7p' "$0" | sed 's/^# //'
		exit 0
		;;
	*)
		echo "Unknown option: $arg (see --help)" >&2
		exit 2
		;;
	esac
done

# Rewrites ~/.zshrc in place (through a symlink, if it is one).
write_zshrc() {
	cat "$1" >"$ZSHRC"
	rm -f "$1"
}

if [ "$uninstall" = yes ]; then
	rm -f "$BIN_DIR/eldr" "$BASH_FILE" "$FISH_FILE" "$ZSH_DIR/_eldr"
	if [ -f "$ZSHRC" ] && grep -qF "$MARK" "$ZSHRC"; then
		grep -vF "$MARK" "$ZSHRC" >"$ZSHRC.eldr-tmp" || true
		write_zshrc "$ZSHRC.eldr-tmp"
		echo "Removed the eldr lines from $ZSHRC"
	fi
	echo "Removed eldr."
	exit 0
fi

# 1. Build
if ! command -v odin >/dev/null 2>&1; then
	echo "The Odin compiler is needed to build eldr, and it isn't installed." >&2
	echo "Get it from https://odin-lang.org/docs/install/" >&2
	echo "  (Arch: sudo pacman -S odin   macOS: brew install odin)" >&2
	exit 1
fi
echo "Building..."
odin build app -out:eldr

# 2. Install the program
mkdir -p "$BIN_DIR"
cp eldr "$BIN_DIR/eldr.tmp"
chmod 755 "$BIN_DIR/eldr.tmp"
mv -f "$BIN_DIR/eldr.tmp" "$BIN_DIR/eldr" # replaces it even while it's running
echo "Installed $BIN_DIR/eldr"

# 3. Tab completion. Each shell needs eldr on PATH to use it.
if command -v fish >/dev/null 2>&1; then
	mkdir -p "$(dirname "$FISH_FILE")"
	cp completions/eldr.fish "$FISH_FILE"
	echo "fish: Tab completion installed"
fi

if command -v bash >/dev/null 2>&1; then
	mkdir -p "$(dirname "$BASH_FILE")"
	cp completions/eldr.bash "$BASH_FILE"
	found=no
	for f in /usr/share/bash-completion/bash_completion \
		/opt/homebrew/etc/profile.d/bash_completion.sh \
		/usr/local/etc/profile.d/bash_completion.sh; do
		[ -f "$f" ] && found=yes
	done
	if [ "$found" = yes ]; then
		echo "bash: Tab completion installed"
	else
		echo "bash: Tab completion installed; it needs the bash-completion package"
		echo "      (Linux: your package manager; macOS: brew install bash-completion@2)"
	fi
fi

# zsh only finds completions through lines in ~/.zshrc, so ask first.
case "${SHELL:-}" in *zsh) uses_zsh=yes ;; *) uses_zsh=no ;; esac
[ -f "$ZSHRC" ] && uses_zsh=yes
if command -v zsh >/dev/null 2>&1 && [ "$uses_zsh" = yes ]; then
	mkdir -p "$ZSH_DIR"
	cp completions/_eldr "$ZSH_DIR/_eldr"
	if [ -f "$ZSHRC" ] && grep -qF "$MARK" "$ZSHRC"; then
		echo "zsh: Tab completion installed"
	else
		answer=n
		if [ "$yes" = yes ]; then
			answer=y
		elif [ -t 0 ]; then
			printf "zsh: Tab completion needs 1-2 lines added to %s. Add them? [Y/n] " "$ZSHRC"
			read -r answer || answer=n
			answer=${answer:-y}
		fi
		case $answer in
		[Yy]*)
			touch "$ZSHRC"
			if grep -q "compinit\|oh-my-zsh" "$ZSHRC"; then
				# compinit already runs: the folder must be added before it
				{
					echo "fpath=(~/.zsh/completions \$fpath) $MARK"
					cat "$ZSHRC"
				} >"$ZSHRC.eldr-tmp"
			else
				{
					cat "$ZSHRC"
					echo "fpath=(~/.zsh/completions \$fpath) $MARK"
					echo "autoload -U compinit && compinit $MARK"
				} >"$ZSHRC.eldr-tmp"
			fi
			write_zshrc "$ZSHRC.eldr-tmp"
			echo "zsh: Tab completion installed"
			;;
		*)
			echo "zsh: to get Tab completion, add this to $ZSHRC before compinit runs:"
			echo "      fpath=(~/.zsh/completions \$fpath)"
			;;
		esac
	fi
fi

# 4. PATH
case ":$PATH:" in
*":$BIN_DIR:"*) ;;
*)
	echo
	echo "$BIN_DIR is not on your PATH yet. Add it:"
	echo "  fish:      fish_add_path $BIN_DIR"
	echo "  bash/zsh:  add  export PATH=\"$BIN_DIR:\$PATH\"  to ~/.bashrc or ~/.zshrc"
	;;
esac

echo
echo "Done. Open a new terminal, then try:  eldr margit   or just  eldr"
