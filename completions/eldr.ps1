# SPDX-License-Identifier: GPL-3.0-or-later
# PowerShell completion for eldr: Tab completes names and options.
# Works in Windows PowerShell 5.1 and PowerShell 7 (Windows, macOS, Linux).
# Install: add this line to your profile (open it with `notepad $PROFILE`):
#   . C:\path\to\eldr.ps1
# cmd.exe has no custom Tab completion: run `eldr` alone for the picker.
Register-ArgumentCompleter -Native -CommandName eldr, eldr.exe -ScriptBlock {
    param($wordToComplete, $commandAst, $cursorPosition)
    # the word as typed may still have its quotes: "'Malenia, B"
    $word = $wordToComplete.Trim("'", '"')
    # eldr prints UTF-8; read it as UTF-8 or accents come out garbled
    $saved = [Console]::OutputEncoding
    try {
        [Console]::OutputEncoding = [System.Text.Encoding]::UTF8
        $names = @(eldr --complete $word 2>$null)
    } finally {
        [Console]::OutputEncoding = $saved
    }
    foreach ($name in $names) {
        $text = $name
        if ($name -match "[^\w.:+-]") {
            # single quotes keep everything literal; a quote inside is doubled
            $text = "'" + ($name -replace "'", "''") + "'"
        }
        [System.Management.Automation.CompletionResult]::new($text, $name, 'ParameterValue', $name)
    }
}
