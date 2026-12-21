[CmdletBinding()]
param(
    [ValidateSet("all", "windows", "android")]
    [string]$Platform = "all",
    [ValidateSet("arm64", "x64", "both")]
    [string]$AndroidAbi = "arm64",
    [ValidateSet("arm64", "x64")]
    [string]$WindowsArch = "x64",
    [switch]$SkipPubGet
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$dist = Join-Path $root "dist"
$app = Join-Path $root "app"
$version = & python "$PSScriptRoot/stage-release.py" --gui-version
if ($LASTEXITCODE -ne 0 -or !$version) { throw "Missing or invalid app version" }
$numericVersion = $version.Split('-')[0]
$base = "Collection-Down-$version"
Add-Type -AssemblyName System.IO.Compression.FileSystem
[void][System.IO.Directory]::CreateDirectory($dist)

function Invoke-CollectionFlutter {
    param([string[]]$FlutterArgs)
    # Windows PowerShell treats Cargo's normal stderr progress as errors
    # when the caller redirects logs. The native exit code is authoritative.
    $null = Get-Command flutter -ErrorAction Stop
    $ErrorActionPreference = "Continue"
    & flutter @FlutterArgs 2>&1 | ForEach-Object { $_.ToString() }
    if ($LASTEXITCODE -ne 0) { throw "Flutter command failed with status $LASTEXITCODE" }
}

function Test-CollectionPackage {
    param([string]$File, [string[]]$Required, [string]$Abi)
    $archive = [System.IO.Compression.ZipFile]::OpenRead($File)
    try {
        $names = @($archive.Entries | ForEach-Object { $_.FullName.Replace('\','/') })
        foreach ($requiredFile in $Required) {
            if ($names -cnotcontains $requiredFile) { throw "Package is missing $requiredFile" }
        }
        if ($Abi -and ($names | Where-Object { $_ -match '^lib/[^/]+/.+\.so$' -and !$_.StartsWith("lib/$Abi/") })) {
            throw "Unexpected ABI in $File"
        }
    } finally { $archive.Dispose() }
}

function Save-CollectionArtifact {
    param([string]$File)
    $checksum = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLowerInvariant()
    $name = Split-Path -Leaf $File
    [System.IO.File]::WriteAllText("$File.sha256", "$checksum  $name" + [Environment]::NewLine, [System.Text.Encoding]::ASCII)
    Write-Output "$File ($([math]::Round((Get-Item -LiteralPath $File).Length / 1MB, 1)) MiB)"
}

$originalPath = $env:PATH
$originalToolchain = $env:RUSTUP_TOOLCHAIN
Push-Location -LiteralPath $app
try {
    # Actions installs the Android targets on the pinned rustup default.
    if ($WindowsArch -eq "x64" -and !$originalToolchain -and $env:GITHUB_ACTIONS -ne "true") {
        $env:RUSTUP_TOOLCHAIN = "stable-x86_64-pc-windows-msvc"
    }
    $localTools = Join-Path $root "target\tools\bin"
    if (Test-Path -LiteralPath $localTools) { $env:PATH = "$localTools;$env:PATH" }
    if (!$SkipPubGet) { Invoke-CollectionFlutter -FlutterArgs @("pub", "get", "--enforce-lockfile") }
    if ($Platform -in @("all","windows")) {
        $native = [System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()
        if ($native -ne $WindowsArch) { throw "Flutter builds for the host ($native), not $WindowsArch" }
        # Flutter reuses the install directory. Do not ship stale ANGLE libraries.
        $runner = Join-Path $app "build\windows\$WindowsArch\runner\Release"
        if (Test-Path -LiteralPath $runner) { Remove-Item -LiteralPath $runner -Force -Recurse }
        Invoke-CollectionFlutter -FlutterArgs @("build","windows","--release","--no-pub","--build-name=$numericVersion")
        & "$PSScriptRoot/check-windows-package.ps1" -Directory $runner -Arch $WindowsArch
        $zip = Join-Path $dist "$base-windows-$WindowsArch.zip"
        $tmp = Join-Path $dist ([System.IO.Path]::GetRandomFileName())
        try {
            [System.IO.Compression.ZipFile]::CreateFromDirectory($runner, $tmp, [System.IO.Compression.CompressionLevel]::Optimal, $false)
            $required = @(
                "collection_down.exe","collection_bridge.dll","flutter_windows.dll",
                "msvcp140.dll","vcruntime140.dll",
                "libmpv-2.dll","media_kit_libs_windows_video_plugin.dll",
                "media_kit_video_plugin.dll","data/app.so","data/icudtl.dat","data/flutter_assets/AssetManifest.bin"
            )
            if ($WindowsArch -eq "x64") {
                $required += "vcruntime140_1.dll"
            }
            Test-CollectionPackage -File $tmp -Required $required
            Move-Item -LiteralPath $tmp -Destination $zip -Force
        } finally {
            if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp }
        }
        Save-CollectionArtifact $zip
    }

    if ($Platform -in @("all","android")) {
        if (!(Get-Command cargo-ndk -ErrorAction SilentlyContinue)) { throw "Install cargo-ndk first" }
        $targets = if ($AndroidAbi -eq "both") { @("x64","arm64") } else { @($AndroidAbi) }
        foreach ($target in $targets) {
            $abi = if ($target -eq "arm64") { "arm64-v8a" } else { "x86_64" }
            Invoke-CollectionFlutter -FlutterArgs @("build","apk","--release","--no-pub","--target-platform","android-$target")
            $apk = Join-Path $app "build\app\outputs\flutter-apk\app-release.apk"
            Test-CollectionPackage -File $apk -Abi $abi -Required @(
                "AndroidManifest.xml","lib/$abi/libflutter.so","lib/$abi/libapp.so","lib/$abi/libcollection_bridge.so",
                "lib/$abi/libmpv.so","lib/$abi/libmediakitandroidhelper.so"
            )
            $destination = Join-Path $dist "$base-android-$target.apk"
            Copy-Item -LiteralPath $apk -Destination $destination -Force
            Save-CollectionArtifact $destination
        }
    }
} finally {
    Pop-Location
    $env:PATH = $originalPath
    $env:RUSTUP_TOOLCHAIN = $originalToolchain
}
