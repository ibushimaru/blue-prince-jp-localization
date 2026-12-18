<img src="assets/ibushimaru.png" alt="燻丸のロゴ" width="104" align="right">

# Blue Prince 日本語ローカライズMOD

Windows版『Blue Prince』向けの非公式日本語ローカライズMODです。
2026年12月18日現在において、開発会社であるDogubombおよびパブリッシャーであるRaw Furyとは一切関係のないMODとなります。

Steam版に対応しています。**Xbox アプリ版（PC Game Passを含む）は実機未検証です。** PCにインストールしたゲームが対象です。Xbox本体やクラウドプレイでは使えません。

## インストール

1. [Releases](https://github.com/ibushimaru/blue-prince-jp-release/releases) の **BluePrince-JP-`バージョン`-Windows.zip** をダウンロードして展開をおこなってください。
2. ゲームを終了し、展開したフォルダの `Install.cmd` をダブルクリックします。Steam版とXbox アプリ版を自動で探します。複数見つかった場合は、使いたい方を選択してください。
3. SteamまたはXbox アプリからゲームを起動します。最初は英語で表示されます。タイトル画面の **QUIT** の下にある **LANGUAGE** を押すと日本語に切り替わります。以降は最後に使った言語で起動します。プレイ中はESC→ゲーム設定→言語切替から切り替えられます。

自動で見つからない場合は、Steamの「管理 → ローカルファイルを閲覧」で開くフォルダか、Xbox アプリ版の `Content` フォルダを指定してください。保護された `WindowsApps` 内には導入できません。

新規導入時は、同梱のBepInExからSteam版には [#755](https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip)、Xbox アプリ版には [#788](https://builds.bepinex.dev/projects/bepinex_be/788/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.788%2B5b766a3.zip) を自動で選びます。導入済みのBepInExはそのまま使います。初回起動時はBepInExの準備に時間がかかることがあります。

## アンインストール

ゲームを終了し、展開したフォルダの `Uninstall.cmd` をダブルクリックします。ゲームフォルダと退避先を確認して「はい」を押してください。

**以前から入っていたBepInExと、その配下の他のMODもすべて外れます。** 設定や旧版のバックアップも含め、確認画面に表示された退避先の `BluePrince-Mods-日時-識別子` に移動します。退避先に必要なものがないことを確認してから、不要な場合は削除してください。

他のMODを残す場合は `Uninstall.cmd` を使わず、ゲームを終了してから `BepInEx/plugins/BluePrinceI18n` だけをゲームフォルダの外へ移してください。
