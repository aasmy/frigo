# Inspect a release bundle without reading key.properties or accessing a store.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Bundle,
    [string] $ExpectedCertificateSha256
)

$ErrorActionPreference = 'Stop'
$bundleFile = Get-Item -LiteralPath $Bundle
if ($bundleFile.PSIsContainer -or $bundleFile.Extension -ne '.aab') {
    throw 'Expected an Android App Bundle.'
}
$expected = $ExpectedCertificateSha256 -replace '[:\s]', ''
if ($PSBoundParameters.ContainsKey('ExpectedCertificateSha256') -and
    $expected -notmatch '^[0-9a-f]{64}$') {
    throw 'Expected the SHA-256 fingerprint of the public upload certificate.'
}

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = [IO.Compression.ZipFile]::OpenRead($bundleFile.FullName)
try {
    $names = @($archive.Entries.FullName)
    $required = @(
        'BundleConfig.pb'
        'base/manifest/AndroidManifest.xml'
        'base/assets/flutter_assets/assets/data/nutrition.json'
        foreach ($abi in 'arm64-v8a', 'armeabi-v7a', 'x86_64') {
            "base/lib/$abi/libapp.so"
            "base/lib/$abi/libmlkit_google_ocr_pipeline.so"
        }
    )
    foreach ($entry in $required) {
        if ($names -cnotcontains $entry -or $archive.GetEntry($entry).Length -eq 0) {
            throw "Missing or empty bundle entry: $entry"
        }
    }
    if ($names -match '(^|/)(\.design|\.git|training|\.env(?:\..*)?|key\.properties|.*\.(jks|keystore|p12|pem)|AGENT_BRIEF\.md|PROGRESS\.md)(/|$)') {
        throw 'Unexpected private file in the bundle.'
    }
} finally {
    $archive.Dispose()
}

& (Join-Path $PSScriptRoot 'check_food_data.ps1') -Package $bundleFile.FullName
$javaBin = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin' }
$verify = if ($javaBin) { Join-Path $javaBin 'jarsigner' } else { 'jarsigner' }
$inspect = if ($javaBin) { Join-Path $javaBin 'keytool' } else { 'keytool' }
$report = & $verify '-J-Duser.language=en' -verify $bundleFile.FullName 2>&1
if ($LASTEXITCODE -ne 0 -or $report -notcontains 'jar verified.' -or
    ($report -match 'unsigned entries|jar is unsigned|treated as unsigned')) {
    throw 'Bundle signature verification failed.'
}
$certificate = & $inspect '-J-Duser.language=en' -printcert -jarfile $bundleFile.FullName 2>&1
$digests = @($certificate -match '^\s*SHA256:\s*([a-f\d]{2}:){31}[a-f\d]{2}\s*$')
if ($LASTEXITCODE -ne 0 -or $digests.Count -ne 1 -or
    -not ($certificate -match '^Owner:') -or ($certificate -match 'CN\s*=\s*Android Debug')) {
    throw 'A single non-debug upload certificate is required.'
}
$digest = ($digests[0] -replace '^\s*SHA256:', '') -replace '[:\s]', ''
if ($expected -and $expected -ne $digest) {
    throw 'The signing certificate does not match the expected upload certificate.'
}

[pscustomobject]@{
    Path = $bundleFile.FullName
    SHA256 = (Get-FileHash -LiteralPath $bundleFile.FullName -Algorithm SHA256).Hash
    UploadCertificateSha256 = $digest
    ComparedWithExpectedCertificate = [bool]$expected
}
