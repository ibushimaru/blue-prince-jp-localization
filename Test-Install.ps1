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
    $personal = Join-Path $expected 'user-note.txt'
    $dll = Join-Path $expected 'BluePrinceI18n.dll'
    $csv = Join-Path $expected 'translations/runtime.csv'
    $same = Join-Path $expected 'fonts/font_mapping.csv'
    $missing = Join-Path $expected 'THIRD_PARTY_NOTICES.txt'
    [IO.File]::WriteAllText($personal, 'keep')
    [IO.File]::WriteAllText($dll, 'older dll')
    [IO.File]::WriteAllText($csv, 'older dictionary')
    [IO.File]::Delete($missing)
    [IO.File]::SetLastWriteTimeUtc($same, [datetime]'2001-01-01')
    $stamp = [IO.File]::GetLastWriteTimeUtc($same)
    # Allow reading the CSV but deny replacement after earlier files changed.
    $lock = [IO.File]::Open($csv, 'Open', 'Read', 'Read')
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -NonInteractive
        if ($LASTEXITCODE -eq 0) { throw 'Expected the locked update to fail.' }
    } finally { $lock.Dispose() }
    if ([IO.File]::ReadAllText($dll) -ne 'older dll' -or [IO.File]::ReadAllText($csv) -ne 'older dictionary' -or
        (Test-Path -LiteralPath $missing) -or (Get-ChildItem -LiteralPath $game -Force -Filter '.blue-prince-jp-stage-*')) {
        throw 'Failed update did not roll back cleanly.'
    }
    foreach ($attempt in 1,2) {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -NonInteractive
        if ($LASTEXITCODE -ne 0 -or [IO.File]::ReadAllText($personal) -ne 'keep' -or
            [IO.File]::GetLastWriteTimeUtc($same) -ne $stamp -or (Test-Path (Join-Path $game 'BluePrinceJP-backups')) -or
            (Get-ChildItem -LiteralPath $game -Force -Filter '.blue-prince-jp-stage-*')) {
            throw 'Unexpected backup, leftover staging directory or change to an unrelated file.'
        }
        foreach ($file in @($dll,$csv,$missing)) {
            $src = Join-Path $package $file.Substring($game.Length + 1)
            if ((Get-FileHash -LiteralPath $file).Hash -ne (Get-FileHash -LiteralPath $src).Hash) { throw "Mismatch: $file" }
        }
    }
    Write-Host 'Installer smoke passed: fresh install, update, rollback, unchanged files, missing files and repeat update.'
    # Legacy backups, if present, should still be moved on uninstall.
    [IO.Directory]::CreateDirectory((Join-Path $game 'BluePrinceJP-backups')) | Out-Null
    # Include a pre-existing plugin, config, the prior install, and unrelated game data.
    $plugin = Join-Path $game 'BepInEx/plugins/OtherMod.dll'
    $config = Join-Path $game 'BepInEx/config/other.cfg'
    [IO.Directory]::CreateDirectory((Split-Path $config -Parent)) | Out-Null
    [IO.File]::WriteAllText($plugin, 'other mod')
    [IO.File]::WriteAllText($config, 'other config')
    $protected = Join-Path $game 'save-example.dat'
    [IO.File]::WriteAllText($protected, 'unchanged')
    if (!(Test-Path -LiteralPath (Join-Path $package 'Uninstall.cmd') -PathType Leaf)) { throw 'Missing uninstall launcher.' }
    $roots = @('BepInEx','dotnet','winhttp.dll','doorstop_config.ini','.doorstop_version','BluePrinceJP-backups')
    $lock = [IO.File]::Open((Join-Path $game 'winhttp.dll'),'Open','Read','None')
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -Uninstall -NonInteractive
        if ($LASTEXITCODE -eq 0) { throw 'Uninstall should stop on a locked file.' }
    } finally { $lock.Dispose() }
    foreach ($n in $roots) {
        if (!(Test-Path -LiteralPath (Join-Path $game $n))) { throw "Failed rollback for $n" }
    }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -Uninstall -NonInteractive
    if ($LASTEXITCODE -ne 0) { throw 'Uninstall failed.' }
    $saved = @(Get-ChildItem -LiteralPath (Split-Path $game -Parent) -Directory -Filter 'BluePrince-Mods-*')
    if ($saved.Count -ne 1) { throw 'Expected one external backup.' }
    foreach ($n in $roots) {
        if ((Test-Path -LiteralPath (Join-Path $game $n)) -or !(Test-Path -LiteralPath (Join-Path $saved[0].FullName $n))) { throw "Uninstall missed $n" }
    }
    if ([IO.File]::ReadAllText((Join-Path $saved[0].FullName 'BepInEx/plugins/OtherMod.dll')) -ne 'other mod' -or
        [IO.File]::ReadAllText((Join-Path $saved[0].FullName 'BepInEx/config/other.cfg')) -ne 'other config' -or
        [IO.File]::ReadAllText($protected) -ne 'unchanged' -or !(Test-Path -LiteralPath $asm) -or
        !(Test-Path -LiteralPath (Join-Path $game 'BLUE PRINCE.exe'))) { throw 'Uninstall did not preserve the original data.' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -Uninstall -NonInteractive
    if ($LASTEXITCODE -ne 0) { throw 'Repeating uninstall failed.' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $game -NonInteractive
    if ($LASTEXITCODE -ne 0 -or !(Test-Path -LiteralPath (Join-Path $expected 'BluePrinceI18n.dll'))) { throw 'Reinstall failed.' }
    Write-Host 'Uninstall passed: rollback, complete removal, backup, preservation, repeat and reinstall.'
    # Simulate a second installation registered by the Xbox app, without Store access.
    $parent = Join-Path $root 'Xbox library/CustomGameId'
    $content = Join-Path $parent 'Content'
    [IO.Directory]::CreateDirectory($content) | Out-Null
    $manifest = Join-Path $content 'MicrosoftGame.config'
    $xcore = Join-Path $content 'BepInEx/core/BepInEx.Unity.IL2CPP.dll'
    $score = Join-Path $game 'BepInEx/core/BepInEx.Unity.IL2CPP.dll'
    $xplugin = Join-Path $content 'BepInEx/plugins/BluePrinceI18n/BluePrinceI18n.dll'
    $xml = '<Game xmlns="urn:fixture"><Identity Name="RawFury.BluePrince"/><StoreId>9PFRTPRQ569Q</StoreId><ExecutableList><Executable Name="BluePrince-Win64.exe"/></ExecutableList></Game>'
    foreach ($name in @('BLUE PRINCE.exe','GameAssembly.dll')) {
        [IO.File]::WriteAllText((Join-Path $content $name),'fixture')
    }
    foreach ($bad in @('<Game', $xml.Replace('RawFury.BluePrince','Other.Game'), $xml.Replace('9PFRTPRQ569Q','OtherId'))) {
        [IO.File]::WriteAllText($manifest,$bad)
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $content -NonInteractive
        if ($LASTEXITCODE -eq 0 -or (Test-Path $xcore)) { throw 'Invalid Xbox manifest was accepted.' }
    }
    [IO.File]::WriteAllText($manifest,$xml)
    Rename-Item -LiteralPath (Join-Path $content 'BLUE PRINCE.exe') -NewName 'BluePrince-Win64.exe'
    $mock = Join-Path $root 'MockStore.ps1'
    Set-Content -LiteralPath $mock -Encoding ascii -Value @'
param($Installer,$Location)
function Get-AppxPackage {
    param($Name,$ErrorAction)
    if ($Name -eq 'RawFury.BluePrince') {
        [pscustomobject]@{InstallLocation=$Location; PackageFamilyName='RawFury.BluePrince_9s0pnehqffj7t'}
    }
}
& $Installer -NonInteractive
exit $LASTEXITCODE
'@
    if ((Get-FileHash -LiteralPath $score).Hash -ne '63f05053e533caf73ec12d9429873ca2d97897b99de551e9f4ac8dc81510e6da') { throw 'Unexpected Steam loader.' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $mock $ps $parent
    if ($LASTEXITCODE -eq 0 -or (Test-Path $xcore)) { throw 'Installer silently picked one of two editions.' }
    Remove-Item -LiteralPath $asm
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $mock $ps $parent
    if ($LASTEXITCODE -ne 0 -or !(Test-Path $xplugin) -or
        (Get-FileHash -LiteralPath $xcore).Hash -ne '46cf1ef802bdf8cb6587fc1e4d98f7af1073a60487b39a64e230e6f6e4c23aec') { throw 'Xbox detection or loader selection failed.' }
    New-Item -ItemType File -Path $asm | Out-Null
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ps -GamePath $parent -Uninstall -NonInteractive
    $backups = @(Get-ChildItem -LiteralPath (Split-Path $parent -Parent) -Directory -Filter 'BluePrince-Mods-*')
    if ($LASTEXITCODE -ne 0 -or $backups.Count -ne 1 -or (Test-Path $xcore) -or
        !(Test-Path (Join-Path $backups[0].FullName 'BepInEx/plugins/BluePrinceI18n/BluePrinceI18n.dll')) -or
        !(Test-Path $score) -or [IO.File]::ReadAllText($manifest) -ne $xml) { throw 'Xbox uninstall did not isolate the selected game.' }
    Write-Host 'Xbox fixtures passed: identity checks, ambiguous editions, registered install, loader hash and isolated uninstall.'
} finally {
    if ($oldPath) {
        Set-ItemProperty -LiteralPath $reg -Name SteamPath -Value $oldPath.Value
    } elseif (Test-Path -LiteralPath $reg) {
        Remove-ItemProperty -LiteralPath $reg -Name SteamPath -ErrorAction SilentlyContinue
        if (!$hadReg) { Remove-Item -LiteralPath $reg -ErrorAction SilentlyContinue }
    }
    if (Test-Path -LiteralPath $root) { Remove-Item -LiteralPath $root -Recurse -Force }
}
