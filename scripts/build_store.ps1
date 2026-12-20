# Build and verify a local Android upload bundle without printing credentials.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateRange(1, 2100000000)]
    [int] $BuildNumber,
    [string[]] $DartDefines = @()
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
    $report = & $verify -J-Duser.language=en -verify $bundle 2>&1
    if ($LASTEXITCODE -ne 0 -or $report -notcontains 'jar verified.' -or
        ($report -match 'unsigned entries|jar is unsigned|treated as unsigned')) {
        throw 'Bundle signature verification failed.'
    }
    $certificate = & $inspect -J-Duser.language=en -printcert -jarfile $bundle 2>&1
    if ($LASTEXITCODE -ne 0 -or -not ($certificate -match '^Owner:') -or
        ($certificate -match 'CN\s*=\s*Android Debug')) {
        throw 'A valid non-debug upload certificate is required.'
    }
    Write-Output "Local bundle verified for build $BuildNumber. Compare the upload certificate with the store before submission."
    Get-FileHash -LiteralPath $bundle -Algorithm SHA256
} finally {
    Pop-Location
}
