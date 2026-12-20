# Validate the English Android store media against the reviewed capture set.
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string] $Artwork,
    [Parameter(Mandatory)] [string] $Screenshots
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName PresentationCore

function Test-FrigoMedia([string] $Folder, [string] $Name, [int] $Width,
                         [int] $Height, [int] $ColorType, [long] $Limit) {
    $file = Get-Item -LiteralPath (Join-Path $Folder $Name)
    if ($file.Length -lt 33 -or $file.Length -gt $Limit) {
        throw "Unexpected size for $Name."
    }
    $digest = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash
    $manifest = Get-Content -LiteralPath (Join-Path $Folder 'SHA256SUMS.txt')
    if ($manifest -notcontains "$digest  $Name") { throw "Checksum mismatch for $Name." }

    $bytes = [IO.File]::ReadAllBytes($file.FullName)
    if ($bytes[24] -ne 8 -or $bytes[25] -ne $ColorType) {
        throw "Unexpected bit depth or color type for $Name."
    }
    $stream = [IO.MemoryStream]::new($bytes)
    try {
        $decoder = [Windows.Media.Imaging.PngBitmapDecoder]::new(
            $stream, 'PreservePixelFormat', 'OnLoad')
        $frame = $decoder.Frames[0]
        if ($frame.PixelWidth -ne $Width -or $frame.PixelHeight -ne $Height) {
            throw "Unexpected dimensions for $Name."
        }
        if ($ColorType -eq 2 -and $frame.Format -ne [Windows.Media.PixelFormats]::Bgr24 -and
            $frame.Format -ne [Windows.Media.PixelFormats]::Rgb24) {
            throw "Expected an opaque RGB file for $Name."
        }
    } finally { $stream.Dispose() }
    Write-Output "OK $Name ($Width x $Height)"
}

Test-FrigoMedia $Artwork 'icon.png' 512 512 6 1MB
Test-FrigoMedia $Artwork 'feature.png' 1024 500 2 15MB
$names = @('01-Home', '02-Groceries', '03-Kitchen', '04-Recipes',
           '05-Pasta', '06-Shopping', '07-Ask')
foreach ($name in $names) {
    Test-FrigoMedia $Screenshots "$name.png" 1080 1920 2 8MB
}
