# SPDX-License-Identifier: GPL-3.0-or-later
# Builds eldr and installs it for the current user (Windows).
#   .\install.ps1              build, install, add to PATH, set up Tab completion
#   .\install.ps1 -Yes         don't ask before adding a line to your PowerShell profile
#   .\install.ps1 -Uninstall   remove everything this script added
# If Windows blocks the script:  powershell -ExecutionPolicy Bypass -File install.ps1
param([switch]$Yes, [switch]$Uninstall)
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

$Dir = Join-Path $env:LOCALAPPDATA 'Programs\eldr'
$Mark = '# added by eldr install.ps1'
# Windows PowerShell 5.1 and PowerShell 7 each have their own profile
$Documents = [Environment]::GetFolderPath('MyDocuments')
$Profiles = @(
    (Join-Path $Documents 'WindowsPowerShell\profile.ps1'),
    (Join-Path $Documents 'PowerShell\profile.ps1')
)

function Get-UserPath { [string][Environment]::GetEnvironmentVariable('Path', 'User') }
function Set-UserPath($Value) { [Environment]::SetEnvironmentVariable('Path', $Value, 'User') }

if ($Uninstall) {
    Remove-Item -Recurse -Force $Dir -ErrorAction SilentlyContinue
    $parts = @((Get-UserPath) -split ';' | Where-Object { $_ -and $_ -ne $Dir })
    Set-UserPath ($parts -join ';')
    foreach ($file in $Profiles) {
        if ((Test-Path $file) -and (Select-String -Path $file -SimpleMatch $Mark -Quiet)) {
            $kept = @(Get-Content $file | Where-Object { $_ -notlike "*$Mark*" })
            Set-Content -Path $file -Value $kept -Encoding UTF8
            "Removed the eldr line from $file"
        }
    }
    'Removed eldr.'
    return
}

# 1. Build
if (-not (Get-Command odin -ErrorAction SilentlyContinue)) {
    Write-Host 'The Odin compiler is needed to build eldr, and it is not installed.'
    Write-Host 'Get it from https://odin-lang.org/docs/install/'
    Write-Host '(it also needs Visual Studio Build Tools, "Desktop development with C++")'
    exit 1
}
'Building...'
odin build app -out:eldr.exe
if ($LASTEXITCODE -ne 0) {
    Write-Host 'The build failed. Odin on Windows needs Visual Studio Build Tools'
    Write-Host 'with "Desktop development with C++" installed.'
    exit 1
}

# 2. Install the program and the completion script
New-Item -ItemType Directory -Force -Path $Dir | Out-Null
Copy-Item -Force -Path 'eldr.exe', 'completions\eldr.ps1' -Destination $Dir
"Installed $Dir\eldr.exe"

# 3. PATH (for new terminals, and for this one)
if (((Get-UserPath) -split ';') -notcontains $Dir) {
    $current = Get-UserPath
    Set-UserPath ((@($current.TrimEnd(';'), $Dir) | Where-Object { $_ }) -join ';')
    "Added $Dir to your PATH"
}
if (($env:Path -split ';') -notcontains $Dir) { $env:Path += ";$Dir" }

# 4. Tab completion: one line in the PowerShell profiles, so ask first
$line = ". `"$Dir\eldr.ps1`" $Mark"
$missing = @($Profiles | Where-Object { -not ((Test-Path $_) -and (Select-String -Path $_ -SimpleMatch $Mark -Quiet)) })
if ($missing.Count -eq 0) {
    'PowerShell: Tab completion installed'
} else {
    $answer = 'n'
    if ($Yes) {
        $answer = 'y'
    } else {
        try {
            $answer = Read-Host 'PowerShell: Tab completion needs one line added to your profile. Add it? [Y/n]'
            if ($answer -eq '') { $answer = 'y' }
        } catch {
            $answer = 'n' # no one to ask
        }
    }
    if ($answer -like 'y*') {
        foreach ($file in $missing) {
            New-Item -ItemType Directory -Force -Path (Split-Path $file) | Out-Null
            Add-Content -Path $file -Value $line -Encoding UTF8
        }
        'PowerShell: Tab completion installed'
        if ((Get-ExecutionPolicy) -eq 'Restricted') {
            'Note: scripts are blocked, so PowerShell skips your profile. To allow it:'
            '  Set-ExecutionPolicy -Scope CurrentUser RemoteSigned'
        }
    } else {
        'PowerShell: to get Tab completion, add this line to your profile (notepad $PROFILE):'
        "  . `"$Dir\eldr.ps1`""
    }
}
'cmd.exe has no Tab completion for programs; run eldr alone there for the picker.'

''
'Done. Open a new terminal, then try:  eldr margit   or just  eldr'
