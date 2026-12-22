#+build windows
// SPDX-License-Identifier: GPL-3.0-or-later
package main

import "core:os"
import win "core:sys/windows"
import "core:unicode/utf16"

// What differs on Windows: the command line and the picker's raw keyboard
// input (console API). With virtual terminal input on, arrows arrive as the
// same "\x1b[A" codes as on Linux.

// The command line, program name first, in UTF-8. os.args comes from the C
// runtime in the old ANSI code page, which garbles names like "Miséricorde".
command_line :: proc() -> []string {
	count: i32
	wide := win.CommandLineToArgvW(win.GetCommandLineW(), &count)
	if wide == nil {
		return os.args
	}
	defer win.LocalFree(wide)
	args := make([]string, count)
	for i in 0 ..< int(count) {
		utf8, _ := win.wstring_to_utf8(wide[i], -1, context.allocator)
		args[i] = utf8
	}
	return args
}

Saved_Keyboard :: win.DWORD

// Keys one at a time, not echoed; Ctrl-C arrives as a key.
raw_mode_on :: proc() -> (saved: Saved_Keyboard, ok: bool) {
	input := win.GetStdHandle(win.STD_INPUT_HANDLE)
	if !win.GetConsoleMode(input, &saved) {
		return saved, false
	}
	mode := saved
	mode &~= win.ENABLE_LINE_INPUT | win.ENABLE_ECHO_INPUT | win.ENABLE_PROCESSED_INPUT
	mode &~= win.ENABLE_VIRTUAL_TERMINAL_INPUT // arrows as key codes, see read_keys
	return saved, bool(win.SetConsoleMode(input, mode))
}

raw_mode_off :: proc(saved: Saved_Keyboard) {
	win.SetConsoleMode(win.GetStdHandle(win.STD_INPUT_HANDLE), saved)
}

// Waits for input; returns the UTF-8 bytes of one key, or a paste. Reads
// key events, which every Windows console supports, and turns them into
// the bytes a Linux terminal sends: up is "\x1b[A", Esc is "\x1b", Enter "\r".
// buf needs at least 128 bytes.
read_keys :: proc(buf: []byte) -> int {
	input := win.GetStdHandle(win.STD_INPUT_HANDLE)
	n := 0
	high: u16 // first half of a character like an emoji, waiting for the second
	for n == 0 || high != 0 {
		events: [32]win.INPUT_RECORD
		count: win.DWORD
		if !win.ReadConsoleInputW(input, &events[0], len(events), &count) || count == 0 {
			return n
		}
		for event in events[:count] {
			if event.EventType != .KEY_EVENT || !event.Event.KeyEvent.bKeyDown {
				continue // key releases, mouse, focus, resize
			}
			key := event.Event.KeyEvent
			unit := key.uChar.UnicodeChar
			text: string
			switch {
			case key.wVirtualKeyCode == win.VK_UP:
				text = "\x1b[A"
			case key.wVirtualKeyCode == win.VK_DOWN:
				text = "\x1b[B"
			case key.wVirtualKeyCode == win.VK_ESCAPE:
				text = "\x1b"
			case unit >= 0xD800 && unit <= 0xDBFF:
				high = unit
			case unit >= 0xDC00 && unit <= 0xDFFF:
				if high != 0 {
					n += utf16.decode_to_utf8(buf[n:], {high, unit})
				}
				high = 0
			case unit != 0:
				n += utf16.decode_to_utf8(buf[n:], {unit})
			}
			if text != "" && n + len(text) <= len(buf) {
				n += copy(buf[n:], text)
			}
			if n > len(buf) - 8 {
				return n // full; the rest of a long paste comes on the next read
			}
		}
	}
	return n
}
