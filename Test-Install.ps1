param([Parameter(Mandatory=$true)][string]$FixtureZip)

$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('BluePrinceInstallerTest-' + [Guid]::NewGuid().ToString('N'))
$reg = 'HKCU:\Software\Valve\Steam'
$hadReg = Test-Path -LiteralPath $reg
$oldProperties = if ($hadReg) { Get-ItemProperty -LiteralPath $reg -ErrorAction SilentlyContinue }
$oldPath = if ($oldProperties) { $oldProperties.PSObject.Properties['SteamPath'] }

function New-FakeGame([string]$Library, [string]$Leaf, [string]$AppId = '1569580') {
    $folder = Join-Path $Library "steamapps/common/$Leaf"
    [IO.Directory]::CreateDirectory($folder) | Out-Null
    New-Item -ItemType File -Path (Join-Path $folder 'BLUE PRINCE.exe') | Out-Null
    New-Item -ItemType File -Path (Join-Path $folder 'GameAssembly.dll') | Out-Null
    Set-Content -LiteralPath (Join-Path $Library 'steamapps/appmanifest_1569580.acf') -Encoding UTF8 -Value @"
"AppState"
{
    "appid" "$AppId"
    "installdir" "$Leaf"
}
"@
    return $folder
}
try {
    $steam = Join-Path $root 'Steam client'
    $external = Join-Path $root 'Secondary Library'
    $game = New-FakeGame $external 'A Custom Steam Install'
    $other = New-FakeGame $steam 'Blue Prince'
    $ignored = Join-Path $root 'Incorrect Library'
    $wrong = New-FakeGame $ignored 'Blue Prince' '123456'
    if (!$hadReg) { New-Item -Path $reg -Force | Out-Null }
    Set-ItemProperty -LiteralPath $reg -Name SteamPath -Value $steam
    Set-Content -LiteralPath (Join-Path $steam 'steamapps/libraryfolders.vdf') -Encoding UTF8 -Value @"
"libraryfolders"
{
    "0"
    {
        "path" "$($steam.Replace('\','\\'))"
        "apps"
        {
            "1569580" "1000"
        }
    }
    "1"
    {
        "path" "$($external.Replace('\','\\'))"
        "apps"
        {
            "1569580" "1000"
        }
    }
    "2"
    {
        "path" "$($ignored.Replace('\','\\'))"
    }
}
"@
    $package = Join-Path $root 'fixture'
    Expand-Archive -LiteralPath $FixtureZip -DestinationPath $package
    $archive = Join-Path $package 'vendor/BepInEx.zip'
    if (!(Test-Path -LiteralPath $archive -PathType Leaf)) { throw 'Fixture did not include the official loader.' }
    $ps = Join-Path $package 'Install.ps1'
    $expected = Join-Path $game 'BepInEx/plugins/BluePrinceI18n'
    $otherExpected = Join-Path $other 'BepInEx'

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -NonInteractive
    if ($LASTEXITCODE -eq 0 -or (Test-Path $expected) -or (Test-Path $otherExpected)) {
        throw 'Installer chose a folder despite multiple valid Steam copies.'
    }
    Remove-Item -LiteralPath (Join-Path $other 'GameAssembly.dll')
    $asm = Join-Path $game 'GameAssembly.dll'
    Remove-Item -LiteralPath $asm
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -NonInteractive
    if ($LASTEXITCODE -eq 0 -or (Test-Path $expected) -or (Test-Path (Join-Path $wrong 'BepInEx'))) {
        throw 'An incomplete or wrong-app-id folder was accepted.'
    }
    New-Item -ItemType File -Path $asm | Out-Null

    $held = Join-Path $root 'verified-loader.zip'
    Move-Item -LiteralPath $archive -Destination $held
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -NonInteractive
        if ($LASTEXITCODE -eq 0 -or (Test-Path $expected) -or (Test-Path (Join-Path $game 'winhttp.dll'))) {
            throw 'Missing bundled loader was not rejected before writing.'
        }
        Set-Content -LiteralPath $archive 'corrupted archive'
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -NonInteractive
        if ($LASTEXITCODE -eq 0 -or (Test-Path $expected) -or (Test-Path (Join-Path $game 'winhttp.dll'))) {
            throw 'Corrupted bundled loader was not rejected before writing.'
        }
    } finally {
        if (Test-Path -LiteralPath $archive) { Remove-Item -LiteralPath $archive -Force }
        Move-Item -LiteralPath $held -Destination $archive
    }
    # No -GamePath: this exercises the same detection as double-clicking Install.cmd.
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -NonInteractive
    if ($LASTEXITCODE -ne 0 -or !(Test-Path (Join-Path $game 'winhttp.dll')) -or
        !(Test-Path (Join-Path $expected 'BluePrinceI18n.dll'))) { throw 'Fresh install via Steam library detection failed.' }
    New-Item -ItemType File -Path (Join-Path $expected 'old-lqa-state.txt') | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game
    if ($LASTEXITCODE -ne 0 -or (Test-Path (Join-Path $expected 'old-lqa-state.txt')) -or
        !(Get-ChildItem -Path (Join-Path $game 'BluePrinceJP-backups') -Filter 'old-lqa-state.txt' -File -Recurse)) {
        throw 'Update did not isolate the old version.'
    }
    Write-Host 'Installer smoke passed: Steam secondary-library detection, rejection of ambiguous/incomplete copies and missing/corrupted loader, offline clean install, and update backup.'
} finally {
    if ($oldPath) {
        Set-ItemProperty -LiteralPath $reg -Name SteamPath -Value $oldPath.Value
    } elseif (Test-Path -LiteralPath $reg) {
        Remove-ItemProperty -LiteralPath $reg -Name SteamPath -ErrorAction SilentlyContinue
        if (!$hadReg) { Remove-Item -LiteralPath $reg -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
