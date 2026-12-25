<#
Step 1 for a Kindle that is NOT jailbroken yet. Puts everything on it that the jailbreak and the setup after it need, so
that only two things are left to do on its screen: switch Wi-Fi on, and open one book. Read docs\step-by-step.md first.

  powershell -ExecutionPolicy Bypass -File tools\prepare.ps1            # finds the Kindle by itself
  powershell -ExecutionPolicy Bypass -File tools\prepare.ps1 -Drive E:

1. Looks at the Kindle's firmware: SpiderCat, the jailbreak, is for 5.16.3 to 5.19.5.
2. Gets two files from their official pages (into downloads\) and compares them with the ones this guide was made with:
     SpiderCat (kindlemodding.org, 0.5 MB) and KOReader (repo.kindlemodding.org, 42 MB)
3. Copies them, Hush, its fonts and dictionaries to the Kindle, and compares every file.
4. Fills the rest of the drive (to 70 MB), so that Amazon's updates find no room. The setup removes that again.
5. Ejects the Kindle.
Nothing runs on the Kindle before you open the book there.
-NoShield   leaves out the shield against ghost touches, for a Kindle with a healthy screen
-NoFill     does not fill the drive (then an update can come in while Wi-Fi is on)
-NoEject    leaves the drive connected
-Anyway     goes on with a firmware or a download this guide does not know
-Mirror     a folder or address to take the two downloads from instead
#>
param([string]$Drive, [switch]$NoShield, [switch]$NoFill, [switch]$NoEject, [switch]$Anyway, [string]$Mirror, [int]$FreeMB = 70, [int]$MostMB = 0)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$get = @(
    @{ Name = 'spidercat.azw3'; From = 'https://kindlemodding.org/spidercat/spidercat.azw3'; To = 'documents\spidercat.azw3'
       Sum = '3E2E39221CAE9E44385D4069AA57A1D5E539B176F831F24E740B158DAA72294B' },
    @{ Name = 'koreader_2026.7.2_kindlehf.kpkg'; From = 'https://repo.kindlemodding.org/packages/koreader/artifacts/koreader_2026.7.2_kindlehf.kpkg'
       To = 'autosetup\koreader.kpkg'; Sum = '203F1C5F9C279D295AC7CBBF812E1C044A01F0EBA28222E2B8F19486A243A1D4' }
)
function Get-Sum($path) { (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash }
function Stop-Here($text, $code = 1) { Write-Host $text; exit $code }

# 1. The Kindle and its firmware
if ($Drive) { $Drive = $Drive.Substring(0, 1).ToUpper() + ':' }
else {
    foreach ($v in Get-Volume | Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Removable' }) {
        if (Test-Path -LiteralPath "$($v.DriveLetter):\system\version.txt") { $Drive = "$($v.DriveLetter):"; break }
    }
}
if (-not $Drive -or -not (Test-Path -LiteralPath "$Drive\system\version.txt")) {
    Stop-Here 'No Kindle found. Plug it in with a cable that also carries data, wait until its drive shows up, and run this again.'
}
$said = ([IO.File]::ReadAllText("$Drive\system\version.txt")).Trim()
Write-Host "Kindle found at $Drive  ($said)"
if (Test-Path -LiteralPath "$Drive\koreader\reader.lua") {
    Stop-Here 'KOReader is on this Kindle already. Go on with:  powershell -ExecutionPolicy Bypass -File tools\install.ps1 -Everything'
}
$ok = $false
if ($said -match '5\.\d+(\.\d+)+') { $v = [version](($Matches[0] -split '\.' | Select-Object -First 4) -join '.'); $ok = $v -ge [version]'5.16.3' -and $v -lt [version]'5.19.6' }
if (-not $ok -and -not $Anyway) {
    Stop-Here "SpiderCat is for firmware 5.16.3 to 5.19.5, and this one is not in that range. Nothing was changed.`nLook up your model on https://kindlemodding.org (Jailbreaking). For another jailbreak, set up KOReader the way that page says, then run tools\install.ps1 -Everything."
}

# 2. The two downloads
$shelf = Join-Path $root 'downloads'
[void][IO.Directory]::CreateDirectory($shelf)
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
foreach ($g in $get) {
    $file = Join-Path $shelf $g.Name
    if (-not (Test-Path -LiteralPath $file) -or ((Get-Sum $file) -ne $g.Sum -and -not $Anyway)) {
        $url = if ($Mirror) { $Mirror.TrimEnd('/', '\') + '/' + $g.Name } else { $g.From }
        Write-Host "Getting $($g.Name) from $url"
        try {
            $ProgressPreference = 'SilentlyContinue' # (with the bar, Windows PowerShell takes ten times as long)
            if ($url -match '^https?://') { Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile "$file.part" } else { Copy-Item -LiteralPath $url "$file.part" -Force }
        } catch {
            Stop-Here "That did not work: $($_.Exception.Message)`nYou can also download it in a browser, save it as $file and run this again." 5
        }
        Move-Item -LiteralPath "$file.part" $file -Force
    }
    if ((Get-Sum $file) -ne $g.Sum) {
        Write-Host "$($g.Name) is not the version this guide was made with (its checksum differs)."
        if (-not $Anyway) { Stop-Here "It may simply be newer. Read its official page first; to use it, run this again with -Anyway. Nothing was changed on the Kindle.`n$($g.From)" 5 }
    }
}

# 3. Copy and compare
$items = @()
foreach ($g in $get) { $items += @{ From = (Join-Path $shelf $g.Name); To = $g.To } }
$kr = Join-Path $root 'kindle-root'
foreach ($p in 'autosetup\autosetup2.sh', 'autosetup\KOReader.sh', 'autosetup\koreader_autostart.conf', 'documents\Install KOReader.sh') { $items += @{ From = "$kr\$p"; To = $p } }
foreach ($top in 'koreader', 'fonts') {
    foreach ($f in Get-ChildItem -LiteralPath "$kr\$top" -Recurse -File) {
        $rel = $f.FullName.Substring($kr.Length + 1)
        if ($NoShield -and $rel -like '*2-hush-touch.lua') { continue }
        $items += @{ From = $f.FullName; To = "autosetup\hush\$rel" }
    }
}
# (emergency.sh starts it all at the first start after the jailbreak, so it goes last)
$items += @{ From = "$kr\emergency.sh"; To = 'emergency.sh' }
foreach ($i in $items) {
    if (-not (Test-Path -LiteralPath $i.From)) { Stop-Here "$($i.From) is missing. Download the whole project again (Code, Download ZIP). Nothing was changed." 3 }
    if ($i.From -match '\.(sh|conf)$' -and [IO.File]::ReadAllText($i.From).Contains("`r")) { Stop-Here "Windows line ends in $($i.From), nothing was copied. Download the project as a ZIP file instead." 3 }
}
$size = ($items | ForEach-Object { [IO.FileInfo]::new($_.From).Length } | Measure-Object -Sum).Sum
$disk = [IO.DriveInfo]::new($Drive)
if ($disk.AvailableFreeSpace -lt $size + 200MB) { Stop-Here ('There is too little room on the Kindle: {0:N0} MB are needed. Remove some books and run this again; nothing was changed.' -f ($size / 1MB + 200)) 4 }
Write-Host ('Copying {0} files, {1:N0} MB...' -f $items.Count, ($size / 1MB))
try {
    foreach ($i in $items) {
        $to = "$Drive\$($i.To)"
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($to))
        Copy-Item -LiteralPath $i.From $to -Force
        if ((Get-Sum $i.From) -ne (Get-Sum $to)) { throw "$to did not arrive as it should" }
    }
    # An update that is waiting already would be installed at the next restart and could close the way in.
    foreach ($f in Get-ChildItem -LiteralPath "$Drive\" -File | Where-Object { $_.Name -like 'update*.bin' -or $_.Name -like 'update*.partial' }) {
        Write-Host "Removing an update that was waiting: $($f.Name)"
        [IO.File]::Delete($f.FullName)
    }
} catch {
    if (Test-Path -LiteralPath "$Drive\emergency.sh") { [IO.File]::Delete("$Drive\emergency.sh") }
    Stop-Here "Copying stopped: $($_.Exception.Message)`nCheck the cable and run this again." 2
}
Write-Host 'All files are on the Kindle and compared.'

# 4. No room for updates
if (-not $NoFill) {
    [void][IO.Directory]::CreateDirectory("$Drive\fill_disk")
    $block = New-Object byte[] (4MB)
    $n = 0; $done = 0; $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
        $left = [long]$disk.AvailableFreeSpace - $FreeMB * 1MB
        if ($MostMB) { $left = [Math]::Min($left, $MostMB * 1MB - $done) }
        if ($left -lt 1MB) { break }
        do { $n++ } while (Test-Path -LiteralPath "$Drive\fill_disk\fill$n.bin")
        $part = [Math]::Min($left, 512MB)
        $s = [IO.File]::Create("$Drive\fill_disk\fill$n.bin")
        try { for ($w = 0; $w + 1MB -le $part; $w += $k) { $k = [int][Math]::Min(4MB, $part - $w); $s.Write($block, 0, $k) } } finally { $s.Dispose() }
        $done += $w
        $togo = [long]$disk.AvailableFreeSpace - $FreeMB * 1MB
        $time = if ($MostMB -or $togo -lt 64MB) { '' } else { ', about {0:N0} minutes to go' -f [Math]::Max(1, $clock.Elapsed.TotalMinutes * $togo / $done) }
        Write-Host ('Filling the drive: {0:N1} GB written{1}' -f ($done / 1GB), $time)
    }
    if (-not $MostMB -and $disk.AvailableFreeSpace -gt ($FreeMB + 30) * 1MB) { Write-Host ('Note: {0:N0} MB are still free; an update could fit in there.' -f ($disk.AvailableFreeSpace / 1MB)) }
}

Write-Host @'

The Kindle is ready. On the Kindle:
  1. Switch Wi-Fi on. (Easiest: a phone's hotspot without a password. Then there is nothing to type.)
  2. Open the book "SpiderCat" in the library and wait. Text runs down the screen, then the Kindle restarts by itself.
  3. Leave it alone for about ten minutes. First you see Amazon's usual screen again, then short messages at the
     bottom say what it is doing, and then Hush opens. Do not plug it into the computer before that.
'@
if ($NoEject) { exit 0 }
Start-Sleep -Seconds 2
try { (New-Object -ComObject Shell.Application).NameSpace(17).ParseName($Drive).InvokeVerb('Eject') } catch { }
for ($t = 0; $t -lt 20 -and (Test-Path -LiteralPath "$Drive\system"); $t++) { Start-Sleep -Milliseconds 500 }
if (Test-Path -LiteralPath "$Drive\system") { Write-Host 'Please eject the Kindle in Explorer (right click on its drive, Eject), then unplug it.' } else { Write-Host 'It is ejected. Unplug it now.' }
