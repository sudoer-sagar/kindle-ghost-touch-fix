<# Tests tools\install.ps1 with a pretend Kindle: a folder that gets a drive letter of its own (subst). Takes about a minute.
     powershell -ExecutionPolicy Bypass -File tools\sim\install-sim.ps1
   Works on a copy of the project, so the real device-backup\ and device-logs\ stay as they are. #>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$work = Join-Path $env:TEMP "hush install [test] $PID" # (spaces and brackets on purpose: Windows treats [ ] in paths as a pattern)
$proj = "$work\project"; $kindle = "$work\kindle"
$out = Join-Path $env:TEMP "hush-install-out-$PID.txt"; $err = Join-Path $env:TEMP "hush-install-err-$PID.txt"
$L = foreach ($c in 'Y', 'X', 'W', 'V', 'U', 'T') { if (-not (Test-Path "${c}:\")) { $c; break } }
$D = "${L}:"
$plug = 'koreader\plugins\hush.koplugin'
$script:passed = 0; $script:failed = 0
function Check($ok, $what) { if ($ok) { $script:passed++; Write-Host "  ok   $what" } else { $script:failed++; Write-Host "  FAIL $what" -ForegroundColor Red } }
function Has($p) { Test-Path -LiteralPath "$kindle\$p" }
function Text($p) { if (Has $p) { [IO.File]::ReadAllText("$kindle\$p") } else { '' } }
function Put($p, $text) { [void][IO.Directory]::CreateDirectory((Split-Path "$kindle\$p")); [IO.File]::WriteAllText("$kindle\$p", $text) }
function Same($p) { (Get-FileHash -LiteralPath "$kindle\$p").Hash -eq (Get-FileHash -LiteralPath "$proj\kindle-root\$p").Hash }
function New-Kindle($hush) {
    if (Test-Path -LiteralPath $kindle) { Remove-Item -LiteralPath $kindle -Recurse -Force -Confirm:$false }
    Put 'koreader\reader.lua' 'reader'; Put 'koreader\koreader.sh' "stock launcher`n"; Put 'koreader\plugins\other.koplugin\main.lua' 'other'
    Put 'koreader\settings.reader.lua' "return {`n    [`"full_refresh_count`"] = 0,`n    [`"home_dir`"] = `"/mnt/us/documents`",`n    [`"night_full_refresh_count`"] = 1,`n}`n"
    if ($hush) {
        Put "$plug\main.lua" 'old main'; Put "$plug\stale.lua" 'old'; Put "$plug\odd[1].lua" 'old'
        foreach ($p in 'koreader\hush-usb.sh', 'koreader\hush-usb-speed.lua', 'koreader\hush-watch.sh', 'koreader\patches\2-hush-touch.lua', 'koreader\koreader.sh', 'autosetup\koreader_autostart.conf', 'koreader\hush\code.bin') { Put $p "old $p`n" }
    }
}
function Get-Arguments($more) { @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$proj\tools\install.ps1`"", '-Drive', $D, '-NoEject') + @($more | Where-Object { $_ }) }
function Install($more) { # returns exit code; the text is in $script:said
    $p = Start-Process powershell -ArgumentList (Get-Arguments $more) -NoNewWindow -Wait -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    $script:said = [IO.File]::ReadAllText($out) + [IO.File]::ReadAllText($err)
    $p.ExitCode
}
function Newest { (Get-ChildItem -LiteralPath "$proj\device-backup" -Directory | Sort-Object LastWriteTime, Name | Select-Object -Last 1).FullName }
function Quoted($p) { @('-Restore', "`"$p`"") }
function Map { subst.exe $D "$kindle" | Out-Null }
function Unmap { subst.exe $D /D 2>$null | Out-Null }

try {
    [void][IO.Directory]::CreateDirectory("$proj\tools"); [void][IO.Directory]::CreateDirectory($kindle)
    Copy-Item -LiteralPath "$root\tools\install.ps1" "$proj\tools\"
    foreach ($p in $plug, 'koreader\patches', 'autosetup') { [void][IO.Directory]::CreateDirectory((Split-Path "$proj\kindle-root\$p")); Copy-Item -LiteralPath "$root\kindle-root\$p" "$proj\kindle-root\$p" -Recurse }
    Copy-Item "$root\kindle-root\koreader\*.sh" "$proj\kindle-root\koreader\"
    $n = (Get-ChildItem -LiteralPath "$proj\kindle-root\$plug" -File).Count
    Check (Test-Path -LiteralPath "$proj\kindle-root\koreader\hush-watch.sh") 'the project has the watcher'
    Map

    Write-Host '1. First install on a KOReader without Hush, and back'
    New-Kindle $false
    Check ((Install) -eq 0) 'installs'
    Check ((Same 'koreader\koreader.sh') -and (Same "$plug\main.lua") -and (Same 'koreader\patches\2-hush-touch.lua') -and (Same 'koreader\hush-usb.sh') -and (Same 'koreader\hush-watch.sh')) 'the files are in place'
    Check ($said -match 'no autosetup') 'says that the Kindle has no boot job yet'
    Check (@(Get-ChildItem -LiteralPath $kindle -Recurse -File -Filter '*.new').Count -eq 0) 'leaves no unfinished files'
    $first = Newest
    Check ((Install (Quoted $first)) -eq 0) 'the version without Hush can be put back'
    Check ((Text 'koreader\koreader.sh') -eq "stock launcher`n" -and -not (Has $plug) -and -not (Has 'koreader\patches\2-hush-touch.lua') -and -not (Has 'koreader\hush-usb.sh')) 'and Hush is gone'
    Check ((Text 'koreader\plugins\other.koplugin\main.lua') -eq 'other') 'other plugins are left alone'

    Write-Host '2. Update, and back'
    New-Kindle $true
    Check ((Install) -eq 0) 'updates'
    Check (@(Get-ChildItem -LiteralPath "$kindle\$plug" -File).Count -eq $n -and -not (Has "$plug\stale.lua") -and -not (Has "$plug\odd[1].lua") -and -not (Has 'koreader\hush-usb-speed.lua') -and -not (Has 'koreader\hush\code.bin')) 'what is not used any more is gone'
    Check (Same 'autosetup\koreader_autostart.conf') 'the boot job is new'
    Check (Same 'koreader\hush-watch.sh') 'the watcher is new'
    Check (Same 'koreader\hush-usb-line.lua') 'the recorder for a dropped line is new'
    Check ((Text 'koreader\settings.reader.lua') -match '"full_refresh_count"') 'settings are left alone'
    $update = Newest
    [IO.File]::SetAttributes("$kindle\koreader\settings.reader.lua", 'ReadOnly'); [IO.File]::SetAttributes("$kindle\koreader\koreader.sh", 'ReadOnly')
    Check ((Install (Quoted $update)) -eq 0) 'the old version can be put back'
    Check ((Text "$plug\main.lua") -eq 'old main' -and (Has "$plug\odd[1].lua") -and (Text 'koreader\koreader.sh') -eq "old koreader\koreader.sh`n" -and -not (Has "$plug\hushkit.lua") -and -not (Has 'koreader\patches\1-hush-code.lua') -and (Text 'koreader\hush-watch.sh') -eq "old koreader\hush-watch.sh`n") 'and is complete'
    $s = Text 'koreader\settings.reader.lua'
    Check ($s -notmatch 'full_refresh_count' -and $s -match 'home_dir') 'how often the screen is cleaned is forgotten, the rest is kept'
    Check ((Install '-NoShield') -eq 0 -and -not (Has 'koreader\patches\2-hush-touch.lua') -and (Same 'koreader\patches\2-hush-speed.lua')) '-NoShield leaves the shield out'

    Write-Host '3. A backup that is not complete'
    New-Kindle $true
    [void][IO.Directory]::CreateDirectory("$work\half\$plug"); [IO.File]::WriteAllText("$work\half\$plug\main.lua", 'half')
    Check ((Install (Quoted "$work\half")) -eq 1 -and $said -match 'not complete') 'is refused'
    Check ((Text "$plug\main.lua") -eq 'old main' -and (Text 'koreader\koreader.sh') -eq "old koreader\koreader.sh`n") 'and nothing was changed'
    Check ((Install (Quoted "$work\nowhere")) -eq 1 -and $said -match 'There is no folder') 'a folder that is not there: says so'

    Write-Host '4. A file that another program holds'
    foreach ($what in 'koreader.sh', 'koreader.sh.new') {
        New-Kindle $true
        if ($what -like '*.new') { Put "koreader\$what" 'held' }
        $h = [IO.File]::Open("$kindle\koreader\$what", 'Open', 'Read', 'ReadWrite')
        $code = Install
        $h.Close()
        Check ($code -eq 2 -and (Has 'koreader\koreader.sh')) "$what held: stops, and the launcher is still there"
        Check ((Install) -eq 0 -and (Same 'koreader\koreader.sh')) 'the next run puts everything in place'
    }

    Write-Host '5. A folder where a file should be'
    New-Kindle $true
    Remove-Item -LiteralPath "$kindle\koreader\hush-usb.sh"; [void][IO.Directory]::CreateDirectory("$kindle\koreader\hush-usb.sh")
    Check ((Install) -eq 3 -and $said -match 'is a folder' -and (Text "$plug\main.lua") -eq 'old main') 'stops before anything is changed'

    Write-Host '6. The cable comes out'
    New-Kindle $true
    $b = New-Object byte[] 8388608; (New-Object Random).NextBytes($b)
    1..40 | ForEach-Object { [IO.File]::WriteAllBytes("$kindle\$plug\big$_.bin", $b) } # (makes the backup take long enough to be interrupted)
    $before = @(Get-ChildItem -LiteralPath "$proj\device-backup" -Directory).Name
    $p = Start-Process powershell -ArgumentList (Get-Arguments @()) -NoNewWindow -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    $null = $p.Handle
    for ($t = 0; $t -lt 400; $t++) {
        $new = @(Get-ChildItem -LiteralPath "$proj\device-backup" -Directory | Where-Object { $before -notcontains $_.Name })
        if ($new -and (Test-Path -LiteralPath "$($new[0].FullName)\$plug\big1.bin")) { break }
        Start-Sleep -Milliseconds 25
    }
    Unmap; $p.WaitForExit(); $said = [IO.File]::ReadAllText($out)
    Check ($p.ExitCode -eq 2 -and $said -match 'version from before' -and $said -notmatch 'full') 'during the backup: says that nothing was changed'
    Check ((Newest) -like '*-incomplete') 'half a backup is marked as such'
    Check ((Text 'koreader\koreader.sh') -eq "old koreader\koreader.sh`n") 'the Kindle still has the old version'
    Map
} finally {
    Unmap
    Remove-Item -LiteralPath $work, $out, $err -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
}
Write-Host "RESULT $(if ($failed) { 'FAIL' } else { 'PASS' }) $passed passed, $failed failed"
if ($failed) { exit 1 }
