param(
    [string]$GamePath,
    [switch]$NonInteractive,
    [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
$LoaderZip = Join-Path $PSScriptRoot 'vendor/BepInEx.zip'
$LoaderHash = '3616d6a67f5f595973ec4aa7bd7edaf7f799d5bb9926f7146a6dcc7b4abf478f'
$UnityBaseVersion = '6000.0.58'
$UnityBaseName = "$UnityBaseVersion.zip"
$UnityBaseZip = Join-Path $PSScriptRoot "vendor/$UnityBaseName"
$UnityBaseHash = 'd981f87af82975a83bc02dd440c976024b39c132ea51a79ad718b18251fecd5d'

function Assert-PlainFolder([string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $item = Get-Item -LiteralPath $Path -Force
        if (!$item.PSIsContainer -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "通常のフォルダではないため、変更できません: $Path"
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

function Move-BluePrinceMods([string]$Target, [string[]]$Names, [switch]$Silent) {
    # Move only these top-level entries, never enumerate or delete a plugin tree.
    $bep = Join-Path $Target 'BepInEx'
    $items = @()
    foreach ($name in $Names) {
        $path = Join-Path $Target $name
        if (!(Test-Path -LiteralPath $path)) { continue }
        $item = Get-Item -Force -LiteralPath $path
        $dir = $name -in @('BepInEx', 'dotnet', 'BluePrinceJP-backups')
        if (($item.PSIsContainer -ne $dir) -or ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "通常のファイルまたはフォルダではないため、処理を中止しました。 $path"
        }
        $items += $item
    }
    if (!$items.Count) { Write-Host '取り外すMODは見つかりませんでした。'; return }
    Assert-PlainFolder (Join-Path $bep 'core')
    if (!(Test-Path -LiteralPath (Join-Path $bep 'core/BepInEx.Unity.IL2CPP.dll') -PathType Leaf)) {
        throw 'Blue Prince用のBepInExを確認できません。何も移動していません。'
    }
    $config = Join-Path $Target 'doorstop_config.ini'
    if (Test-Path -LiteralPath $config) {
        $ini = [IO.File]::ReadAllText($config).Replace('\','/')
        if ($ini -notmatch '(?im)^\s*target_assembly\s*=\s*\.?/?BepInEx/core/BepInEx\.Unity\.IL2CPP\.dll\s*$') {
            throw '起動設定が標準のBepInExと異なるため、何も移動していません。'
        }
    }
    $parent = [IO.Directory]::GetParent($Target)
    if (!$parent) { throw 'ゲームフォルダの場所を確認してください。' }
    $save = Join-Path $parent.FullName ('BluePrince-Mods-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8))
    if (!$Silent) {
        Add-Type -AssemblyName System.Windows.Forms
        $question = @"
日本語MODとBepInExをまとめて取り外しますか？

以前から入っていたBepInExの他のMODもすべて無効になります。
ゲーム本体とセーブデータはそのままです。

ゲームフォルダ
$Target

退避先
$save
"@
        $answer = [Windows.Forms.MessageBox]::Show($question, 'Blue Prince アンインストール', 'YesNo', 'Warning', 'Button2')
        if ($answer -ne [Windows.Forms.DialogResult]::Yes) { Write-Host 'キャンセルしました。'; return }
    }
    if (Get-Process -Name 'BLUE PRINCE' -ErrorAction SilentlyContinue) {
        throw 'ゲームを終了してから、もう一度実行してください。'
    }
    $moved = [Collections.Generic.List[object]]::new()
    New-Item -ItemType Directory -Path $save -ErrorAction Stop | Out-Null
    try {
        foreach ($item in $items) {
            $to = Join-Path $save $item.Name
            if ($item.PSIsContainer) { [IO.Directory]::Move($item.FullName, $to) }
            else { [IO.File]::Move($item.FullName, $to) }
            $moved.Add($item)
        }
    } catch {
        $reason = $_.Exception.Message
        $failed = @()
        for ($i = $moved.Count - 1; $i -ge 0; $i--) {
            $item = $moved[$i]
            $from = Join-Path $save $item.Name
            try {
                if ($item.PSIsContainer) { [IO.Directory]::Move($from, $item.FullName) }
                else { [IO.File]::Move($from, $item.FullName) }
            } catch { $failed += $item.Name }
        }
        if ($failed.Count) { throw "元に戻せなかった項目があります。退避先を確認してください。 $save ($($failed -join ', '))" }
        try { [IO.Directory]::Delete($save, $false) } catch {}
        throw "取り外しを中止し、移動済みの項目を元に戻しました。 $reason"
    }
    Write-Host 'アンインストールが完了しました。'
    Write-Host "退避先 $save"
    Write-Host '動作確認後、不要になった退避フォルダは削除できます。'
}

try {
    if ($Uninstall -and $NonInteractive -and !$GamePath) {
        throw '自動処理の場合はゲームフォルダを指定してください。'
    }
    $source = Join-Path $PSScriptRoot 'BepInEx/plugins/BluePrinceI18n'
    if (!$Uninstall -and (!(Test-Path -LiteralPath (Join-Path $source 'BluePrinceI18n.dll') -PathType Leaf) -or
        !(Test-Path -LiteralPath (Join-Path $source 'fonts/baked-release/catalog.json') -PathType Leaf))) {
        throw 'ZIPをすべて展開してから Install.cmd を実行してください。'
    }
    if (Get-Process -Name 'BLUE PRINCE' -ErrorAction SilentlyContinue) {
        throw '『Blue Prince』を終了してから実行してください。'
    }
    if (!$GamePath) {
        # An archive extracted as a subfolder of the game already has a local target.
        $nearby = Split-Path -Parent $PSScriptRoot | Where-Object { Test-BluePrinceFolder $_ }
        $candidates = if ($nearby) { @($nearby) } else { @(Find-BluePrinceGameFolders) }
        $candidates = @($candidates)
        if ($candidates.Count -eq 1) {
            $GamePath = $candidates[0]
            Write-Host "ゲームフォルダを確認しました: $GamePath"
        } else {
            if ($NonInteractive) {
                throw "ゲームフォルダの候補は $($candidates.Count) 件です。-GamePath で指定してください。"
            }
            Add-Type -AssemblyName System.Windows.Forms
            $dialog = New-Object Windows.Forms.FolderBrowserDialog
            $dialog.Description = if ($candidates.Count -gt 1) {
                '『Blue Prince』が複数見つかりました。MODを入れるフォルダを選んでください。'
            } else { 'ゲームフォルダを自動で見つけられませんでした。BLUE PRINCE.exe のあるフォルダを選んでください。' }
            if ($candidates.Count -gt 0) { $dialog.SelectedPath = $candidates[0] }
            $dialog.ShowNewFolderButton = $false
            try {
                if ($dialog.ShowDialog() -ne [Windows.Forms.DialogResult]::OK) { exit 0 }
                $GamePath = $dialog.SelectedPath
            } finally { $dialog.Dispose() }
        }
    }
    $target = (Get-Item -LiteralPath $GamePath -Force).FullName
    Assert-PlainFolder $target
    if ($target -eq $PSScriptRoot) {
        throw 'ZIPはゲームフォルダとは別の場所に展開してください。'
    }
    if (!(Test-BluePrinceFolder $target)) {
        throw 'BepInExやダウンロード先ではなく、BLUE PRINCE.exe のあるフォルダを選んでください。'
    }
    $bepin = Join-Path $target 'BepInEx'
    $plugins = Join-Path $bepin 'plugins'
    $dest = Join-Path $plugins 'BluePrinceI18n'
    foreach ($dir in @($bepin, $plugins, $dest)) { Assert-PlainFolder $dir }
    # The vendor changelog is documentation, not a loader component. Keep it
    # in the bundled archive and leave any changelog already in the game alone.
    $loaderRoots = @('BepInEx', 'dotnet', 'winhttp.dll', 'doorstop_config.ini', '.doorstop_version')

    if ($Uninstall) {
        Move-BluePrinceMods -Target $target -Names ($loaderRoots + 'BluePrinceJP-backups') -Silent:$NonInteractive
        exit 0
    }

    # BepInEx uses a named ZIP cache before attempting its default URL. Seed it
    # only for the matching engine version; do not pin the user's BepInEx config.
    $seedUnityCache = $false
    if (Test-Path -LiteralPath $UnityBaseZip) {
        $bundled = Get-Item -LiteralPath $UnityBaseZip -Force
        if ($bundled.PSIsContainer -or ($bundled.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
            (Get-FileHash -LiteralPath $UnityBaseZip -Algorithm SHA256).Hash -ne $UnityBaseHash) {
            throw '同梱のUnity補助ファイルを照合できませんでした。ZIPを入手し直してください。'
        }
        $player = Get-Item -LiteralPath (Join-Path $target 'UnityPlayer.dll') -Force -ErrorAction SilentlyContinue
        if ($player -and !$player.PSIsContainer -and !($player.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $unityVersion = [string]$player.VersionInfo.ProductVersion
            $seedUnityCache = $unityVersion -match ('^' + [regex]::Escape($UnityBaseVersion) + '(?=\D|$)')
        }
    }
    $unityCache = Join-Path $bepin 'unity-libs'
    $unityCacheStage = $null
    $createdUnityCache = $false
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
            $foundLoaderFiles = @($loaderRoots | Where-Object {
                Test-Path -LiteralPath (Join-Path $target $_)
            })
            if ($foundLoaderFiles.Count -gt 0) {
                $found = $foundLoaderFiles -join '、'
                throw "ゲームフォルダにBepInExの起動に使うファイルやフォルダが一部だけ見つかったため、インストールを中止しました。既存のファイルは変更していません。検出した項目: $found"
            }
            if (!(Test-Path -LiteralPath $LoaderZip -PathType Leaf)) {
                throw '同梱の vendor/BepInEx.zip がありません。ZIPをすべて展開してください。'
            }
            if ((Get-FileHash -LiteralPath $LoaderZip -Algorithm SHA256).Hash -ne $LoaderHash) {
                throw '同梱のBepInExを照合できませんでした。ZIPを入手し直してください。'
            }
            [IO.Directory]::CreateDirectory($scratch) | Out-Null
            $loader = Join-Path $scratch 'loader'
            Write-Host 'BepInExを展開しています…'
            Expand-Archive -LiteralPath $LoaderZip -DestinationPath $loader
            if (!(Test-Path -LiteralPath (Join-Path $loader 'BepInEx/core/BepInEx.Unity.IL2CPP.dll') -PathType Leaf)) {
                throw '同梱のBepInExに必要なファイルがありません。'
            }
            Write-Host 'BepInExの展開が終わりました。起動用ファイルを配置しています…'
            foreach ($name in $loaderRoots) {
                $from = Join-Path $loader $name
                $to = Join-Path $target $name
                if (!(Test-Path -LiteralPath $from)) { throw "BepInExに必要なファイルがありません: $name" }
                if (Test-Path -LiteralPath $to) { throw "インストール中に既存ファイルが見つかりました: $name" }
                $added.Add($to)
                Copy-Item -LiteralPath $from -Destination $to -Recurse -Force
            }
        }
        if ($seedUnityCache) {
            Assert-PlainFolder $unityCache
            $unityDest = Join-Path $unityCache $UnityBaseName
            if (!(Test-Path -LiteralPath $unityDest)) {
                if (!(Test-Path -LiteralPath $unityCache)) {
                    [IO.Directory]::CreateDirectory($unityCache) | Out-Null
                    $createdUnityCache = $true
                }
                $unityCacheStage = Join-Path $unityCache ('.blue-prince-jp-' + [Guid]::NewGuid().ToString('N') + '.tmp')
                [IO.File]::Copy($UnityBaseZip, $unityCacheStage)
                [IO.File]::Move($unityCacheStage, $unityDest)
                $added.Add($unityDest)
            } else {
                $prior = Get-Item -LiteralPath $unityDest -Force
                if ($prior.PSIsContainer -or ($prior.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    throw "既存のUnity補助ファイルを通常のファイルとして開けません: $UnityBaseName"
                }
            }
        }
        [IO.Directory]::CreateDirectory($plugins) | Out-Null
        Write-Host '日本語ローカライズファイルをコピーしています。完了表示が出るまでお待ちください。'
        Copy-Item -LiteralPath $source -Destination $stage -Recurse
        if (Test-Path -LiteralPath $dest) {
            $backups = Join-Path $target 'BluePrinceJP-backups'
            Assert-PlainFolder $backups
            [IO.Directory]::CreateDirectory($backups) | Out-Null
            $backup = Join-Path $backups ((Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0,8))
            [IO.Directory]::Move($dest, $backup)
        }
        Write-Host '日本語ローカライズファイルの配置を確定しています…'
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
        foreach ($path in @($scratch, $stage, $unityCacheStage)) {
            if ($path -and (Test-Path -LiteralPath $path)) { Remove-Item -LiteralPath $path -Recurse -Force }
        }
        if ($createdUnityCache -and (Test-Path -LiteralPath $unityCache) -and
            !(Get-ChildItem -LiteralPath $unityCache -Force | Select-Object -First 1)) {
            Remove-Item -LiteralPath $unityCache -Force
        }
    }
    if ($backup) { Write-Host "これまでのMODの退避先: $backup" }
    Write-Host 'インストールが完了しました。Steamから『Blue Prince』を起動してください。'
    Write-Host 'タイトル画面のLANGUAGEを押して言語を日本語に切り替えてください。'
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
