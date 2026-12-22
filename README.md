<img src="assets/ibushimaru.png" alt="燻丸のロゴ" width="104" align="right">

# Blue Prince 日本語ローカライズMOD

Windows版『Blue Prince』向けの非公式日本語ローカライズMODです。
2026年12月18日現在において、開発会社であるDogubombおよびパブリッシャーであるRaw Furyとは一切関係のないMODとなります。


WindowsとSteam Deckは共通のZIPです。PC Game Pass版は、ユーザーの方から動作確認のご報告をいただいています。

## インストール（Windows）

1. [Releases](https://github.com/ibushimaru/blue-prince-jp-localization/releases) の **BluePrince-JP-`バージョン`-Windows-SteamDeck.zip** をダウンロードして展開をおこなってください。
2. ゲームを終了し、展開したフォルダの `Install.cmd` をダブルクリックします。Steam版およびXbox アプリ版を自動で探します。
3. ゲームを起動します。最初は英語で表示されるので、タイトル画面の **QUIT** の下にある **LANGUAGE** を押すと日本語に切り替わります。以降は最後に使った言語で起動します。プレイ中はESC→ゲーム設定→言語切替から切り替えられます。

   [![通常のタイトル画面で、QUIT GAMEの下にあるLANGUAGEを赤枠と矢印で示した画像](assets/title-language.png)](https://raw.githubusercontent.com/ibushimaru/blue-prince-jp-localization/main/assets/title-language.png)

自動で見つからない場合は、Steamの「管理 → ローカルファイルを閲覧」で開くフォルダか、Xbox アプリ版の `Content` フォルダを指定してください。

初回起動時はBepInExの準備に時間がかかることがあります。

## Steam Deck での導入・更新（SteamOS ＋ Proton）

Steam Deckでは、デスクトップモードで下記の手順を実行してください。Windows用の Install.cmd は使いません。

1. デスクトップモードでゲームを終了し、Windowsと共通のZIPをゲームの外にすべて展開します。
2. `SteamDeck.sh` のプロパティで実行を許可して起動し、「インストール・更新」を選択します。開けないときは展開先でターミナルを開き、`sh ./SteamDeck.sh --terminal` を実行してください。Python 3を使用します。
3. 内蔵ストレージやmicroSDの導入先を確認します。見つからない場合はSteamの「管理 → ローカルファイルを閲覧」で開くフォルダを指定します。
4. 完了後に表示される次の1行をコピーし、Steamの「Blue Prince → プロパティ → 一般 → 起動オプション」に貼り付けます。既存の指定は消さず、`%command%` は一つだけにしてください。設定済みなら再入力は不要です。

   ```text
   WINEDLLOVERRIDES="winhttp.dll=n,b" %command%
   ```

5. Steamから起動し、タイトル画面の **LANGUAGE** で日本語を選びます。

`SteamDeck.sh` の「ログの場所を確認」で `BepInEx/LogOutput.log` を探せます。取り外すにはゲームを終了して「BepInEx・全MODを取り外す」を選び、追加した起動オプションを元に戻します。他のMODと設定も退避先に移ります。

## アンインストール（Windows）

ゲームを終了し、展開したフォルダの `Uninstall.cmd` をダブルクリックします。ゲームフォルダと退避先を確認して「はい」を押してください。

**以前から入っていたBepInExと、その配下の他のMODもすべて外れます。** 設定や旧版のバックアップも含め、確認画面に表示された退避先の `BluePrince-Mods-日時-識別子` に移動します。退避先に必要なものがないことを確認してから、不要な場合は削除してください。

他のMODを残す場合は `Uninstall.cmd` を使わず、ゲームを終了してから `BepInEx/plugins/BluePrinceI18n` だけをゲームフォルダの外へ移してください。

## 本MODには以下が含まれております。

- ゲーム内テキストの日本語データ（英語原文 約15万ワード／日本語訳 約34万字）
- 500枚を超える部屋々々の間取り図差し替え画像（向き・状態違いを含む）

  [![居間・寝室・中庭の間取り図。左が英語版、右が日本語版](assets/floorplans-en-ja.png)](https://raw.githubusercontent.com/ibushimaru/blue-prince-jp-localization/main/assets/floorplans-en-ja.png)

- 動画への日本語字幕

  [![冒頭の遺言の場面に表示される字幕「46番目の部屋を見つけること」](assets/intro-subtitles.jpg)](https://raw.githubusercontent.com/ibushimaru/blue-prince-jp-localization/main/assets/intro-subtitles.jpg)

- 謎ときの日本語への**ローカライズ**

  [![『新たな手がかり』日本語版の見開き](assets/a-new-clue.png)](https://raw.githubusercontent.com/ibushimaru/blue-prince-jp-localization/main/assets/a-new-clue.png)

- その他もろもろ
