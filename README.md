<img src="assets/ibushimaru.png" alt="燻丸のロゴ" width="104" align="right">

# Blue Prince 日本語ローカライズMOD

Windows版『Blue Prince』向けの非公式日本語ローカライズMODです。
2026年12月18日現在において、開発会社であるDogubombおよびパブリッシャーであるRaw Furyとは一切関係のないMODとなります。


## インストール

1. [Releases](https://github.com/ibushimaru/blue-prince-jp-release/releases) の **BluePrince-JP-`バージョン`-Windows.zip** をダウンロードして展開をおこなってください。
2. ゲームを終了し、展開したフォルダの `Install.cmd` をダブルクリックします。Steam版およびXbox アプリ版を自動で探します。
3. ゲームを起動します。最初は英語で表示されるので、タイトル画面の **QUIT** の下にある **LANGUAGE** を押すと日本語に切り替わります。以降は最後に使った言語で起動します。プレイ中はESC→ゲーム設定→言語切替から切り替えられます。

   ![通常のタイトル画面で、QUIT GAMEの下にあるLANGUAGEを赤枠と矢印で示した画像](assets/title-language.png)

自動で見つからない場合は、Steamの「管理 → ローカルファイルを閲覧」で開くフォルダか、Xbox アプリ版の `Content` フォルダを指定してください。保護された `WindowsApps` 内には導入できません。

新規導入時は、同梱のBepInExからSteam版には [#755](https://builds.bepinex.dev/projects/bepinex_be/755/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.755%2B3fab71a.zip)、Xbox アプリ版には [#788](https://builds.bepinex.dev/projects/bepinex_be/788/BepInEx-Unity.IL2CPP-win-x64-6.0.0-be.788%2B5b766a3.zip) を自動で選びます。導入済みのBepInExはそのまま使います。初回起動時はBepInExの準備に時間がかかることがあります。

## アンインストール

ゲームを終了し、展開したフォルダの `Uninstall.cmd` をダブルクリックします。ゲームフォルダと退避先を確認して「はい」を押してください。

**以前から入っていたBepInExと、その配下の他のMODもすべて外れます。** 設定や旧版のバックアップも含め、確認画面に表示された退避先の `BluePrince-Mods-日時-識別子` に移動します。退避先に必要なものがないことを確認してから、不要な場合は削除してください。

他のMODを残す場合は `Uninstall.cmd` を使わず、ゲームを終了してから `BepInEx/plugins/BluePrinceI18n` だけをゲームフォルダの外へ移してください。

## 本MODには以下が含まれております。

- ゲーム内テキストの日本語データ（英語原文 約15万ワード／日本語訳 約34万字）
- 各部屋の間取り図の差し替え画像 587枚（向き・状態違いを含む）

  ![居間・寝室・中庭の間取り図。左が英語版、右が日本語版](assets/floorplans-en-ja.jpg)

- 動画への日本語字幕

  ![冒頭の遺言の場面に表示される字幕「46番目の部屋を見つけること」](assets/intro-subtitles.jpg)

- その他もろもろ
