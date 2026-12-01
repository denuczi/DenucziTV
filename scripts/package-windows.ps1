[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectRoot,
    [string]$ExpectedTag = '',
    # Release packaging must pass -ExpectedTag. Test builds opt in explicitly.
    [switch]$AllowUntaggedBuild,
    [Parameter(Mandatory = $true)]
    [string]$InnoCompiler,
    [string]$OutputDirectory = 'dist'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    throw 'Windows packaging must run on a Windows host.'
}

function Assert-PeX64 {
    param([string]$Path)

    $stream = [IO.File]::OpenRead($Path)
    $reader = [IO.BinaryReader]::new($stream)
    try {
        if ($reader.ReadUInt16() -ne 0x5A4D) {
            throw "Invalid Windows executable header: $Path"
        }
        $stream.Position = 0x3C
        $peOffset = $reader.ReadInt32()
        if ($peOffset -lt 0 -or $peOffset -gt ($stream.Length - 6)) {
            throw "Invalid PE header offset: $Path"
        }
        $stream.Position = $peOffset
        if ($reader.ReadUInt32() -ne 0x00004550 -or $reader.ReadUInt16() -ne 0x8664) {
            throw "Not a Windows x64 PE image: $Path"
        }
    } finally {
        $reader.Dispose()
        $stream.Dispose()
    }
}

$root = (Resolve-Path -LiteralPath $ProjectRoot).Path
$compiler = (Resolve-Path -LiteralPath $InnoCompiler).Path
$output = [IO.Path]::GetFullPath($OutputDirectory)
$bundle = Join-Path $root 'build\windows\x64\runner\Release'
$installerScript = Join-Path $PSScriptRoot '..\packaging\windows\DenucziTV.iss'
$versionLine = (Get-Content -LiteralPath (Join-Path $root 'pubspec.yaml') | Select-String '^version:').Line
if ($versionLine -notmatch '^version:\s*((?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*))\+([0-9]+)\s*$') {
    throw 'Expected a stable application version and numeric build number in pubspec.yaml.'
}
$version = $Matches[1]
$buildNumber = $Matches[2]
if ($AllowUntaggedBuild) {
    if ($ExpectedTag) {
        throw 'Do not combine -ExpectedTag with -AllowUntaggedBuild.'
    }
    # Manual test builds may come from a branch or an untagged commit. Record
    # the tag only when the commit happens to carry one.
    $sourceTag = & git -C $root describe --tags --exact-match 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $sourceTag) { $sourceTag = $null }
} else {
    if (-not $ExpectedTag) {
        throw 'Release builds require -ExpectedTag; use -AllowUntaggedBuild only for manual test installers.'
    }
    if ($ExpectedTag -cne "v$version") {
        throw 'The requested release tag does not match pubspec.yaml.'
    }
    $sourceTag = & git -C $root describe --tags --exact-match
    if ($LASTEXITCODE -ne 0 -or $sourceTag -cne $ExpectedTag) {
        throw 'Application source must be checked out at the requested release tag.'
    }
}
$sourceCommit = & git -C $root rev-parse HEAD
if ($LASTEXITCODE -ne 0 -or $sourceCommit -notmatch '^[0-9a-f]{40}$') {
    throw 'Could not determine the application source commit.'
}

foreach ($name in @('denuczi_tv.exe', 'flutter_windows.dll', 'libmpv-2.dll', 'data\app.so', 'data\icudtl.dat')) {
    if (-not (Test-Path -LiteralPath (Join-Path $bundle $name) -PathType Leaf)) {
        throw "The release bundle is incomplete: missing $name."
    }
}
# The ClearKey restream needs the pinned LGPL ffmpeg runtime next to the app.
# Both the executable pin and the full runtime manifest are mandatory: a
# missing or modified file must fail before an installer is produced.
$ffmpegDirectory = Join-Path $root 'packaging\bin'
$ffmpegEntry = Join-Path $ffmpegDirectory 'ffmpeg.exe'
$ffmpegHashPath = Join-Path $ffmpegDirectory 'ffmpeg.exe.sha256'
$ffmpegRuntimeManifest = Join-Path $ffmpegDirectory 'ffmpeg-runtime.sha256'
foreach ($required in @($ffmpegEntry, $ffmpegHashPath, $ffmpegRuntimeManifest)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) {
        throw "The pinned DRM decoder runtime is incomplete: missing $([IO.Path]::GetFileName($required))."
    }
}
$ffmpegPinLine = Get-Content -LiteralPath $ffmpegHashPath | Select-Object -First 1
if ($ffmpegPinLine -notmatch '^([0-9a-fA-F]{64})(?:\s+\*?ffmpeg\.exe)?\s*$') {
    throw 'packaging\bin\ffmpeg.exe.sha256 is not a valid SHA-256 pin for ffmpeg.exe.'
}
$ffmpegHash = $Matches[1].ToLowerInvariant()
$actualFfmpegHash = (Get-FileHash -LiteralPath $ffmpegEntry -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualFfmpegHash -cne $ffmpegHash) {
    throw 'packaging\bin\ffmpeg.exe does not match its pinned SHA256; refresh the binary and the hash together.'
}
Assert-PeX64 -Path $ffmpegEntry

# The manifest pins every DLL the shared LGPL runtime loads, plus its license.
$ffmpegRuntime = [ordered]@{}
foreach ($line in (Get-Content -LiteralPath $ffmpegRuntimeManifest)) {
    if ($line -notmatch '^([0-9a-fA-F]{64})\s+\*?([^\\/]+\.(?:exe|dll|txt))$') {
        throw 'packaging\bin\ffmpeg-runtime.sha256 contains an invalid entry.'
    }
    $expectedHash = $Matches[1].ToLowerInvariant()
    $name = $Matches[2]
    if ($ffmpegRuntime.Contains($name)) {
        throw "packaging\bin\ffmpeg-runtime.sha256 lists $name more than once."
    }
    $sourcePath = Join-Path $ffmpegDirectory $name
    if (-not (Test-Path -LiteralPath $sourcePath -PathType Leaf)) {
        throw "The pinned ffmpeg runtime is missing $name."
    }
    $actualHash = (Get-FileHash -LiteralPath $sourcePath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -cne $expectedHash) {
        throw "packaging\bin\$name does not match ffmpeg-runtime.sha256."
    }
    $ffmpegRuntime[$name] = $actualHash
}
if (-not $ffmpegRuntime.Contains('ffmpeg.exe')) {
    throw 'packaging\bin\ffmpeg-runtime.sha256 must pin ffmpeg.exe.'
}
if ($ffmpegRuntime['ffmpeg.exe'] -cne $ffmpegHash) {
    throw 'The ffmpeg runtime manifest and ffmpeg.exe.sha256 disagree.'
}
foreach ($name in $ffmpegRuntime.Keys) {
    $targetPath = Join-Path $bundle $name
    Copy-Item -LiteralPath (Join-Path $ffmpegDirectory $name) -Destination $targetPath -Force
    $deployedHash = (Get-FileHash -LiteralPath $targetPath -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($deployedHash -cne $ffmpegRuntime[$name]) {
        throw "The release bundle has a corrupt copy of $name."
    }
}

# The installers must carry the FFmpeg and third-party notices with the
# binaries, not only the LGPL text at the application root.
$licenseSource = Join-Path $root 'packaging\ffmpeg-source\LICENSES'
$licenseTarget = Join-Path $bundle 'licenses\ffmpeg'
if (-not (Test-Path -LiteralPath $licenseSource -PathType Container)) {
    throw 'The FFmpeg license tree is missing from packaging\ffmpeg-source\LICENSES.'
}
New-Item -ItemType Directory -Force -Path $licenseTarget | Out-Null
Copy-Item -Path (Join-Path $licenseSource '*') -Destination $licenseTarget -Recurse -Force
foreach ($name in @(
    'ffmpeg-LICENSE.txt',
    'ffmpeg-NOTICE.txt',
    'ffmpeg-THIRD-PARTY-NOTICES.txt',
    'licenses\ffmpeg\FFmpeg\COPYING.LGPLv3',
    'licenses\ffmpeg\BtbN\LICENSE',
    'licenses\ffmpeg\third-party\dav1d\COPYING'
)) {
    if (-not (Test-Path -LiteralPath (Join-Path $bundle $name) -PathType Leaf)) {
        throw "The release bundle is missing the FFmpeg notice or license: $name."
    }
}

if (Test-Path -LiteralPath (Join-Path $bundle 'dartjni.dll')) {
    throw 'The bundle contains an unused JNI runtime. Rebuild with the Windows toolchain policy.'
}
$exe = Get-Item -LiteralPath (Join-Path $bundle 'denuczi_tv.exe')
$info = $exe.VersionInfo
$actualVersion = "$($info.FileMajorPart).$($info.FileMinorPart).$($info.FileBuildPart).$($info.FilePrivatePart)"
if ($actualVersion -ne "$version.$buildNumber") {
    throw 'The release executable is stale: its version differs from pubspec.yaml.'
}

# Validate the PE machine before naming the output as an x64 installer.
Assert-PeX64 -Path $exe.FullName

# Copy the matching official release CRT, not libraries from System32 or Debug.
$vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path -LiteralPath $vswhere)) { throw 'Visual Studio Installer was not found.' }
$vsPath = & $vswhere -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if ($LASTEXITCODE -ne 0 -or -not $vsPath) {
    throw 'A Visual Studio 2022 installation with the C++ toolchain is required.'
}
$redistRoot = Join-Path $vsPath 'VC\Redist\MSVC'
$redistVersions = Get-ChildItem -LiteralPath $redistRoot -Directory | Where-Object { $_.Name -match '^\d+(\.\d+)+$' } | Sort-Object { [version]$_.Name } -Descending
$crt = $null
foreach ($directory in $redistVersions) {
    $candidate = Join-Path $directory.FullName 'x64\Microsoft.VC143.CRT'
    if (Test-Path -LiteralPath $candidate -PathType Container) {
        $crt = $candidate
        break
    }
}
if (-not $crt) { throw 'The official Visual C++ x64 release runtime was not found.' }
Copy-Item -Path (Join-Path $crt '*.dll') -Destination $bundle -Force
foreach ($name in @('msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll')) {
    if (-not (Test-Path -LiteralPath (Join-Path $bundle $name))) {
        throw "Missing runtime library: $name."
    }
}

New-Item -ItemType Directory -Force -Path $output | Out-Null
& $compiler "--define=ProjectRoot=$root" "--define=AppVersion=$version" "--output-dir=$output" $installerScript
if ($LASTEXITCODE -ne 0) { throw 'Installer compilation failed.' }
$installer = Get-Item -LiteralPath (Join-Path $output "DenucziTV-Setup-$version-x64.exe")
$hash = (Get-FileHash -LiteralPath $installer.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
[IO.File]::WriteAllText("$($installer.FullName).sha256", "$hash  $($installer.Name)`n", [Text.Encoding]::ASCII)

$buildInfo = [ordered]@{
    applicationVersion = $version
    buildNumber = $buildNumber
    sourceTag = $sourceTag
    sourceCommit = $sourceCommit
    architecture = 'x64'
    installer = $installer.Name
    sha256 = $hash
    signatureStatus = (Get-AuthenticodeSignature -LiteralPath $installer.FullName).Status.ToString()
    runtimeVersion = (Get-Item -LiteralPath (Join-Path $bundle 'vcruntime140.dll')).VersionInfo.FileVersion
}
$buildInfoPath = Join-Path $output "DenucziTV-Setup-$version-x64.build-info.json"
[IO.File]::WriteAllText($buildInfoPath, ($buildInfo | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
Write-Output "Created: $($installer.FullName)"
Write-Output "SHA256: $hash"
