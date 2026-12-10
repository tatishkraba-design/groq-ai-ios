# Генерирует иконку GROQ AI 1024x1024 (фиолетовый градиент + белая «искра»).
# Запуск (Windows PowerShell): powershell -ExecutionPolicy Bypass -File scripts\generate_icon.ps1
param(
    [string]$Output = (Join-Path $PSScriptRoot "..\GroqAI\Resources\Assets.xcassets\AppIcon.appiconset\AppIcon.png")
)

Add-Type -AssemblyName System.Drawing

$size = 1024
$bitmap = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [System.Drawing.Graphics]::FromImage($bitmap)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic

# Фон: диагональный градиент #8B5CF6 -> #6366F1 (без прозрачности, как требует App Store)
$rect = New-Object System.Drawing.Rectangle(0, 0, $size, $size)
$c1 = [System.Drawing.Color]::FromArgb(255, 0x8B, 0x5C, 0xF6)
$c2 = [System.Drawing.Color]::FromArgb(255, 0x63, 0x66, 0xF1)
$brushRect = New-Object System.Drawing.Rectangle(-8, -8, ($size + 16), ($size + 16))
$bg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($brushRect, $c1, $c2, 45.0)
$g.FillRectangle($bg, $rect)

# Мягкий световой блик сверху
$glowPath = New-Object System.Drawing.Drawing2D.GraphicsPath
$glowPath.AddEllipse(-200, -420, 1424, 900)
$glow = New-Object System.Drawing.Drawing2D.PathGradientBrush($glowPath)
$glow.CenterColor = [System.Drawing.Color]::FromArgb(60, 255, 255, 255)
$glow.SurroundColors = @([System.Drawing.Color]::FromArgb(0, 255, 255, 255))
$g.FillPath($glow, $glowPath)

function New-SparklePath([double]$cx, [double]$cy, [double]$r) {
    $k = $r * 0.16
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    # Квадратичные кривые конвертируются в кубические: C1 = P0 + 2/3 (C - P0), C2 = P1 + 2/3 (C - P1)
    # В PowerShell запятая связывает сильнее минуса, поэтому выражения взяты в скобки.
    $top = @($cx, ($cy - $r)); $right = @(($cx + $r), $cy); $bottom = @($cx, ($cy + $r)); $left = @(($cx - $r), $cy)
    $segments = @(
        @($top, @(($cx + $k), ($cy - $k)), $right),
        @($right, @(($cx + $k), ($cy + $k)), $bottom),
        @($bottom, @(($cx - $k), ($cy + $k)), $left),
        @($left, @(($cx - $k), ($cy - $k)), $top)
    )
    foreach ($s in $segments) {
        $p0 = $s[0]; $c = $s[1]; $p1 = $s[2]
        $c1x = $p0[0] + 2.0 / 3.0 * ($c[0] - $p0[0]); $c1y = $p0[1] + 2.0 / 3.0 * ($c[1] - $p0[1])
        $c2x = $p1[0] + 2.0 / 3.0 * ($c[0] - $p1[0]); $c2y = $p1[1] + 2.0 / 3.0 * ($c[1] - $p1[1])
        $path.AddBezier([single]$p0[0], [single]$p0[1], [single]$c1x, [single]$c1y, [single]$c2x, [single]$c2y, [single]$p1[0], [single]$p1[1])
    }
    $path.CloseFigure()
    return $path
}

$white = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::White)
$whiteSoft = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(220, 255, 255, 255))

$main = New-SparklePath 512 512 300
$g.FillPath($white, $main)
$small = New-SparklePath 760 264 100
$g.FillPath($whiteSoft, $small)

$g.Dispose()
$dir = Split-Path -Parent $Output
if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
$bitmap.Save($Output, [System.Drawing.Imaging.ImageFormat]::Png)
$bitmap.Dispose()
Write-Output "Saved $Output"
