# Build the default app and preserve a checked set of private device-test APKs.
# Use a new output folder for each handoff. Never sign or submit a store bundle.
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string] $Destination
)

$ErrorActionPreference = 'Stop'
$output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Destination)
if (Test-Path -LiteralPath $output) { throw 'Choose a new directory. Existing packages are preserved.' }

Push-Location -LiteralPath (Split-Path -Parent $PSScriptRoot)
try {
    function Get-FrigoRevision {
        $revision = git rev-parse --verify HEAD
        if ($LASTEXITCODE -ne 0 -or $revision -notmatch '^[0-9a-f]{40}$') {
            throw 'A committed revision is required.'
        }
        $changes = git status --porcelain --untracked-files=all -- android assets lib pubspec.lock pubspec.yaml l10n.yaml
        if ($LASTEXITCODE -ne 0 -or $changes) { throw 'Commit the application inputs before packaging.' }
        $revision
    }

    $revision = Get-FrigoRevision
    if (Test-Path -LiteralPath 'android/key.properties') {
        throw 'This device-test path is for local debug signing only. Use the store workflow for upload signing.'
    }
    & flutter build apk --release --no-pub --split-per-abi
    if ($LASTEXITCODE -ne 0) { throw 'Release APK build failed.' }

    $source = 'build/app/outputs/flutter-apk'
    $report = @(& (Join-Path $PSScriptRoot 'check_local_apks.ps1') -Directory $source)
    if ($report.Count -ne 3 -or @($report | Where-Object { -not $_.DebugCertificate }).Count) {
        throw 'Expected three verified locally signed device-test APKs.'
    }
    if ((Get-FrigoRevision) -ne $revision) { throw 'Revision changed during the build.' }
    $folder = New-Item -ItemType Directory -Path $output
    $records = foreach ($row in $report) {
        $name = "app-$($row.Architecture)-release.apk"
        $copy = Join-Path $folder.FullName $name
        [IO.File]::Copy((Resolve-Path -LiteralPath (Join-Path $source $name)).Path, $copy, $false)
        if ((Get-FileHash -LiteralPath $copy -Algorithm SHA256).Hash -ne $row.SHA256) {
            throw 'Copied package differs from the verified build.'
        }
        [pscustomobject]@{
            name = $name
            size = (Get-Item -LiteralPath $copy).Length
            sha256 = $row.SHA256
            version = $row.Version
            versionCode = $row.VersionCode
            debugSigned = $row.DebugCertificate
            checked64BitLibraries = $row.Checked64BitLibraries
            source = $revision
        }
    }
    $manifest = Join-Path $folder.FullName 'manifest.json'
    $records | ConvertTo-Json | Out-File -LiteralPath $manifest -Encoding utf8 -NoClobber
    Write-Host "Device-test packages verified. Manifest saved to $manifest"
} finally {
    Pop-Location
}
