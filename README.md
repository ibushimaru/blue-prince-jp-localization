<img src="assets/ibushimaru.png" alt="燻丸のロゴ" width="104" align="right">

# Blue Prince 日本語ローカライズMOD

Windows版（Steam）向けの非公式日本語ローカライズMODです。Blue Prince 本体は別途必要です。

## インストール

1. [Releases](https://github.com/ibushimaru/blue-prince-jp-release/releases) の **BluePrince-JP-`バージョン`-Windows.zip** をダウンロードして、ゲームフォルダとは別の場所にすべて展開します。「Source code」ではなく、配布用のZIPを選んでください。
2. ゲームを終了し、展開したフォルダの `Install.cmd` をダブルクリックします。Steamのゲームフォルダが見つかれば、そのままインストールします。見つからない場合や複数ある場合のみフォルダを選びます。Steamの「管理 → ローカルファイルを閲覧」で場所を確認できます。
3. Steamからゲームを起動します。最初は英語で表示されます。タイトル画面の **QUIT** の下にある **LANGUAGE** を押すと日本語に切り替わります。以降は最後に使った言語で起動します。プレイ中は設定から切り替えられます。

BepInEx 6.0.0-be.755（Unity IL2CPP・Windows x64）の[公式配布版](https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip)を `vendor/BepInEx.zip` に同梱しています。未導入なら同梱版を使い、既に導入済みならそのまま使います。インストーラーはインターネットに接続しません。初回起動時はBepInExの準備に時間がかかることがあります。フォントの別途インストールは不要です。

手動で入れる場合は、`vendor/BepInEx.zip` をゲームフォルダに展開し、このMODの `BepInEx` フォルダを同じ場所にコピーします。更新時はゲームを終了し、旧 `BluePrinceI18n` フォルダをゲームフォルダの外へ移してからコピーしてください。BepInExのライセンスと対応ソースは `vendor/` にあります。

## アンインストール

ゲームを終了し、`BepInEx/plugins/BluePrinceI18n` をゲームフォルダの外へ移してください。他のMODが BepInEx を使っている場合は、BepInEx 自体は残してください。
