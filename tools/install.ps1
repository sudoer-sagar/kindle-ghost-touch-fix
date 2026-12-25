<#
Installs (or updates) Hush on a Kindle connected over USB, then ejects it.

  powershell -ExecutionPolicy Bypass -File tools\install.ps1            # finds the Kindle by itself
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Everything
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Drive E:
  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Restore device-backup\hush-2026-12-25-150000

Copies the plugin, the three patches, the launcher scripts and the boot job. Every file first goes onto the Kindle under
another name; only when all of them are there and compared byte for byte do they take their places. A cable that comes out
half way therefore leaves the version that was there before. That version is also kept on the computer (device-backup\):
-Restore puts it back. The Kindle's logs are saved too (device-logs\). Fonts and dictionaries are left alone.
-Everything  for the first time, on a Kindle that has KOReader: also the fonts, the dictionaries, the start at boot, and
             (only if Hush is not there yet) the reading settings; the old ones are kept as *.pre-hush
-NoShield  leaves out the shield against ghost touches (patches\2-hush-touch.lua), for a Kindle with a healthy screen
-NoEject   leaves the drive connected
#>
param([string]$Drive, [switch]$NoEject, [switch]$NoShield, [string]$Restore, [switch]$Everything)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$plugin = 'koreader\plugins\hush.koplugin'
$launcher = 'koreader\koreader.sh'
$job = 'autosetup\koreader_autostart.conf'
# In the order in which they take their places: what others need comes first.
$single = 'koreader\hush-usb-event.sh', 'koreader\hush-usb-line.lua', 'koreader\hush-usb.sh', 'koreader\hush-watch.sh', 'koreader\patches\1-hush-code.lua',
    'koreader\patches\2-hush-speed.lua', 'koreader\patches\2-hush-touch.lua', $launcher, $job
$obsolete = 'koreader\hush-usb-speed.lua', 'koreader\hush-no-touch-reset', 'koreader\hush-touch-reset', 'koreader\hush-input.txt'

function Test-Item($path) { Test-Path -LiteralPath $path -ErrorAction SilentlyContinue }
function Test-Kindle { Test-Item "$Drive\koreader\reader.lua" }
function Remove-Old($path) { if (Test-Item $path) { Remove-Item -LiteralPath $path -Recurse -Force -Confirm:$false } }
# One file takes another's place in a single step: if that fails, the old one is still there.
Add-Type -Namespace Hush -Name Files -MemberDefinition '[DllImport("kernel32.dll", SetLastError = true, CharSet = CharSet.Unicode)] public static extern bool MoveFileEx(string from, string to, int flags);'
function Move-IntoPlace($path) {
    if ([IO.File]::Exists($path)) { [IO.File]::SetAttributes($path, 'Normal') }
    for ($try = 1; ; $try++) {
        if ([Hush.Files]::MoveFileEx("$path.new", $path, 9)) { return } # (9: replace, and write it through)
        $why = [ComponentModel.Win32Exception]::new([Runtime.InteropServices.Marshal]::GetLastWin32Error()).Message
        if ($try -ge 8 -or -not (Test-Kindle)) { throw "$path : $why" }
        Start-Sleep -Milliseconds 400 # (another program may be looking at the new file, a virus scanner for one)
    }
}

if ($Drive) { $Drive = $Drive.Substring(0, 1).ToUpper() + ':' } # (E, E: and E:\ all mean the same)
if (-not $Drive) {
    foreach ($v in Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Removable' }) {
        if (Test-Item "$($v.DriveLetter):\koreader\reader.lua") { $Drive = "$($v.DriveLetter):"; break }
    }
}
if (-not $Drive -or -not (Test-Kindle)) {
    Write-Host 'No Kindle with KOReader found. Plug it in, tap Connect on the Kindle, and run this again.'
    exit 1
}
Write-Host "Kindle found at $Drive"

# Where the files come from: this project, or a backup. (Backups from before 25 December 2026 have all files side by side.)
$from = Join-Path $root 'kindle-root'
$flat = $false
if ($Restore) {
    if (-not (Test-Item $Restore)) { Write-Host "There is no folder $Restore."; exit 1 }
    $from = (Resolve-Path -LiteralPath $Restore).ProviderPath
    $flat = -not (Test-Item "$from\koreader")
}
function Get-SourcePath($path) { if ($flat) { "$from\$(Split-Path $path -Leaf)" } else { "$from\$path" } }
if (-not (Test-Item (Get-SourcePath $launcher))) {
    Write-Host "$from is not complete (koreader.sh, which starts KOReader, is missing). Nothing was changed."
    exit 1
}
# A backup without the plugin is from the first install: what was there before is KOReader without Hush.
$bare = -not (Test-Item (Get-SourcePath $plugin))
if ($bare -and -not $Restore) { Write-Host "There is no Hush in $from."; exit 1 }

$items = @()
if (-not $bare) {
    foreach ($f in Get-ChildItem -LiteralPath (Get-SourcePath $plugin) -File) { $items += @{ From = $f.FullName; To = "$plugin\$($f.Name)" } }
}
foreach ($p in $single) {
    if (-not (Test-Item (Get-SourcePath $p))) { continue } # (an older version does not have all of them)
    if ($NoShield -and $p -like '*2-hush-touch.lua') { continue }
    # The boot job only where it is in use already (koreader.sh takes the new copy over at its next start).
    if ($p -eq $job -and -not $Everything -and -not (Test-Item "$Drive\$job")) {
        Write-Host 'Note: there is no autosetup\koreader_autostart.conf on this Kindle. If KOReader does not start by itself after a restart of the Kindle, run this again with -Everything.'
        continue
    }
    $items += @{ From = (Get-SourcePath $p); To = $p }
}
$first = @() # settings that are replaced by the ones of this project (on the first install only)
if ($Everything -and -not $Restore) {
    foreach ($top in 'fonts', 'koreader\data\dict') {
        if (-not (Test-Item "$from\$top")) { Write-Host "$from\$top is missing: download the whole project again (Code, Download ZIP). Nothing was changed."; exit 1 }
        foreach ($f in Get-ChildItem -LiteralPath "$from\$top" -Recurse -File) { $items += @{ From = $f.FullName; To = $f.FullName.Substring($from.Length + 1) } }
    }
    if (-not (Test-Item "$Drive\$plugin")) {
        foreach ($p in 'koreader\settings.reader.lua', 'koreader\settings\gestures.lua') { $first += $p; $items += @{ From = "$from\$p"; To = $p } }
    }
}
foreach ($i in $items) {
    # Windows line ends would stop the Kindle's shell from running these.
    if ($i.From -match '\.(sh|conf)$' -and [IO.File]::ReadAllText($i.From).Contains("`r")) { Write-Host "Windows line ends in $($i.From), nothing copied."; exit 3 }
    if (Test-Path -LiteralPath "$Drive\$($i.To)" -PathType Container) { Write-Host "$Drive\$($i.To) is a folder and should be a file. Nothing was changed: look at what is in it, remove it and run this again."; exit 3 }
}

$stamp = Get-Date -Format 'yyyy-MM-dd-HHmmss'
$backup = Join-Path $root "device-backup\hush-$stamp"
$logs = Join-Path $root "device-logs\$stamp"
$saved = $false
try {
    # 1. Logs and the current install, before anything changes
    [void][IO.Directory]::CreateDirectory($backup)
    [void][IO.Directory]::CreateDirectory($logs)
    foreach ($f in 'crash.log', 'settings.reader.lua', 'hush\touchlog.csv', 'hush\touchlog.csv.old', 'hush\usb.log') {
        if (Test-Item "$Drive\koreader\$f") { Copy-Item -LiteralPath "$Drive\koreader\$f" $logs }
    }
    foreach ($p in @($plugin) + $single) {
        if (Test-Item "$Drive\$p") {
            [void][IO.Directory]::CreateDirectory((Split-Path "$backup\$p"))
            Copy-Item -LiteralPath "$Drive\$p" "$backup\$p" -Recurse
        }
    }
    if (-not (Test-Kindle)) { throw 'the Kindle is not connected any more.' }
    $saved = $true
    Write-Host "Backup: $backup"
    Write-Host "Logs:   $logs"

    # 2. Copy next to the old files, and compare
    $size = ($items | ForEach-Object { [IO.FileInfo]::new($_.From).Length } | Measure-Object -Sum).Sum
    $free = [IO.DriveInfo]::new($Drive).AvailableFreeSpace
    if ($null -ne $free -and $free -lt 2 * $size + 1MB) { Write-Host 'The Kindle is full. Remove a book or two and run this again; nothing was changed.'; exit 4 }
    [void][IO.Directory]::CreateDirectory("$Drive\koreader\patches")
    if (-not $bare) { [void][IO.Directory]::CreateDirectory("$Drive\$plugin") }
    $bad = 0
    foreach ($i in $items) {
        $new = "$Drive\$($i.To).new"
        [void][IO.Directory]::CreateDirectory((Split-Path $new))
        Copy-Item -LiteralPath $i.From $new -Force
        if ((Get-FileHash -LiteralPath $i.From -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $new -Algorithm SHA256).Hash) { $bad++; Write-Host "MISMATCH: $new" }
    }
    if ($bad -gt 0) { Write-Host "$bad of $($items.Count) files did not copy correctly. The Kindle still has the version from before; run this again."; exit 2 }
} catch {
    Write-Host "Copying stopped: $($_.Exception.Message)"
    # (half a backup must not look like a whole one)
    if (-not $saved -and (Test-Item $backup)) { Rename-Item -LiteralPath $backup "hush-$stamp-incomplete" -ErrorAction SilentlyContinue }
    Write-Host 'The Kindle still has the version from before. Run this again.'
    exit 2
}

# 3. All at once into their places
try {
    foreach ($p in @($first) + $launcher) {
        # What KOReader came with is kept on the Kindle, too.
        if ($Everything -and (Test-Item "$Drive\$p") -and -not (Test-Item "$Drive\$plugin\main.lua") -and -not (Test-Item "$Drive\$p.pre-hush")) { Copy-Item -LiteralPath "$Drive\$p" "$Drive\$p.pre-hush" }
    }
    foreach ($i in $items) { Move-IntoPlace "$Drive\$($i.To)" }
    # KOReader's launcher puts the boot job on the system partition at its next start (it runs as root, the computer can't).
    if ($Everything) { [IO.File]::WriteAllText("$Drive\autosetup\START_AT_BOOT", "asked for by tools/install.ps1`n") }
    # What earlier versions left behind
    if ($bare) {
        Remove-Old "$Drive\$plugin"
    } else {
        foreach ($f in Get-ChildItem -LiteralPath "$Drive\$plugin" -File) {
            if ($items.To -notcontains "$plugin\$($f.Name)") { Remove-Old $f.FullName }
        }
    }
    foreach ($p in $obsolete) { Remove-Old "$Drive\$p" }
    if ($Restore) { foreach ($p in $single) { if ($p -ne $job -and $p -ne $launcher -and $items.To -notcontains $p) { Remove-Old "$Drive\$p" } } }
    if ($NoShield) { Remove-Old "$Drive\koreader\patches\2-hush-touch.lua" }
    # KOReader's program as one file: Hush makes a new one after the next start
    foreach ($f in 'code.bin', 'code.try', 'code.failed') { Remove-Old "$Drive\koreader\hush\$f" }
    if ($Restore) {
        # Performance mode decides how often the screen is cleaned. Versions without it keep what it has set last, and
        # that can be "never": let them choose again.
        $settings = "$Drive\koreader\settings.reader.lua"
        if (Test-Item $settings) {
            $text = [IO.File]::ReadAllText($settings)
            $less = $text -replace '(?m)^\s*\["(night_)?full_refresh_count"\] = -?\d+,\r?\n', ''
            if ($less -ne $text) {
                [IO.File]::SetAttributes($settings, 'Normal')
                [IO.File]::WriteAllText($settings, $less, [Text.UTF8Encoding]::new($false))
            }
        }
    }
} catch {
    Write-Host "Stopped half way: $($_.Exception.Message)"
    Write-Host "Run this again before you eject the Kindle, or KOReader may not start (what was there before is in $backup)."
    exit 2
}
Write-Host "$($items.Count) files copied, compared and put in place."

# 4. Eject (Hush comes back by itself once the Kindle has its drive again)
if ($NoEject) { exit 0 }
Start-Sleep -Seconds 2
try {
    (New-Object -ComObject Shell.Application).NameSpace(17).ParseName($Drive).InvokeVerb('Eject')
    for ($t = 0; $t -lt 20 -and (Test-Item "$Drive\koreader"); $t++) { Start-Sleep -Milliseconds 500 }
    if (Test-Item "$Drive\koreader") {
        Write-Host 'Windows still has the Kindle open (a program may be using a file on it): eject it from the taskbar before unplugging.'
    } else {
        Write-Host 'Ejected. You can unplug the Kindle; Hush starts on its own.'
    }
} catch {
    Write-Host 'Could not eject automatically: eject the Kindle from the taskbar before unplugging.'
}
