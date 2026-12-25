<#
Fits Hush's shield to the broken lines of YOUR screen. Run it twice, with ten minutes in between in which nobody touches
the Kindle: whatever the screen reports in that time is a ghost.

  powershell -ExecutionPolicy Bypass -File tools\fit-shield.ps1             # first run: starts the measurement
  powershell -ExecutionPolicy Bypass -File tools\fit-shield.ps1             # second run: shows the ghosts, sets the strips
  powershell -ExecutionPolicy Bypass -File tools\fit-shield.ps1 -Top 168 -Bottom 104     # sets them by hand (in pixels)

The strips at the top and bottom are parts of the screen where nothing can be tapped: contacts that begin there are
ignored, and the clock, the title and your progress are shown there instead.
During the measurement the touch chip has its own settings (sensitivity "light"), so that every ghost shows up.
The settings from before are kept next to the new ones (koreader\settings.reader.lua.pre-fit).
-Show      only shows what was measured, changes nothing
-NoEject   leaves the drive connected
#>
param([string]$Drive, [int]$Top = -1, [int]$Bottom = -1, [switch]$Show, [switch]$NoEject, [int]$Height = 1448, [int]$Lines = 26)
$ErrorActionPreference = 'Stop'
$pitch = $Height / $Lines   # the distance between two sensor lines (Paperwhite 4: 26 of them, 55.7 pixels apart)
if ($Drive) { $Drive = $Drive.Substring(0, 1).ToUpper() + ':' }
else {
    foreach ($v in Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Removable' }) {
        if (Test-Path -LiteralPath "$($v.DriveLetter):\koreader\patches\2-hush-touch.lua") { $Drive = "$($v.DriveLetter):"; break }
    }
}
$ko = "$Drive\koreader"
if (-not $Drive -or -not (Test-Path -LiteralPath "$ko\patches\2-hush-touch.lua")) {
    Write-Host 'No Kindle with Hush and its shield found. Plug it in, wait until it has connected, and run this again.'; exit 1
}
$settings = "$ko\settings.reader.lua"; $mark = "$ko\hush\fit-mark.txt"; $utf8 = New-Object Text.UTF8Encoding $false
if (-not (Test-Path -LiteralPath $settings)) { Write-Host 'KOReader has no settings yet. Start it once on the Kindle, then run this again.'; exit 1 }

# The shield's own settings are one block of KOReader's settings file: ["hush_touch"] = { ... },
function Get-Block { $m = [regex]::Match([IO.File]::ReadAllText($settings), '(?m)^    \["hush_touch"\] = \{(?<in>[^{}]*)\},\r?\n'); if ($m.Success) { $m } }
function Get-Shield {
    $now = [ordered]@{}; $m = Get-Block
    if ($m) { foreach ($e in [regex]::Matches($m.Groups['in'].Value, '\["(\w+)"\] = ([^,\r\n]+)')) { $now[$e.Groups[1].Value] = $e.Groups[2].Value.Trim() } }
    $now
}
function Set-Shield($new) {
    $text = [IO.File]::ReadAllText($settings); $m = Get-Block
    if ($m) { $text = $text.Remove($m.Index, $m.Length) }
    if ($new.Count) {
        $block = "    [`"hush_touch`"] = {`n" + (($new.Keys | Sort-Object | ForEach-Object { "        [`"$_`"] = $($new[$_]),`n" }) -join '') + "    },`n"
        $at = [regex]::Match($text, '(?m)^return \{\r?\n')
        if (-not $at.Success) { throw 'KOReader''s settings file looks different from what is expected; nothing was changed.' }
        $text = $text.Insert($at.Index + $at.Length, $block)
    }
    [IO.File]::WriteAllText("$settings.new", $text, $utf8)
    [IO.File]::Copy("$settings.new", $settings, $true); [IO.File]::Delete("$settings.new")
}
function Get-Contacts { # every contact the shield has written down: time, x, y, sizes, how long, verdict
    $all = @()
    foreach ($f in "$ko\hush\touchlog.csv.old", "$ko\hush\touchlog.csv") {
        if (Test-Path -LiteralPath $f) { $all += [IO.File]::ReadAllLines($f) | Where-Object { $_ -match '^\d+,' } }
    }
    , $all
}
function Close-Kindle($text) {
    Write-Host $text
    if ($NoEject) { return }
    Start-Sleep -Seconds 2
    try { (New-Object -ComObject Shell.Application).NameSpace(17).ParseName($Drive).InvokeVerb('Eject') } catch { }
    for ($t = 0; $t -lt 20 -and (Test-Path -LiteralPath $ko); $t++) { Start-Sleep -Milliseconds 500 }
    if (Test-Path -LiteralPath $ko) { Write-Host 'Please eject the Kindle in Explorer (right click on its drive, Eject).' }
}
function Set-Strips($top, $bottom) {
    $new = Get-Shield; $new['top'] = $top; $new['bottom'] = $bottom
    Copy-Item -LiteralPath $settings "$settings.pre-fit" -Force
    Set-Shield $new
    Write-Host "Set: $top pixels at the top and $bottom at the bottom are strips now."
}
# Hush needs at least 1168 of the 1448 pixels between the strips for its longest page.
$most = [int]($Height * 224 / 1448); $both = [int]($Height * 280 / 1448)
if ($Top -ge 0 -or $Bottom -ge 0) { # by hand
    $now = Get-Shield
    $t = if ($Top -ge 0) { $Top } elseif ($now['top']) { [int]$now['top'] } else { 168 }
    $b = if ($Bottom -ge 0) { $Bottom } elseif ($now['bottom']) { [int]$now['bottom'] } else { 104 }
    if ($t -lt 56 -or $b -lt 56 -or $t -gt $most -or $b -gt $most -or $t + $b -gt $both) { Write-Host "Each strip has to be between 56 and $most pixels high, and both together not more than $both (now $t and $b). Nothing was changed."; exit 1 }
    Set-Strips $t $b
    Close-Kindle 'Hush uses them from its next start on.'
    exit 0
}

if (-not (Test-Path -LiteralPath $mark)) { # the first run
    if ($Show) { Write-Host 'Nothing was measured yet. Run this without -Show first.'; exit 1 }
    $now = Get-Shield
    $before = if ($now['sensitivity']) { $now['sensitivity'] } else { '' }
    $last = (Get-Contacts)[-1]
    [void][IO.Directory]::CreateDirectory("$ko\hush")
    [IO.File]::WriteAllText($mark, "$before`n$last`n", $utf8)
    $now['sensitivity'] = '"light"'
    Set-Shield $now
    Close-Kindle @'
The measurement is ready. Now, without touching the screen once:
  1. Unplug the Kindle when it is ejected. Hush opens its Home screen by itself.
  2. Lay it on a table for ten minutes. Hands off. (After fifteen it would fall asleep.) If ghosts open something, let them.
  3. Plug it in again and wait: Hush connects by itself after about half a minute.
  4. Run this script again.
'@
    exit 0
}

# The second run
$m = [IO.File]::ReadAllText($mark) -split "`n"; $before = $m[0].Trim(); $last = $m[1].Trim()
$all = Get-Contacts; $from = 0
if ($last) { for ($i = $all.Count - 1; $i -ge 0; $i--) { if ($all[$i] -eq $last) { $from = $i + 1; break } } }
$ghosts = @(for ($i = $from; $i -lt $all.Count; $i++) { $c = $all[$i] -split ','; [pscustomobject]@{ T = [long]$c[0]; X = [int]$c[2]; Y = [int]$c[3]; Size = [int]$c[5] } })
$rows = New-Object int[] $Lines
foreach ($g in $ghosts) { $rows[[Math]::Max(0, [Math]::Min($Lines - 1, [int][Math]::Floor($g.Y / $pitch)))]++ }
Write-Host ("{0} ghosts were seen" -f $ghosts.Count) -NoNewline
if ($ghosts.Count -gt 1) { Write-Host (' in {0:N0} minutes' -f [Math]::Max(1, ($ghosts[-1].T - $ghosts[0].T) / 60)) } else { Write-Host '' }
for ($i = 0; $i -lt $Lines; $i++) {
    if ($rows[$i]) { Write-Host ('  line {0,2}  y {1,4} to {2,4}  {3,4}  {4}' -f $i, [int]($i * $pitch), [int](($i + 1) * $pitch - 1), $rows[$i], ('#' * [Math]::Min(50, $rows[$i]))) }
}
$quarter = [int]($Lines / 4)
$upper = @(0..($quarter - 1) | Where-Object { $rows[$_] }); $lower = @(($Lines - $quarter)..($Lines - 1) | Where-Object { $rows[$_] })
$middle = 0; for ($i = $quarter; $i -lt $Lines - $quarter; $i++) { $middle += $rows[$i] }
# One line more than the ghosts themselves: they show up in the middle of a group of dead lines, not at its edge.
$t = 56; if ($upper.Count) { $t = [int][Math]::Ceiling(($upper[-1] + 2) * $pitch) }
$b = 56; if ($lower.Count) { $b = [int][Math]::Ceiling(($Lines - $lower[0]) * $pitch) }
$t = [Math]::Min($t, $most); $b = [Math]::Min($b, $most)
if ($t + $b -gt $both) { # the side with more ghosts keeps its strip
    $above = 0; foreach ($i in $upper) { $above += $rows[$i] }; $below = 0; foreach ($i in $lower) { $below += $rows[$i] }
    if ($above -ge $below) { $b = $both - $t } else { $t = $both - $b }
    Write-Host 'The ghosts reach further into the page than the strips can. Hush needs the rest for its own pages.'
}
if ($Show) { Write-Host "Strips that would fit: $t at the top, $b at the bottom. Nothing was changed."; exit 0 }
if ($ghosts.Count -lt 3) {
    Write-Host 'That is too few to tell where they come from. The strips stay as they are; if there are ghosts on other days, measure again then.'
} else { Set-Strips $t $b }
if ($middle) {
    Write-Host "$middle of them began in the middle of the page, where no strip can help. The chip's higher threshold stops most of these"
    Write-Host 'ghosts. If pages still turn by themselves, choose More, Ghost-touch shield, Sensitivity: Firm on the Kindle.'
}
$now = Get-Shield
if ($before) { $now['sensitivity'] = $before } else { $now.Remove('sensitivity') }
Set-Shield $now
[IO.File]::Delete($mark)
Close-Kindle "The shield is on again at full strength. If buttons near the top or bottom edge don't react to your finger, make that strip larger by hand, for example: tools\fit-shield.ps1 -Top $([Math]::Min([Math]::Min($most, $both - $b), $t + 56))"
