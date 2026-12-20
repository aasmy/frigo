# Validate the default Android device-test builds. Never authorizes an upload.
[CmdletBinding()]
param(
    [string] $Directory = (Join-Path $PSScriptRoot '../build/app/outputs/flutter-apk'),
    [string] $Sdk = $env:ANDROID_HOME
)

$ErrorActionPreference = 'Stop'
if (-not $Sdk) { $Sdk = $env:ANDROID_SDK_ROOT }
if (-not $Sdk) { $Sdk = Join-Path $env:LOCALAPPDATA 'Android/Sdk' }
$tools = Get-ChildItem -LiteralPath (Join-Path $Sdk 'build-tools') -Directory |
    Where-Object { $_.Name -match '^\d+\.\d+\.\d+$' -and [version]$_.Name -ge [version]'35.0.0' } |
    Sort-Object { [version]$_.Name } -Descending | Select-Object -First 1
if (-not $tools) { throw 'Android build tools 35 or newer are required.' }
$aapt = Join-Path $tools.FullName 'aapt.exe'
$signer = Join-Path $tools.FullName 'apksigner.bat'
$align = Join-Path $tools.FullName 'zipalign.exe'
$apkNames = @('arm64-v8a', 'armeabi-v7a', 'x86_64')
$expectedVersion = $null
$expectedSigner = $null
$files = Get-ChildItem -LiteralPath $Directory -File -Filter 'app-*-release.apk'
if ($files.Count -ne $apkNames.Count) { throw 'Expected exactly three release splits.' }

$report = foreach ($abi in $apkNames) {
    $apk = Get-Item -LiteralPath (Join-Path $Directory "app-$abi-release.apk")
    $badging = & $aapt dump badging $apk.FullName
    if ($LASTEXITCODE -ne 0 -or $badging -notcontains "native-code: '$abi'" -or
        $badging -match '^application-debuggable' -or
        $badging -notcontains "sdkVersion:'24'" -or
        $badging -notcontains "targetSdkVersion:'36'") {
        throw "Check architecture, debuggability and SDK levels for $abi."
    }
    if ($badging[0] -notmatch "^package: name='com\.frigo\.app' versionCode='(\d+)' versionName='([^']+)'") {
        throw "Unexpected package for $abi."
    }
    $code = $Matches[1]
    $version = $Matches[2]
    if ($expectedVersion -and $expectedVersion -cne $version) { throw 'Mixed release versions.' }
    $expectedVersion = $version
    $manifest = & $aapt dump xmltree $apk.FullName AndroidManifest.xml
    if ($LASTEXITCODE -ne 0 -or -not $manifest) { throw "Unreadable manifest for $abi." }
    if ($manifest -match 'com\.google\.android\.gms\.(permission\.AD_ID|ads\.(MobileAdsInitProvider|APPLICATION_ID))|android\.permission\.ACCESS_ADSERVICES_') {
        throw "Unexpected advertising permissions or startup metadata in $abi."
    }
    if ($manifest -match 'android:(testOnly|debuggable|usesCleartextTraffic)\(.*\)=\(type 0x12\)0xffffffff') {
        throw "Unsafe release manifest flags in $abi."
    }
    $entries = & $aapt list $apk.FullName
    if ($LASTEXITCODE -ne 0 -or $entries -notcontains "lib/$abi/libapp.so" -or
        $entries -notcontains "lib/$abi/libmlkit_google_ocr_pipeline.so" -or
        $entries -match '(^|/)(\.design|\.git|training|\.env(?:\..*)?|key\.properties|.*\.(jks|keystore|p12|pem)|AGENT_BRIEF\.md|PROGRESS\.md)(/|$)') {
        throw "Missing app or receipt library, or unexpected private file in $abi."
    }
    & $align -c -P 16 4 $apk.FullName | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Package alignment failed for $abi." }
    $signature = & $signer verify --print-certs $apk.FullName
    if ($LASTEXITCODE -ne 0) { throw "Signature verification failed for $abi." }
    $digest = @($signature -match '^Signer #\d+ certificate SHA-256 digest: [a-f0-9]{64}$')
    if ($digest.Count -ne 1) { throw "Expected a single signing certificate for $abi." }
    if ($expectedSigner -and $expectedSigner -ne $digest[0]) { throw 'Mixed signing certificates.' }
    $expectedSigner = $digest[0]
    [pscustomobject]@{
        Architecture = $abi
        Version = $version
        VersionCode = $code
        DebugCertificate = [bool]($signature -match 'CN\s*=\s*Android Debug')
        SHA256 = (Get-FileHash -LiteralPath $apk.FullName -Algorithm SHA256).Hash
    }
}
Write-Host 'Local APK checks passed for device testing only. Verify store signing separately.'
$report
