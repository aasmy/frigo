# Build and verify a local Android upload bundle without printing credentials.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateRange(1, 2100000000)]
    [int] $BuildNumber,
    [string[]] $DartDefines = @(),
    [string] $ExpectedCertificateSha256
)

$ErrorActionPreference = 'Stop'
Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    if (-not (Test-Path -LiteralPath 'android/key.properties' -PathType Leaf)) {
        throw 'No upload signing configuration. Use a release APK for device testing only.'
    }
    $javaBin = if ($env:JAVA_HOME) { Join-Path $env:JAVA_HOME 'bin' }
    $verify = if ($javaBin) { Join-Path $javaBin 'jarsigner' } else { 'jarsigner' }
    $inspect = if ($javaBin) { Join-Path $javaBin 'keytool' } else { 'keytool' }
    Get-Command $verify, $inspect -ErrorAction Stop | Out-Null
    $defines = foreach ($define in $DartDefines) { "--dart-define=$define" }
    $bundle = 'build/app/outputs/bundle/release/app-release.aab'
    $started = [DateTime]::UtcNow
    & flutter build appbundle --release "--build-number=$BuildNumber" @defines
    if ($LASTEXITCODE -ne 0) { throw 'Bundle build failed.' }
    $file = Get-Item -LiteralPath $bundle
    if ($file.LastWriteTimeUtc -lt $started.AddSeconds(-2)) {
        throw 'The build did not produce a fresh bundle.'
    }
    $options = @{}
    if ($PSBoundParameters.ContainsKey('ExpectedCertificateSha256')) {
        $options.ExpectedCertificateSha256 = $ExpectedCertificateSha256
    }
    $result = & (Join-Path $PSScriptRoot 'check_store_bundle.ps1') -Bundle $file.FullName @options
    Write-Host "Local bundle checked for build $BuildNumber."
    if (-not $result.ComparedWithExpectedCertificate) {
        Write-Warning 'Compare the upload certificate with the store before submission.'
    }
    $result
} finally {
    Pop-Location
}
