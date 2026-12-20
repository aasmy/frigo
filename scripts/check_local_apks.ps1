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

Add-Type -AssemblyName System.IO.Compression.FileSystem
# Read the ELF64 program header table directly from the archive. ZIP
# alignment alone cannot establish alignment of a library's load segments.
function Test-FrigoLibrary([IO.Stream] $Stream, [int] $Machine) {
    $reader = [IO.BinaryReader]::new($Stream)
    try {
        $header = $reader.ReadBytes(64)
        if ($header.Length -ne 64 -or [BitConverter]::ToUInt32($header, 0) -ne 0x464c457f -or
            $header[4] -ne 2 -or $header[5] -ne 1 -or
            [BitConverter]::ToUInt16($header, 18) -ne $Machine) { return $false }

        $offset = [BitConverter]::ToUInt64($header, 32)
        $size = [BitConverter]::ToUInt16($header, 54)
        $count = [BitConverter]::ToUInt16($header, 56)
        # Only support ordinary Android shared objects. Bound the initial
        # read even if a damaged package declares an enormous header offset.
        if ($offset -lt 64 -or $offset -gt 1MB -or $size -ne 56) { return $false }
        $null = $reader.ReadBytes([int]$offset - 64)
        $loads = 0
        for ($i = 0; $i -lt $count; $i++) {
            $segment = $reader.ReadBytes($size)
            if ($segment.Length -ne $size) { return $false }
            if ([BitConverter]::ToUInt32($segment, 0) -ne 1) { continue }
            $loads++
            $position = [BitConverter]::ToUInt64($segment, 8)
            $address = [BitConverter]::ToUInt64($segment, 16)
            $alignment = [BitConverter]::ToUInt64($segment, 48)
            if ($alignment -lt 16384 -or ($alignment -band ($alignment - 1)) -ne 0 -or
                ($position % $alignment) -ne ($address % $alignment)) { return $false }
        }
        return $loads -gt 0
    } finally {
        $reader.Dispose()
    }
}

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
    $permissions = & $aapt dump permissions $apk.FullName
    if ($LASTEXITCODE -ne 0 -or -not $permissions) { throw "Unreadable permissions for $abi." }
    $allowed = @(
        'android.permission.INTERNET', 'android.permission.ACCESS_NETWORK_STATE',
        'android.permission.WAKE_LOCK', 'android.permission.FOREGROUND_SERVICE',
        'android.permission.POST_NOTIFICATIONS', 'android.permission.VIBRATE',
        'android.permission.RECEIVE_BOOT_COMPLETED',
        'com.frigo.app.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION'
    )
    $requested = @($permissions -match '^uses-permission')
    if (!$requested.Count) { throw "Missing local permissions for $abi." }
    foreach ($line in $requested) {
        if ($line -notmatch "^uses-permission: name='([^']+)'" -or $Matches[1] -cnotin $allowed) {
            throw "Unexpected local permission for ${abi}: $line"
        }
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
    & (Join-Path $PSScriptRoot 'check_food_data.ps1') -Package $apk.FullName
    $libraries = 0
    if ($abi -ne 'armeabi-v7a') {
        $machine = if ($abi -eq 'arm64-v8a') { 183 } else { 62 }
        $archive = [IO.Compression.ZipFile]::OpenRead($apk.FullName)
        try {
            foreach ($entry in $archive.Entries) {
                if ($entry.FullName -cnotlike "lib/$abi/*.so") { continue }
                if (-not (Test-FrigoLibrary $entry.Open() $machine)) {
                    throw "Invalid or misaligned 64-bit library $($entry.FullName)."
                }
                $libraries++
            }
            if (!$libraries) { throw "No native libraries for $abi." }
        } finally {
            $archive.Dispose()
        }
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
        Checked64BitLibraries = $libraries
        DebugCertificate = [bool]($signature -match 'CN\s*=\s*Android Debug')
        SHA256 = (Get-FileHash -LiteralPath $apk.FullName -Algorithm SHA256).Hash
    }
}
Write-Host 'Local APK checks passed for device testing only. Verify store signing separately.'
$report
