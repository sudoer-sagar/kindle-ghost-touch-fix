# Puts several screenshots side by side in one picture: sheet.ps1 -Out sheet.png -Cols 4 -Width 500 a.png b.png ...
param([Parameter(Mandatory)][string]$Out, [int]$Cols = 4, [int]$Width = 500, [Parameter(ValueFromRemainingArguments)][string[]]$Files)
Add-Type -AssemblyName System.Drawing
$gap = 14; $label = 26
$imgs = @(); foreach ($f in $Files) { if (Test-Path $f) { $imgs += [pscustomobject]@{ Name = [IO.Path]::GetFileNameWithoutExtension($f); Img = [Drawing.Image]::FromFile((Resolve-Path $f)) } } }
if (-not $imgs) { throw 'no pictures' }
$h = [int]($Width * $imgs[0].Img.Height / $imgs[0].Img.Width)
$rows = [Math]::Ceiling($imgs.Count / $Cols)
$bmp = New-Object Drawing.Bitmap ([int]($Cols * ($Width + $gap) + $gap)), ([int]($rows * ($h + $gap + $label) + $gap))
$g = [Drawing.Graphics]::FromImage($bmp)
$g.InterpolationMode = 'HighQualityBicubic'; $g.Clear([Drawing.Color]::FromArgb(120, 140, 170))
$font = New-Object Drawing.Font 'Segoe UI', 12
for ($i = 0; $i -lt $imgs.Count; $i++) {
    $x = $gap + ($i % $Cols) * ($Width + $gap); $y = $gap + [Math]::Floor($i / $Cols) * ($h + $gap + $label)
    $g.DrawString($imgs[$i].Name, $font, [Drawing.Brushes]::White, $x, $y)
    $g.DrawImage($imgs[$i].Img, [int]$x, [int]($y + $label), $Width, $h)
    $imgs[$i].Img.Dispose()
}
$g.Dispose(); $bmp.Save($Out, [Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
"$Out  $($imgs.Count) pictures"
