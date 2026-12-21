# Verify the extracted release, not just the archive's filenames.
param(
    [Parameter(Mandatory)][string]$Directory,
    [Parameter(Mandatory)][ValidateSet('x64','arm64')][string]$Arch
)
$ErrorActionPreference = 'Stop'

# Hash of libmpv-2.dll *after* extraction from the pinned 20261123 SDK.
$hashes = @{
    x64   = '02294dae539c811a4439e6947f057df43fec7efe2386ce84148e91939600520c'
    arm64 = '21a9f8a2d73dd73dc7e4d6a668d30c9a597fd4f93bfa0e613c4b8b8931fea2a5'
}
$machine = if ($Arch -eq 'arm64') { 0xaa64 } else { 0x8664 }
foreach ($name in @(
    'collection_down.exe', 'flutter_windows.dll', 'collection_bridge.dll',
    'media_kit_libs_windows_video_plugin.dll', 'media_kit_video_plugin.dll', 'libmpv-2.dll'
)) {
    $file = Join-Path $Directory $name
    $stream = [IO.BinaryReader]::new([IO.File]::OpenRead($file))
    try {
        if ($stream.ReadUInt16() -ne 0x5a4d) { throw "Invalid DOS header: $file" }
        $stream.BaseStream.Position = 0x3c
        $stream.BaseStream.Position = $stream.ReadUInt32()
        if ($stream.ReadUInt32() -ne 0x4550 -or $stream.ReadUInt16() -ne $machine) {
            throw "Expected $Arch PE: $file"
        }
    } finally { $stream.Dispose() }
}
$mpv = Join-Path $Directory 'libmpv-2.dll'
if ((Get-FileHash -Algorithm SHA256 -LiteralPath $mpv).Hash -ne $hashes[$Arch]) {
    throw "Invalid extracted libmpv-2.dll for $Arch"
}
foreach ($name in 'libEGL.dll','libGLESv2.dll','vk_swiftshader.dll') {
    if (Test-Path -LiteralPath (Join-Path $Directory $name)) { throw "Stale ANGLE file: $name" }
}
