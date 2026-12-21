param(
    [Parameter(Mandatory)][ValidateSet('x64','arm64')][string]$Arch
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$packages = @(Get-ChildItem "$root/dist/Collection-Down-*-windows-$Arch.zip" |
    Where-Object { $_.Name -notlike '*-tui-*' })
if ($packages.Count -ne 1) { throw 'Expected one Windows GUI ZIP' }
$zip = $packages[0].FullName
$report = "$zip.verified.json"
if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report }
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $zip).Hash.ToLowerInvariant()
$work = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
$bin = Join-Path $work 'app'
New-Item -ItemType Directory -Path $work | Out-Null
try {
    Expand-Archive -LiteralPath $zip -DestinationPath $bin
    & "$PSScriptRoot/check-windows-package.ps1" -Directory $bin -Arch $Arch
    Copy-Item "$PSScriptRoot/fixtures/playback.mp4" $work
    $process = Start-Process -FilePath "$bin/collection_down.exe" -WorkingDirectory $work `
        -ArgumentList '--verify-playback' -PassThru `
        -RedirectStandardOutput "$work/stdout.txt" -RedirectStandardError "$work/stderr.txt"
    $timeout = !$process.WaitForExit(60000)
    if ($timeout) { $process.Kill() }
    $process.WaitForExit()
    Write-Host "ZIP=$hash arch=$Arch PID=$($process.Id) exit=$($process.ExitCode)"
    foreach ($file in 'stdout.txt','stderr.txt','frames.txt') {
        if (Test-Path "$work/$file") { Get-Content "$work/$file" }
    }
    if ($timeout -or $process.ExitCode -ne 0) { throw 'Playback failed or timed out' }
    & dart "$PSScriptRoot/check-playback.dart" $work
    if ($LASTEXITCODE -ne 0) { throw 'Invalid video or audio evidence' }
    @{ arch=$Arch; sha256=$hash; d3d11=$true; software=$true } |
        ConvertTo-Json | Set-Content -Encoding ascii -LiteralPath $report
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force
}
