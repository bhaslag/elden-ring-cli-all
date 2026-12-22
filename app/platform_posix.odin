#+build linux, darwin, freebsd, openbsd, netbsd
// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:os"
import "core:sys/posix"

// What differs on Linux and macOS: the command line and the picker's raw
// keyboard input (termios). Windows versions are in platform_windows.odin.

// The command line, program name first, in UTF-8.
command_line :: proc() -> []string {
	return os.args
}

Saved_Keyboard :: posix.termios

// Keys one at a time, not echoed; Ctrl-C, Ctrl-S and Enter arrive as bytes.
raw_mode_on :: proc() -> (saved: Saved_Keyboard, ok: bool) {
	if posix.tcgetattr(posix.STDIN_FILENO, &saved) != .OK {
		return saved, false
	}
	raw := saved
	raw.c_lflag -= {.ICANON, .ECHO, .ISIG, .IEXTEN}
	raw.c_iflag -= {.IXON, .ICRNL}
	raw.c_cc[.VMIN] = 1
	raw.c_cc[.VTIME] = 0
	return saved, posix.tcsetattr(posix.STDIN_FILENO, .TCSAFLUSH, &raw) == .OK
}

raw_mode_off :: proc(saved: Saved_Keyboard) {
	saved := saved
	posix.tcsetattr(posix.STDIN_FILENO, .TCSAFLUSH, &saved)
}

// Waits for input; returns the UTF-8 bytes of one key, or a paste.
read_keys :: proc(buf: []byte) -> int {
	return int(posix.read(posix.STDIN_FILENO, raw_data(buf), len(buf)))
}
