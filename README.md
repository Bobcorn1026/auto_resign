# 自動續簽（auto_resign）

> A macOS menu bar app (Flutter) that keeps sideloaded iOS apps alive. Apps signed with a free Apple ID expire after 7 days; plug your iPhone or iPad into the Mac and auto_resign fetches fresh provisioning profiles through the Apple ID already signed in to Xcode, re-signs the apps that are about to expire, and reinstalls them — no password handling, no third-party servers. This is a pure vibe-coding project: all of the code was written by Claude Code from the author's requests.

> 🤖 **純 vibe coding 專案**：程式碼全部是透過與 AI（[Claude Code](https://claude.com/claude-code)）對話產生的，作者沒有手寫程式；作者負責提需求、做產品決定、在自己的裝置上實際使用並回報問題。想照自己的需求改，見〈[用你自己的 AI agent 修改](#用你自己的-ai-agent-修改)〉。

用免費 Apple ID 裝到 iPhone／iPad 上的 app，簽名 **7 天就過期**，過期後點了就閃退，只能每週打開 Xcode 重裝一次。
自動續簽是一個**常駐在 Mac 選單列**的小工具：登入 Mac 就在背景待命，iPhone／iPad 一插上 USB，就自動把快到期的 app 重新簽名、重新安裝，做完跳通知。

可以續簽兩種 app：

- **自己用 Flutter 寫的 app**：直接從原始碼建置（`flutter build ios --release`）
- **外部的 `.ipa` 檔**：重新簽成自己的（類似 AltStore／Sideloadly 的做法）

<p align="center">
  <img src="docs/screenshots/main.png" width="560" alt="自動續簽主視窗：裝置、App 清單（各裝置剩幾天到期）、設定與紀錄">
</p>

> 這是自用的個人專案，只在作者自己的 Mac 上測過，沒有簽署公證、也沒有上架。

## 解決了哪些麻煩

| 痛點 | 怎麼解決 |
|---|---|
| 免費帳號裝的 app 7 天就過期，常常要用的時候才發現打不開 | 平常充電插上 Mac 就自動續簽，不用記日期；視窗裡每台裝置剩幾天一目了然 |
| 每週要打開 Xcode、選裝置、一個一個按 Run 重裝 | 選單列常駐、全自動，一次處理所有快到期的 app，做完跳通知 |
| 常見的側載工具（AltStore、Sideloadly）要你把 Apple ID 帳號密碼交給它 | 完全借用 Xcode 已登入的帳號，本身不碰也不存密碼 |
| 改完自己的 Flutter app，想更新到手機要 build、開 Xcode、簽名、安裝好幾步 | 「從原始碼重新建置並安裝」一鍵完成，覆蓋安裝、app 資料保留 |
| 續簽失敗時 xcodebuild 吐出幾百行錯誤，看不出問題在哪 | 常見錯誤翻成看得懂的原因與解法（例如「No Accounts」要重登 Xcode），完整 log 另外保存 |
| 外部 `.ipa` 的 bundle ID 跟別人註冊過的撞名、裝不上去 | 自動改成 `<原本的 ID>.<你的 Team ID>`，擴充功能一起改好 |

## 功能

- **選單列常駐**：沒有 Dock 圖示；選單有「打開自動續簽」「立即續簽全部」「結束」，處理中圖示會變
- **登入 Mac 時自動啟動**（可關）
- **插上就續簽**：偵測 iPhone／iPad 接上 USB，只續簽「裝置上已經有、而且剩幾天內就到期」的 app（門檻天數可調，預設 2 天）
- **App 庫**
  - 加入 `~/Developer/apps` 裡有 iOS target 的 Flutter 專案：建置、簽名、安裝到接著的裝置
  - 加入外部 `.ipa`：可選擇保留擴充功能（小工具、分享選單…，每個擴充功能多用一個 App ID）
  - 每個 app 在每台裝置上剩幾天、幾點到期、上次成功或失敗的原因
  - 自己的 app 可以「從原始碼重新建置並安裝」：改完程式後一鍵更新到手機，資料保留
- **手動操作**：「立即續簽全部」、對單一裝置「簽名並安裝」
- **通知與紀錄**：完成／失敗都跳 macOS 通知；視窗內可看紀錄，完整 log 在 `~/Library/Application Support/auto_resign/log.txt`

## 運作方式

```
插上 USB ──▶ IOKit 偵測到 Apple 裝置
          ──▶ xcrun devicectl 找到裝置、列出已安裝的 app
          ──▶ 挑出 App 庫裡「裝置上有、快到期」的
          ──▶ 對每個 app：
                1. 取得新描述檔：對內附的空白 Xcode 專案（assets/stub/）執行
                   xcodebuild -allowProvisioningUpdates -allowProvisioningDeviceRegistration
                   PRODUCT_BUNDLE_IDENTIFIER=<id> DEVELOPMENT_TEAM=<team>
                   → Xcode 用它已登入的 Apple ID 向 Apple 要一份新的 7 天描述檔
                2. 簽名：codesign 先簽 Frameworks／擴充功能，再用描述檔的 entitlements 簽主程式
                3. 安裝：xcrun devicectl device install app
          ──▶ 更新到期時間、發通知
```

幾個設計重點：

- **不碰 Apple ID 密碼**：完全借用 Xcode 已經登入的帳號（Xcode → Settings → Accounts）。app 本身不存任何帳號資訊
- **工作一次只跑一件**：USB、選單列、視窗同時觸發也會排隊，不會互相打架
- **外部 `.ipa` 的 bundle ID** 會改成 `<原本的 ID>.<你的 Team ID>`，避免跟別人已註冊的 App ID 撞名；entitlements 只保留描述檔允許的部分
- **不加任何 pub 套件**：選單列、USB 偵測、登入啟動、通知、選檔都是 `macos/Runner/*.swift` 原生程式，透過 MethodChannel／EventChannel 跟 Dart 溝通
- 所有外部指令（xcodebuild、codesign、devicectl、security、flutter）都經過同一個 `ProcessRunner`，測試時換成假的

## 需求

- macOS 13 以上、Xcode（已用 Xcode 27 測試），並且在 **Xcode → Settings → Accounts 登入 Apple ID**（免費帳號即可）
- 鑰匙圈裡要有該帳號的 **Apple Development** 簽名憑證（在 Xcode 用那個帳號 build 過一次任何專案就會產生）
- iPhone／iPad 要先跟這台 Mac 配對過（第一次接上時在手機按「信任」），並開啟**開發者模式**
- 要從原始碼建置自己的 app 時：Flutter（3.47 以上）

## 建置與安裝

```bash
flutter pub get
flutter build macos --release
# 裝到 /Applications（登入項目會指向這裡）
ditto build/macos/Build/Products/Release/auto_resign.app /Applications/auto_resign.app
open /Applications/auto_resign.app
```

從 `/Applications` 第一次啟動時會自動打開「登入 Mac 時自動啟動」，之後尊重你在視窗裡的設定。
更新版本：先在選單列按「結束」（或 `pkill -x auto_resign`），再重新 `ditto` 一次。

App 是 ad-hoc 簽名、**關閉 App Sandbox**（它需要執行 xcodebuild／codesign、讀 `~/Library/Developer`），所以只適合自己建置自己用。

## 使用方式

1. 打開 Xcode 確認 Accounts 裡已登入 Apple ID
2. 點選單列的圖示 →「打開自動續簽」→「加入 app」
   - 自己的 Flutter 專案：清單會列出 `~/Developer/apps` 底下有 iOS 版的專案，點一下就會建置並裝到接著的裝置
   - 外部 `.ipa`：按「選擇 .ipa 檔…」
3. 之後就不用管它：每次把 iPhone／iPad 插上 Mac，快到期的 app 會自動續簽，完成後跳通知

## 免費 Apple ID 的限制

這些是 Apple 對免費帳號的限制，自動續簽沒辦法繞過：

| 限制 | 說明 |
|---|---|
| 簽名 7 天到期 | 所以才需要這個工具；7 天內至少要插上一次 |
| 每台裝置最多 3 個自簽 app | 超過會安裝失敗 |
| 每 7 天最多新建 10 個 App ID | 同一個 bundle ID 續簽不會再用掉；外部 `.ipa` 的每個擴充功能各算一個 |
| App Store 下載的加密 `.ipa` 不能重簽 | `cryptid 1` 的檔案要先解密，本工具不處理 |
| Flutter debug build 不能從主畫面打開 | 自己的 app 一律用 `--release` 建置 |

## 疑難排解

- **xcodebuild 說「No Accounts」，但 Xcode 視窗看起來有登入**：Xcode 存在鑰匙圈的帳號憑證不見了，開著的 Xcode 用的是記憶體裡的登入，所以看起來正常。⌘Q 完全結束 Xcode 再打開，到 Accounts 重新登入（或移除後再加入帳號）
- **續簽了但到期日沒有延長**：本機還有效的舊描述檔會被 xcodebuild 沿用。自動續簽會先把該 App ID 的舊描述檔從 `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` 移走再要新的
- **插上了卻沒反應**：解鎖手機、按「信任這台電腦」；紀錄裡會寫「Xcode 看不到它」
- **從 Finder 打開時找不到 flutter**：GUI app 拿不到 shell 的 PATH，程式會自己補 `/opt/homebrew/bin` 並用 `zsh -lc 'command -v flutter'` 找

## 專案結構

```
lib/
  main.dart               啟動、組裝各服務
  app_controller.dart     狀態與工作佇列：USB 事件、自動／手動續簽、App 庫
  models/                 裝置、App 庫資料
  screens/                主視窗、「加入 app」對話框
  services/
    device_service.dart   devicectl：列裝置、列已安裝 app、安裝
    profile_service.dart  用 stub 專案向 Apple 取得描述檔
    signer.dart           重新簽名 .app（含 Frameworks、擴充功能）
    importer.dart         從原始碼建置 Flutter 專案、匯入 .ipa
    xcode_account.dart    讀 Xcode 帳號、Team ID、簽名憑證
    library_store.dart    ~/Library/Application Support/auto_resign/ 的讀寫
    process_runner.dart   執行外部指令（測試可替換）
    native_bridge.dart    跟 Swift 原生層溝通
macos/Runner/             選單列、USB 偵測（IOKit）、登入啟動、通知、選檔
assets/stub/              取得描述檔用的空白 Xcode 專案
```

## 測試

```bash
flutter analyze && flutter test
```

單元與 widget 測試用假的 `ProcessRunner` 和 fixture（假的 Team ID、UDID），不需要 Xcode 帳號或裝置。

真機端對端測試（會實際用掉 1 個 App ID，跑完記得從手機刪掉）：

```bash
flutter test integration_test/ipa_e2e_test.dart \
  --dart-define=IPA=<path.ipa> --dart-define=UDID=<device udid>
```

## 用你自己的 AI agent 修改

這個專案本來就是跟 AI agent 對話寫出來的，所以最順的改法也是交給你自己的 agent。以下用 [Claude Code](https://claude.com/claude-code) 示範，Codex CLI、Gemini CLI、Cursor 等工具的流程也差不多。

### 1. 準備環境

1. 安裝 Xcode、Flutter（3.47 以上），跑 `flutter doctor`，確認 Xcode 與 macOS 那幾項是綠勾
2. 照官網說明安裝你的 AI agent（例如 Claude Code），並登入
3. 下載專案、打開 agent：

```bash
git clone https://github.com/Bobcorn1026/auto_resign.git
cd auto_resign
flutter pub get
claude          # 在專案根目錄啟動 Claude Code
```

### 2. 讓 agent 認識這個專案

- 根目錄的 [`CLAUDE.md`](CLAUDE.md) 是**寫給 AI 看的專案說明**：目標、技術決定、已知的坑、常用指令。Claude Code 每次對話都會自動讀它，所以你不用重新解釋專案
- 用其他 agent 時，讓它讀同一份檔案就好：
  - Codex CLI 讀 `AGENTS.md`、Gemini CLI 讀 `GEMINI.md` → `ln -s CLAUDE.md AGENTS.md`（或 `GEMINI.md`）
  - Cursor 等編輯器 → 第一句話說「先讀 CLAUDE.md」
- `CLAUDE.md` 提到的幾個東西只存在作者的電腦上，你那邊沒有是正常的，跟 agent 說「CLAUDE.md 裡提到但不存在的檔案就略過」即可：
  - 上層的 `~/Developer/CLAUDE.md`（作者所有專案共用的規則）
  - `HANDOFF.md`（換對話時的進度交接，不進 git）
  - `~/Developer/tools/flutter_check.sh`（等於 `dart format . && flutter analyze && flutter test`）
  - `playground/resign_spike/NOTES.md`、`~/.claude/plans/` 的計畫檔
- 第一次可以先問它：「讀過 CLAUDE.md 和 lib/，用 10 行跟我說這個 app 怎麼運作」

### 3. 一次修改的流程（作者實際的做法）

1. **用白話說你要什麼、為什麼**：描述痛點和想要的結果就好，不用指定怎麼寫
2. **大功能先規劃**：「先不要改程式，提出做法和要改哪些檔案，等我確認」（Claude Code 可切到 plan mode）。有好幾種做法時，叫它列選項並附推薦
3. **先寫測試**：新功能先寫測試；修 bug 先寫一個會失敗的測試把 bug 重現出來
4. **改完一定跑檢查**：`dart format . && flutter analyze && flutter test`，0 個 error／warning、測試全過才算完成。讓 agent 自己跑指令、自己讀結果，比你複製貼上快
5. **改到畫面就實際跑起來看**：`flutter build macos --debug` 後打開 app，叫 agent 截圖檢查，不要只相信測試
6. **自己用一次**：有問題直接把現象、截圖、紀錄裡的錯誤貼給它
7. **小步 commit**：能跑、測試會過就 commit 一次（例如 `feat: …`、`fix: …`）；改壞了用 git 退回，不要叫它手動拼回去
8. **一個對話做一件事**：做完一件事、或對話太長時開新對話；有新的決定或踩到新的坑，叫它更新進 `CLAUDE.md`，下次的對話就會記得

卡住時：叫它整理「試過什麼、看到什麼、懷疑什麼」再提下一步；同一個方法試了 3 次還不行就換方向。

### 4. 可以直接拿去用的指令範例

```text
App 庫目前只掃 ~/Developer/apps，改成可以在設定裡選一個或多個專案資料夾。

插上手機續簽完成時，通知裡加上「下次最早到期」的日期，點通知直接打開視窗。

加入 Wi-Fi 續簽：裝置透過區域網路被 Xcode 看到時，也照同樣的門檻自動續簽。先規劃，等我確認。

續簽失敗時，視窗裡那個 app 的卡片加一個「看詳細紀錄」按鈕，只顯示這次失敗的相關 log。
```

### 5. 改這個專案之前要知道的

- **專案資料夾寫死在 `lib/main.dart`**（`appsRoot: '$home/Developer/apps'`），你的 Flutter 專案放在別處的話，這是第一個要改的地方
- **所有外部指令都要經過 `ProcessRunner`**：新增指令時，叫 agent 同時在 `test/support/` 的假 runner 補上對應的假輸出，測試才不會真的去呼叫 xcodebuild
- **新增 Swift 檔要加進 Xcode 專案**：叫它用 CocoaPods 附的 `xcodeproj` ruby gem 加，不要手改 `project.pbxproj`
- **原生功能寫在 `macos/Runner/*.swift`、不加 pub 套件**：這是原作者的選擇，你要加套件也可以，但先叫 agent 說明用途和替代方案
- **這是公開 repo 的話**：測試 fixture 只放假的 Team ID／UDID，真的值、email 不要 commit
- **真機端對端測試會用掉免費帳號的 App ID 額度**（每 7 天 10 個），平常用單元測試就好

## 技術棧

Flutter（Dart，只有 macOS target）· Swift（AppKit、IOKit、ServiceManagement、UserNotifications）· Xcode 命令列工具（xcodebuild、codesign、devicectl、security）

## 授權

[MIT License](LICENSE)：可以自由使用、修改、散布（包括商用），只要保留原本的版權與授權聲明。
