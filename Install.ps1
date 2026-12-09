param(
    [string]$GamePath,
    [string]$LoaderZip,
    [switch]$NonInteractive
)
$ErrorActionPreference = 'Stop'
$LoaderUri = 'https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip'
$LoaderHash = '3616d6a67f5f595973ec4aa7bd7edaf7f799d5bb9926f7146a6dcc7b4abf478f'

function Assert-PlainFolder([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Refusing to modify a non-directory or linked folder: $Path"
        }
    }
}
function Test-BluePrinceFolder([string]$Path) {
    if (!$Path -or !(Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    foreach ($name in @('BLUE PRINCE.exe', 'GameAssembly.dll')) {
        $f = Get-Item -LiteralPath (Join-Path $Path $name) -Force -ErrorAction SilentlyContinue
        if (!$f -or $f.PSIsContainer -or ($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) { return $false }
    }
    return $true
}

function Read-SteamPath([string]$Value) {
    # Steam VDF escapes literal backslashes. Accept only absolute local drive paths.
    $path = $Value.Replace('\\', '\')
    if ($path -match '^[a-zA-Z]:[\\/]') { return $path }
}

function Find-BluePrinceGameFolders {
    $appId = '1569580'
    # Steam can be moved, installed 32/64-bit, or keep games on other drives.
    $roots = @(
        (Get-ItemProperty -LiteralPath 'HKCU:\Software\Valve\Steam' -Name SteamPath -ErrorAction SilentlyContinue).SteamPath
        (Get-ItemProperty -LiteralPath 'HKLM:\Software\WOW6432Node\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue).InstallPath
        (Get-ItemProperty -LiteralPath 'HKLM:\Software\Valve\Steam' -Name InstallPath -ErrorAction SilentlyContinue).InstallPath
    )
    foreach ($programFiles in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if ($programFiles) { $roots += (Join-Path $programFiles 'Steam') }
    }
    $libraries = @()
    foreach ($root in $roots) {
        if (!$root -or $root -notmatch '^[a-zA-Z]:[\\/]' -or !(Test-Path -LiteralPath $root -PathType Container)) { continue }
        $libraries += $root
        $folders = Join-Path $root 'steamapps/libraryfolders.vdf'
        if (!(Test-Path -LiteralPath $folders -PathType Leaf)) { continue }
        $source = Get-Content -LiteralPath $folders -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        # Also accept Steam's old flat numbered library entries.
        foreach ($m in [regex]::Matches([string]$source, '(?im)^\s*"(?:path|[0-9]+)"\s+"([^"\r\n]+)"')) {
            $library = Read-SteamPath $m.Groups[1].Value
            if ($library) { $libraries += $library }
        }
    }
    $found = @()
    $sawManifest = $false
    foreach ($library in ($libraries | Sort-Object -Unique)) {
        $apps = Join-Path $library 'steamapps'
        $manifest = Join-Path $apps "appmanifest_$appId.acf"
        if (!(Test-Path -LiteralPath $manifest -PathType Leaf)) { continue }
        $sawManifest = $true
        $contents = Get-Content -LiteralPath $manifest -Raw -Encoding UTF8 -ErrorAction SilentlyContinue
        if ([string]$contents -notmatch '(?im)^\s*"appid"\s+"1569580"') { continue }
        $m = [regex]::Match([string]$contents, '(?im)^\s*"installdir"\s+"([^"\r\n]+)"')
        if (!$m.Success) { continue }
        $leaf = $m.Groups[1].Value
        if ($leaf -match '[\\/:*?"<>|]' -or $leaf.EndsWith('.') -or $leaf.EndsWith(' ')) { continue }
        $candidate = Join-Path (Join-Path $apps 'common') $leaf
        if (Test-BluePrinceFolder $candidate) { $found += (Resolve-Path -LiteralPath $candidate).Path }
    }
    if (!$sawManifest) {
        foreach ($library in ($libraries | Sort-Object -Unique)) {
            $candidate = Join-Path $library 'steamapps/common/Blue Prince'
            if (Test-BluePrinceFolder $candidate) { $found += (Resolve-Path -LiteralPath $candidate).Path }
        }
    }
    $found | Sort-Object -Unique
}

try {
    $source = Join-Path $PSScriptRoot 'BepInEx/plugins/BluePrinceI18n'
    if (!(Test-Path -LiteralPath (Join-Path $source 'BluePrinceI18n.dll') -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $source 'fonts/baked-release/catalog.json') -PathType Leaf)) {
        throw 'Extract the whole release ZIP before running Install.cmd.'
    }
    if (Get-Process -Name 'BLUE PRINCE' -ErrorAction SilentlyContinue) {
        throw 'Exit Blue Prince before installing the mod.'
    }
    if (!$GamePath) {
        # An archive extracted as a subfolder of the game already has a local target.
        $nearby = Split-Path -Parent $PSScriptRoot | Where-Object { Test-BluePrinceFolder $_ }
        $candidates = if ($nearby) { @($nearby) } else { @(Find-BluePrinceGameFolders) }
        $candidates = @($candidates)
        if ($candidates.Count -eq 1) {
            $GamePath = $candidates[0]
            Write-Host "Blue Prince found: $GamePath"
        } else {
            if ($NonInteractive) {
                throw "Found $($candidates.Count) matching Blue Prince locations. Use -GamePath to select one."
            }
            Add-Type -AssemblyName System.Windows.Forms
            $dialog = New-Object Windows.Forms.FolderBrowserDialog
            $dialog.Description = if ($candidates.Count -gt 1) {
                'More than one Blue Prince installation was found. Select the one to modify.'
            } else { 'Blue Prince was not found automatically. Select the game folder (BLUE PRINCE.exe).' }
            if ($candidates.Count -gt 0) { $dialog.SelectedPath = $candidates[0] }
            $dialog.ShowNewFolderButton = $false
            try {
                if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { exit 0 }
                $GamePath = $dialog.SelectedPath
            } finally { $dialog.Dispose() }
        }
    }
    $target = (Resolve-Path -LiteralPath $GamePath).Path
    Assert-PlainFolder $target
    if ($target -eq $PSScriptRoot) {
        throw 'Extract the release ZIP to a separate folder, not directly into the game folder.'
    }
    if (!(Test-BluePrinceFolder $target)) {
        throw 'Select the Blue Prince game folder, not the BepInEx or download folder.'
    }
    $bepin = Join-Path $target 'BepInEx'
    $plugins = Join-Path $bepin 'plugins'
    $dest = Join-Path $plugins 'BluePrinceI18n'
    foreach ($dir in @($bepin, $plugins, $dest)) { Assert-PlainFolder $dir }
    $loaderRoots = @('BepInEx', 'dotnet', 'winhttp.dll', 'doorstop_config.ini', '.doorstop_version', 'changelog.txt')
    $core = Join-Path $bepin 'core/BepInEx.Unity.IL2CPP.dll'
    $existing = (Test-Path -LiteralPath $core -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $target 'winhttp.dll') -PathType Leaf) -and
        (Test-Path -LiteralPath (Join-Path $target 'doorstop_config.ini') -PathType Leaf)
    $scratch = Join-Path ([IO.Path]::GetTempPath()) ('blue-prince-jp-' + [Guid]::NewGuid().ToString('N'))
    $stage = Join-Path $target ('.blue-prince-jp-stage-' + [Guid]::NewGuid().ToString('N'))
    $added = New-Object 'System.Collections.Generic.List[string]'
    $backup = $null
    try {
        if (!$existing) {
            foreach ($name in $loaderRoots) {
                if (Test-Path -LiteralPath (Join-Path $target $name)) {
                    throw "An incomplete or different loader already exists: $name. No files were replaced."
                }
            }
            [IO.Directory]::CreateDirectory($scratch) | Out-Null
            if (!$LoaderZip) {
                $LoaderZip = Join-Path $scratch 'bepinex.zip'
                [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
                Invoke-WebRequest -UseBasicParsing -Uri $LoaderUri -OutFile $LoaderZip
            }
            if ((Get-FileHash -LiteralPath $LoaderZip -Algorithm SHA256).Hash -ne $LoaderHash) {
                throw 'BepInEx download checksum mismatch. Nothing was installed.'
            }
            $loader = Join-Path $scratch 'loader'
            Expand-Archive -LiteralPath $LoaderZip -DestinationPath $loader
            if (!(Test-Path -LiteralPath (Join-Path $loader 'BepInEx/core/BepInEx.Unity.IL2CPP.dll') -PathType Leaf)) {
                throw 'Incomplete BepInEx archive.'
            }
            foreach ($name in $loaderRoots) {
                $from = Join-Path $loader $name
                $to = Join-Path $target $name
                if (!(Test-Path -LiteralPath $from)) { throw "Expected BepInEx file missing: $name" }
                if (Test-Path -LiteralPath $to) { throw "Destination appeared during install: $name" }
                $added.Add($to)
                Copy-Item -LiteralPath $from -Destination $to -Recurse -Force
            }
        }
        [IO.Directory]::CreateDirectory($plugins) | Out-Null
        Copy-Item -LiteralPath $source -Destination $stage -Recurse
        if (Test-Path -LiteralPath $dest) {
            $backups = Join-Path $target 'BluePrinceJP-backups'
            Assert-PlainFolder $backups
            [IO.Directory]::CreateDirectory($backups) | Out-Null
            $backup = Join-Path $backups ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8))
            [IO.Directory]::Move($dest, $backup)
        }
        [IO.Directory]::Move($stage, $dest)
    } catch {
        if ($backup -and (Test-Path -LiteralPath $backup) -and !(Test-Path -LiteralPath $dest)) {
            [IO.Directory]::Move($backup, $dest)
        }
        foreach ($path in $added) {
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
        }
        throw
    } finally {
        foreach ($path in @($scratch, $stage)) {
            if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
        }
    }
    if ($backup) { Write-Host "Old mod backed up to: $backup" }
    Write-Host 'Installed. Launch Blue Prince from Steam. The language switch is in Settings.'
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
