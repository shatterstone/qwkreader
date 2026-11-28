# QwkReader - Copyright (C) 2026 tmccomb - SPDX-License-Identifier: GPL-3.0-or-later
# Draws the QwkReader icon (envelope on DOS blue with an ANSI color bar) and writes
#   ..\qwkreader.ico   (16, 24, 32, 48, 64, 128, 256 px)   - picked up by Lazarus as the project icon
#   qwkreader-256.png  (preview)
# Run from anywhere:  powershell -File pascal\app\icon\make-icon.ps1
Add-Type -AssemblyName System.Drawing
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot

function C([string]$hex) { [System.Drawing.ColorTranslator]::FromHtml($hex) }

$Blue1 = C '#2A2AD8'; $Blue2 = C '#000070'; $Edge = C '#6A6AFF'
$Paper = C '#F4F4F4'; $PaperShade = C '#C8C8D8'; $Flap = C '#0000AA'
$Bar = @((C '#55FFFF'), (C '#FF55FF'), (C '#FFFF55'), (C '#55FF55'))

function RoundRect([System.Drawing.Drawing2D.GraphicsPath]$p, [single]$x, [single]$y, [single]$w, [single]$h, [single]$r) {
    $d = 2 * $r
    $p.AddArc($x, $y, $d, $d, 180, 90)
    $p.AddArc($x + $w - $d, $y, $d, $d, 270, 90)
    $p.AddArc($x + $w - $d, $y + $h - $d, $d, $d, 0, 90)
    $p.AddArc($x, $y + $h - $d, $d, $d, 90, 90)
    $p.CloseFigure()
}

# Vector drawing for 24 px and up (drawn 4x larger, then scaled down smoothly).
function Draw-Vector([int]$size) {
    $S = $size * 4
    $big = New-Object System.Drawing.Bitmap $S, $S, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($big)
    $g.SmoothingMode = 'AntiAlias'
    $g.Clear([System.Drawing.Color]::Transparent)
    $u = $S / 256.0

    # tile
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    RoundRect $path (8*$u) (8*$u) (240*$u) (240*$u) (44*$u)
    $grad = New-Object System.Drawing.Drawing2D.LinearGradientBrush ([System.Drawing.PointF]::new(0, 8*$u)), ([System.Drawing.PointF]::new(0, 248*$u)), $Blue1, $Blue2
    $g.FillPath($grad, $path)
    $pen = New-Object System.Drawing.Pen $Edge, ([single](6*$u))
    $g.DrawPath($pen, $path)

    # envelope
    $ex = 40*$u; $ey = 58*$u; $ew = 176*$u; $eh = 118*$u
    $g.FillRectangle((New-Object System.Drawing.SolidBrush $PaperShade), $ex + 6*$u, $ey + 8*$u, $ew, $eh) # shadow
    $g.FillRectangle((New-Object System.Drawing.SolidBrush $Paper), $ex, $ey, $ew, $eh)
    $lower = New-Object System.Drawing.Pen $PaperShade, ([single](7*$u))
    $g.DrawLine($lower, $ex, $ey + $eh, $ex + $ew*0.40, $ey + $eh*0.50)
    $g.DrawLine($lower, $ex + $ew, $ey + $eh, $ex + $ew*0.60, $ey + $eh*0.50)
    $flapPen = New-Object System.Drawing.Pen $Flap, ([single](12*$u))
    $flapPen.LineJoin = 'Round'; $flapPen.StartCap = 'Round'; $flapPen.EndCap = 'Round'
    $g.DrawLines($flapPen, [System.Drawing.PointF[]]@(
        [System.Drawing.PointF]::new($ex + 6*$u, $ey + 6*$u),
        [System.Drawing.PointF]::new($ex + $ew/2, $ey + $eh*0.58),
        [System.Drawing.PointF]::new($ex + $ew - 6*$u, $ey + 6*$u)))

    # ANSI color bar
    $bx = 40*$u; $by = 196*$u; $bw = 44*$u; $bh = 26*$u
    for ($i = 0; $i -lt 4; $i++) {
        $g.FillRectangle((New-Object System.Drawing.SolidBrush $Bar[$i]), $bx + $i*$bw, $by, $bw, $bh)
    }
    $g.Dispose()

    $out = New-Object System.Drawing.Bitmap $size, $size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g2 = [System.Drawing.Graphics]::FromImage($out)
    $g2.InterpolationMode = 'HighQualityBicubic'
    $g2.PixelOffsetMode = 'HighQuality'
    $g2.Clear([System.Drawing.Color]::Transparent)
    $g2.DrawImage($big, 0, 0, $size, $size)
    $g2.Dispose(); $big.Dispose()
    return $out
}

# Hand-placed pixels for 16 px so it stays crisp in title bars and the taskbar.
function Draw-16 {
    $b = New-Object System.Drawing.Bitmap 16, 16, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $rows = @(
        '.EEEEEEEEEEEEEE.',
        'EBBBBBBBBBBBBBBE',
        'EBBBBBBBBBBBBBBE',
        'EBWWWWWWWWWWWWBE',
        'EBWFWWWWWWWWFWBE',
        'EBWWFWWWWWWFWWBE',
        'EBWWWFFWWFFWWWBE',
        'EBWWWWWFFWWWWWBE',
        'EBWWWWWWWWWWWWBE',
        'EBWWWWWWWWWWWWBE',
        'EBBBBBBBBBBBBBBE',
        'EBBBBBBBBBBBBBBE',
        'EBCCCMMMYYYGGGBE',
        'EBCCCMMMYYYGGGBE',
        'EBBBBBBBBBBBBBBE',
        '.EEEEEEEEEEEEEE.')
    $map = @{ 'E' = $Edge; 'B' = (C '#0000AA'); 'W' = $Paper; 'F' = $Flap
              'C' = $Bar[0]; 'M' = $Bar[1]; 'Y' = $Bar[2]; 'G' = $Bar[3] }
    for ($y = 0; $y -lt 16; $y++) { for ($x = 0; $x -lt 16; $x++) {
        $ch = [string]$rows[$y][$x]
        if ($map.ContainsKey($ch)) { $b.SetPixel($x, $y, $map[$ch]) } else { $b.SetPixel($x, $y, [System.Drawing.Color]::Transparent) }
    } }
    return $b
}

# ICO entries: classic 32-bit DIBs below 256 px (what every reader of .ico expects), PNG at 256.
function Dib-Bytes([System.Drawing.Bitmap]$bmp) {
    $w = $bmp.Width; $h = $bmp.Height
    $ms = New-Object System.IO.MemoryStream
    $bw = New-Object System.IO.BinaryWriter $ms
    $bw.Write([int]40); $bw.Write([int]$w); $bw.Write([int]($h * 2)); $bw.Write([int16]1); $bw.Write([int16]32)
    $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0)
    for ($y = $h - 1; $y -ge 0; $y--) { for ($x = 0; $x -lt $w; $x++) {
        $c = $bmp.GetPixel($x, $y); $bw.Write([byte]$c.B); $bw.Write([byte]$c.G); $bw.Write([byte]$c.R); $bw.Write([byte]$c.A)
    } }
    $stride = [int]([math]::Ceiling($w / 32.0) * 4)   # AND mask: all zero (alpha does the work)
    $bw.Write((New-Object byte[] ($stride * $h)))
    $bw.Flush(); return $ms.ToArray()
}

function Png-Bytes([System.Drawing.Bitmap]$bmp) {
    $ms = New-Object System.IO.MemoryStream
    $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
    return $ms.ToArray()
}

$sizes = 16, 24, 32, 48, 64, 128, 256
$images = @()
foreach ($s in $sizes) {
    if ($s -eq 16) { $bmp = Draw-16 } else { $bmp = Draw-Vector $s }
    if ($s -eq 256) { $bmp.Save("$here\qwkreader-256.png", [System.Drawing.Imaging.ImageFormat]::Png) }
    if ($s -lt 256) { $data = Dib-Bytes $bmp } else { $data = Png-Bytes $bmp }
    $images += ,@($s, $data)
    $bmp.Dispose()
}

$ms = New-Object System.IO.MemoryStream
$w = New-Object System.IO.BinaryWriter $ms
$w.Write([int16]0); $w.Write([int16]1); $w.Write([int16]$images.Count)
$offset = 6 + 16 * $images.Count
foreach ($img in $images) {
    $s = $img[0]; $len = $img[1].Length
    $dim = if ($s -ge 256) { 0 } else { $s }
    $w.Write([byte]$dim); $w.Write([byte]$dim); $w.Write([byte]0); $w.Write([byte]0)
    $w.Write([int16]1); $w.Write([int16]32); $w.Write([int]$len); $w.Write([int]$offset)
    $offset += $len
}
foreach ($img in $images) { $w.Write([byte[]]$img[1]) }
$w.Flush()
[IO.File]::WriteAllBytes("$here\..\qwkreader.ico", $ms.ToArray())
"wrote $(Resolve-Path "$here\..\qwkreader.ico") ($($ms.Length) bytes, sizes: $($sizes -join ', '))"
