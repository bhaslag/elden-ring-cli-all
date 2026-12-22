# SPDX-License-Identifier: GPL-3.0-or-later
# fish completion for eldr: Tab completes names and options.
# Install: copy to ~/.config/fish/completions/eldr.fish
# fish matches the names itself and doesn't skip punctuation: type
# "malenia'" rather than "malenias" to reach Malenia's Armor.
complete -c eldr -f -a '(eldr --complete (commandline -ct))'
