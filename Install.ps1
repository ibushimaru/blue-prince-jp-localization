param(
    [string]$GamePath,
    [string]$LoaderZip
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
        Add-Type -AssemblyName System.Windows.Forms
        $dialog = New-Object Windows.Forms.FolderBrowserDialog
        $dialog.Description = 'Select the Blue Prince game folder (BLUE PRINCE.exe).'
        $dialog.ShowNewFolderButton = $false
        try {
            if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { exit 0 }
            $GamePath = $dialog.SelectedPath
        } finally { $dialog.Dispose() }
    }
    $target = (Resolve-Path -LiteralPath $GamePath).Path
    Assert-PlainFolder $target
    if (!(Test-Path -LiteralPath (Join-Path $target 'BLUE PRINCE.exe') -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $target 'GameAssembly.dll') -PathType Leaf)) {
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
