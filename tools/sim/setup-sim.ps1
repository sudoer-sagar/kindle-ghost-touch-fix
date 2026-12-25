<# Tests tools\prepare.ps1, tools\install.ps1 -Everything and tools\fit-shield.ps1 with a pretend Kindle: a folder that gets
   a drive letter of its own (subst). Takes about a minute.
     powershell -ExecutionPolicy Bypass -File tools\sim\setup-sim.ps1
   Works on a copy of the project. The two downloads are stand-ins; nothing comes from the internet. #>
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$work = Join-Path $env:TEMP "hush setup [test] $PID"; $proj = "$work\project"; $kindle = "$work\kindle"; $mirror = "$work\mirror"
$out = Join-Path $env:TEMP "hush-setup-out-$PID.txt"; $err = Join-Path $env:TEMP "hush-setup-err-$PID.txt"
$L = foreach ($c in 'S', 'R', 'Q', 'P', 'O', 'N') { if (-not (Test-Path "${c}:\")) { $c; break } }
$D = "${L}:"
$script:passed = 0; $script:failed = 0
function Check($ok, $what) { if ($ok) { $script:passed++; Write-Host "  ok   $what" } else { $script:failed++; Write-Host "  FAIL $what" -ForegroundColor Red } }
function Has($p) { Test-Path -LiteralPath "$kindle\$p" }
function Text($p) { if (Has $p) { [IO.File]::ReadAllText("$kindle\$p") } else { '' } }
function Put($p, $text) { [void][IO.Directory]::CreateDirectory((Split-Path "$kindle\$p")); [IO.File]::WriteAllText("$kindle\$p", $text) }
function Same($a, $b = $a) { (Has $a) -and (Get-FileHash -LiteralPath "$kindle\$a").Hash -eq (Get-FileHash -LiteralPath "$proj\kindle-root\$b").Hash }
function Clear-Kindle { if (Test-Path -LiteralPath $kindle) { Get-ChildItem -LiteralPath $kindle -Force | Remove-Item -Recurse -Force -Confirm:$false } }
function Files($p) { @(Get-ChildItem -LiteralPath "$kindle\$p" -Recurse -File -ErrorAction SilentlyContinue).Count }
function Run($what, $more) { # returns the exit code; the text is in $script:said
    $list = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$proj\tools\$what`"", '-Drive', $D, '-NoEject') + @($more | Where-Object { $_ })
    $p = Start-Process powershell -ArgumentList $list -NoNewWindow -Wait -PassThru -RedirectStandardOutput $out -RedirectStandardError $err
    $script:said = [IO.File]::ReadAllText($out) + [IO.File]::ReadAllText($err)
    $p.ExitCode
}
try {
    foreach ($dir in "$proj\tools", $kindle, $mirror) { [void][IO.Directory]::CreateDirectory($dir) }
    Copy-Item "$root\tools\*.ps1" "$proj\tools\"
    Copy-Item -LiteralPath "$root\kindle-root" "$proj\" -Recurse
    foreach ($f in 'autosetup\koreader.kpkg') { if (Test-Path -LiteralPath "$proj\kindle-root\$f") { [IO.File]::Delete("$proj\kindle-root\$f") } }
    [IO.File]::WriteAllText("$mirror\spidercat.azw3", 'stand-in book'); [IO.File]::WriteAllText("$mirror\koreader_2026.7.2_kindlehf.kpkg", 'stand-in package')
    subst.exe $D "$kindle" | Out-Null
    $from = @('-Mirror', "`"$mirror`"")

    Write-Host '1. A Kindle that is not jailbroken yet'
    Check ((Run 'prepare.ps1') -eq 1 -and $said -match 'No Kindle found') 'says so when there is no Kindle'
    Put 'system\version.txt' 'Kindle 5.12.2 (3701210017)'
    Check ((Run 'prepare.ps1' $from) -eq 1 -and $said -match '5\.16\.3' -and -not (Has 'emergency.sh')) 'refuses firmware the jailbreak is not for'
    Put 'system\version.txt' 'Kindle 5.18.1.1.1 (476968 023)'
    Check ((Run 'prepare.ps1' $from) -eq 5 -and $said -match 'checksum' -and (Files '') -eq 1) 'refuses a download it does not know, and changes nothing'
    Put 'update_kindle_5.19.bin' 'an update'; Put 'documents\My book.epub' 'mine'
    Check ((Run 'prepare.ps1' ($from + '-Anyway', '-MostMB', '3')) -eq 0) 'prepares the Kindle'
    Check ((Has 'documents\spidercat.azw3') -and (Has 'autosetup\koreader.kpkg') -and (Same 'emergency.sh') -and (Same 'autosetup\autosetup2.sh') -and (Same 'autosetup\koreader_autostart.conf')) 'the jailbreak book, KOReader and the setup are there'
    Check ((Same 'autosetup\hush\koreader\plugins\hush.koplugin\main.lua' 'koreader\plugins\hush.koplugin\main.lua') -and (Same 'autosetup\hush\koreader\patches\2-hush-touch.lua' 'koreader\patches\2-hush-touch.lua') -and (Same 'autosetup\hush\koreader\koreader.sh' 'koreader\koreader.sh') -and (Same 'autosetup\hush\koreader\settings.reader.lua' 'koreader\settings.reader.lua')) 'Hush waits beside it'
    Check (@(Get-ChildItem -LiteralPath "$kindle\autosetup\hush\fonts" -Filter *.ttf).Count -ge 40 -and @(Get-ChildItem -LiteralPath "$kindle\autosetup\hush\koreader\data\dict" -Recurse -Filter *.ifo).Count -eq 3) 'with fonts and three dictionaries'
    Check (-not (Has 'koreader')) 'nothing that looks like an installed KOReader'
    Check (-not (Has 'update_kindle_5.19.bin') -and (Text 'documents\My book.epub') -eq 'mine') 'the waiting update is gone, the books are not'
    Check ((Get-ChildItem -LiteralPath "$kindle\fill_disk" -File | Measure-Object Length -Sum).Sum -eq 3MB) 'fills the drive'
    Check ($said -match 'open the book|Open the book') 'says what to do next'
    Check ((Run 'prepare.ps1' ($from + '-Anyway', '-NoFill', '-NoShield')) -eq 0) 'can be run again'

    Write-Host '2. A Kindle that has KOReader'
    Clear-Kindle; Put 'system\version.txt' 'Kindle 5.18.1.1.1 (476968 023)'
    Put 'koreader\reader.lua' 'reader'; Put 'koreader\koreader.sh' "stock launcher`n"; Put 'koreader\settings.reader.lua' "return {`n    [`"mine`"] = 1,`n}`n"; Put 'koreader\data\dict\Mine\mine.ifo' 'my dictionary'
    Check ((Run 'prepare.ps1' $from) -eq 1 -and $said -match 'install\.ps1 -Everything') 'prepare.ps1 points to install.ps1'
    Check ((Run 'install.ps1' '-Everything') -eq 0) 'install.ps1 -Everything works'
    Check ((Same 'koreader\koreader.sh') -and (Same 'koreader\plugins\hush.koplugin\main.lua') -and (Same 'koreader\hush-usb-line.lua')) 'Hush is there'
    Check (@(Get-ChildItem -LiteralPath "$kindle\fonts" -Filter *.ttf).Count -ge 40 -and @(Get-ChildItem -LiteralPath "$kindle\koreader\data\dict" -Recurse -Filter *.ifo).Count -eq 4) 'fonts and dictionaries too, next to those that were there'
    Check ((Text 'koreader\koreader.sh.pre-hush') -eq "stock launcher`n" -and (Text 'koreader\settings.reader.lua.pre-hush') -match '"mine"' -and (Same 'koreader\settings.reader.lua') -and (Same 'koreader\settings\gestures.lua')) 'the old launcher and settings are kept beside the new ones'
    Check ((Same 'autosetup\koreader_autostart.conf') -and (Has 'autosetup\START_AT_BOOT')) 'the start at boot is asked for'
    Put 'koreader\settings.reader.lua' "return {`n    [`"mine`"] = 2,`n}`n"
    Check ((Run 'install.ps1' '-Everything') -eq 0 -and (Text 'koreader\settings.reader.lua') -match '= 2' -and (Text 'koreader\koreader.sh.pre-hush') -eq "stock launcher`n") 'a second time, the settings are left alone'
    Check (@(Get-ChildItem -LiteralPath $kindle -Recurse -File -Filter '*.new').Count -eq 0) 'no unfinished files'

    Write-Host '3. The shield for another panel'
    $head = "time,ms_since_wake,x,y,first_size,max_size,samples,ms,dx,dy,verdict,needed`n"
    $old = $head + "1798108449,-1,900,760,34,34,1,120,0,0,ok,10`n1798108460,-1,300,700,34,34,1,120,0,0,ok,10`n"
    Put 'koreader\hush\touchlog.csv' $old
    Check ((Run 'fit-shield.ps1' '-Show') -eq 1) 'has nothing to show before the measurement'
    Check ((Run 'fit-shield.ps1') -eq 0 -and (Text 'koreader\settings.reader.lua') -match '\["sensitivity"\] = "light"' -and (Text 'koreader\settings.reader.lua') -match '= 2') 'the measurement begins with the chip''s own settings'
    $new = ''; for ($i = 0; $i -lt 12; $i++) { $new += "$(1798109000 + 40 * $i),-1,$(80 * $i),74,56,60,3,200,0,0,band,0`n$(1798109010 + 40 * $i),-1,$(90 * $i),$(1377 + 6 * $i),9,12,2,90,0,0,band,0`n" }
    Put 'koreader\hush\touchlog.csv' ($old + $new + "1798109900,-1,500,800,8,8,1,60,0,0,weak,12`n")
    Check ((Run 'fit-shield.ps1' '-Show') -eq 0 -and $said -match '25 ghosts' -and (Text 'koreader\settings.reader.lua') -match '"light"') '-Show counts only what came after the start, and changes nothing'
    Check ((Run 'fit-shield.ps1') -eq 0 -and $said -match '1 of them began in the middle') 'the second run finds them'
    $s = Text 'koreader\settings.reader.lua'
    Check ($s -match '\["top"\] = 168,' -and $s -match '\["bottom"\] = 112,' -and $s -notmatch 'light' -and $s -match '\["mine"\] = 2') 'and sets strips of three and two lines, like on the Kindle this was made for'
    Check (-not (Has 'koreader\hush\fit-mark.txt') -and (Has 'koreader\settings.reader.lua.pre-fit')) 'the measurement is over, the old settings are kept'
    Check ((Run 'fit-shield.ps1' @('-Top', '20')) -eq 1 -and (Text 'koreader\settings.reader.lua') -eq $s) 'refuses strips that are too small'
    Check ((Run 'fit-shield.ps1' @('-Top', '112')) -eq 0 -and (Text 'koreader\settings.reader.lua') -match '\["top"\] = 112,' -and (Text 'koreader\settings.reader.lua') -match '\["bottom"\] = 112,') 'sets one by hand and keeps the other'
    Check ((Run 'fit-shield.ps1' @('-Bottom', '224')) -eq 1 -and $said -match 'both together') 'leaves enough room between them'
    Put 'koreader\settings.reader.lua' "return {`n    [`"hush_touch`"] = {`n        [`"enabled`"] = true,`n        [`"sensitivity`"] = `"firm`",`n    },`n    [`"mine`"] = 2,`n}`n"
    Check ((Run 'fit-shield.ps1') -eq 0 -and (Run 'fit-shield.ps1') -eq 0 -and $said -match 'too few' -and (Text 'koreader\settings.reader.lua') -match '"firm"' -and (Text 'koreader\settings.reader.lua') -match '\["enabled"\] = true' -and (Text 'koreader\settings.reader.lua') -notmatch '"top"') 'without ghosts everything is as it was'
} catch { Write-Host "STOPPED: $_ $($_.ScriptStackTrace)" -ForegroundColor Red; $script:failed++ }
finally {
    subst.exe $D /D 2>$null | Out-Null
    foreach ($f in $out, $err) { if (Test-Path -LiteralPath $f) { [IO.File]::Delete($f) } }
    if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue }
}
Write-Host "RESULT $(if ($failed) { 'FAIL' } else { 'PASS' }) $passed passed, $failed failed"
exit $failed
