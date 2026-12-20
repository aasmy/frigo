# Compare the packaged local references against the current checkout.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Package
)

$ErrorActionPreference = 'Stop'
$file = Get-Item -LiteralPath $Package
$prefix = switch ($file.Extension) {
    '.aab' { 'base/' }
    '.apk' { '' }
    default { throw 'Expected an Android package or bundle.' }
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($file.FullName)
try {
    $utf8 = [Text.UTF8Encoding]::new($false, $true)
    foreach ($name in 'categories', 'ingredients', 'nutrition', 'fiber', 'sodium') {
        $relative = "assets/data/$name.json"
        $path = $prefix + 'assets/flutter_assets/' + $relative
        $entries = @($archive.Entries | Where-Object { $_.FullName -ceq $path })
        if ($entries.Count -ne 1 -or $entries[0].Length -eq 0 -or $entries[0].Length -gt 8MB) {
            throw "Check packaged reference: $relative"
        }
        $source = [IO.File]::ReadAllText((Join-Path $PSScriptRoot "../$relative"), $utf8)
        $reader = [IO.StreamReader]::new($entries[0].Open(), $utf8, $false)
        try {
            $packed = $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
        # An archive export and a Windows checkout may differ in line endings.
        # Compare every other character, including case, punctuation and digits.
        if (-not [string]::Equals($source.Replace("`r`n", "`n"), $packed.Replace("`r`n", "`n"),
                [StringComparison]::Ordinal)) {
            throw "Packaged reference differs from the checkout: $relative"
        }
    }
} finally {
    $archive.Dispose()
}
