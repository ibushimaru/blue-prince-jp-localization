param([Parameter(Mandatory=$true)][string]$FixtureZip)

$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('BluePrinceInstallerTest-' + [Guid]::NewGuid().ToString('N'))
try {
    $game = Join-Path $root 'Test With Spaces'
    [IO.Directory]::CreateDirectory($game) | Out-Null
    New-Item -ItemType File -Path (Join-Path $game 'BLUE PRINCE.exe') | Out-Null
    New-Item -ItemType File -Path (Join-Path $game 'GameAssembly.dll') | Out-Null
    $package = Join-Path $root 'fixture'
    Expand-Archive -LiteralPath $FixtureZip -DestinationPath $package
    $archive = Join-Path $root 'loader.zip'
    Invoke-WebRequest -UseBasicParsing -Uri 'https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip' -OutFile $archive

    $ps = Join-Path $package 'Install.ps1'
    $expected = Join-Path $game 'BepInEx/plugins/BluePrinceI18n'
    $bad = Join-Path $root 'bad.zip'
    Set-Content -LiteralPath $bad 'corrupted'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -LoaderZip $bad
    if ($LASTEXITCODE -eq 0 -or (Test-Path $expected) -or (Test-Path (Join-Path $game 'winhttp.dll'))) {
        throw 'Corrupted loader was not rejected before writing.'
    }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -LoaderZip $archive
    if ($LASTEXITCODE -ne 0 -or !(Test-Path (Join-Path $game 'winhttp.dll')) -or
        !(Test-Path (Join-Path $expected 'BluePrinceI18n.dll'))) { throw 'Fresh install failed' }
    New-Item -ItemType File -Path (Join-Path $expected 'old-lqa-state.txt') | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game
    if ($LASTEXITCODE -ne 0 -or (Test-Path (Join-Path $expected 'old-lqa-state.txt')) -or
        !(Get-ChildItem -Path (Join-Path $game 'BluePrinceJP-backups') -Filter 'old-lqa-state.txt' -File -Recurse)) {
        throw 'Update did not isolate the old version.'
    }
    Write-Host 'Installer smoke passed: checksum rejection, clean install, and old-version backup.'
} finally {
    if (Test-Path $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
