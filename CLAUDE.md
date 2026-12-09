# auto_resign（自動續簽）

通用規則見上層 `~/Developer/CLAUDE.md`（開發迴圈、何時發問、git 規則）。這份只記這個 app 自己的事。
接手工作先讀 `HANDOFF.md`（現在做到哪、下一步；新對話用 `/pickup auto_resign`）。進度只寫在 HANDOFF.md，這份只放穩定的決定。

## 目標

satori 用免費 Apple ID 裝到 iPhone/iPad 的 app，簽名 7 天就過期。這個 **macOS 選單列常駐 app**：
登入 Mac 就在背景跑，iPhone/iPad 一插上 USB 就自動把快到期的 app 重新簽名並重裝，完成跳通知。
只有自己用，只在 Mac 上跑。

## 功能清單

- [x] 選單列圖示（無 Dock 圖示）、登入時自動啟動
- [x] 偵測 iPhone/iPad USB 插上 → 自動續簽快到期的 app（只續簽裝置上已經有的；新 app 要手動加入/安裝）
- [x] App 庫：加入 `~/Developer/apps` 裡自己的 app（`flutter build ios --release --no-codesign`）
- [x] App 庫：加入外部 `.ipa`（bundle ID 改成 `<原本的 ID>.<TEAMID>`、entitlement 只留描述檔給的）
- [x] 手動「立即續簽」、每個 app 剩幾天、失敗原因、log（`~/Library/Application Support/auto_resign/log.txt`）

## 技術決定

- 平台：只有 macOS（Flutter），沒有 iOS target
- **App Sandbox 關閉**：要跑 xcrun / xcodebuild / codesign、讀 `~/Library/Developer`。自用不上架
- **不碰 Apple ID 密碼**：借 Xcode 已登入的帳號。拿描述檔 = 對 `stub/` 專案跑
  `xcodebuild -allowProvisioningUpdates -allowProvisioningDeviceRegistration PRODUCT_BUNDLE_IDENTIFIER=<id> DEVELOPMENT_TEAM=<team>`
- 簽名：`codesign`（先簽 Frameworks，再用描述檔的 Entitlements 簽主 app）；安裝：`xcrun devicectl device install app`
- 原生功能（選單列、USB 偵測、登入啟動、通知、選檔）寫在 `macos/Runner/*.swift`，用 MethodChannel/EventChannel，不加 pub 套件
- 新增 Swift 檔要加進 Xcode 專案：用 CocoaPods 附的 `xcodeproj` ruby gem（見 git log 第 2 個 commit 的做法）
- 外部 .ipa 的新 bundle ID 用 `<原本>.<TEAMID>`（像 AltStore，避免跟別人的 App ID 撞名）
- 正式版裝在 `/Applications/auto_resign.app`（ad-hoc 簽名）。從 /Applications 第一次啟動會自動開「登入時啟動」，之後尊重使用者的開關
- 工作一次只跑一件（`AppController._enqueue`），USB、選單列、視窗同時觸發也不會重疊
- 所有外部指令都經過 `ProcessRunner`（測試時換成 fake）
- 資料：`~/Library/Application Support/auto_resign/`（`library.json` + 每個 app 存一份 `.app`）
- **公開 repo**：github.com/Bobcorn1026/auto_resign（`origin`，只推 `main`）。這個 repo 的 `user.email` 是 GitHub noreply；
  測試 fixture 只放假的團隊 ID／UDID（真的值、Gmail 不要進 commit）

## 已知的坑（2026-11 spike：`playground/resign_spike/NOTES.md`）

- 本機描述檔還有效時，xcodebuild **會沿用舊的**（不會延長）。要先把該 App ID 的舊描述檔從
  `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` 移走，Xcode 才會拿一份全新 7 天的
- `devicectl list devices --json-output` 的 `hardwareProperties` 等欄位已 deprecated，用 `properties.*`
- Xcode 27 的 CoreDevice 通道要有指令才建立：插著的手機常是 `connection.state: disconnected` + `transportType: wired`，
  這也算接著（任何 `devicectl device … --device` 指令都會把通道叫起來）；拔掉的是 `unavailable`、沒有 transportType
- 免費帳號：每台裝置最多 3 個自簽 app；每 7 天最多新建 10 個 App ID（同一個 bundle ID 續簽不耗）
- Flutter iOS **debug** build 不能從主畫面直接開，自己的 app 一律用 `flutter build ios --release`
- App Store 下載的加密 .ipa（`cryptid 1`）不能重簽
- IOKit 比對 USB 裝置時，`idVendor` 單獨一個不是合法的 USB matching 組合（會什麼都比不到），要放在 `IOPropertyMatch` 裡
- xcodebuild 回 `No Accounts`，但 Xcode 視窗顯示已登入、手動 build 也成功：Xcode 在鑰匙圈的帳號憑證不見了
  （系統 log：`missing Xcode-Username`）。開著的 Xcode 用記憶體裡的登入所以看起來正常，新開的 xcodebuild 都讀不到。
  解法：⌘Q 結束 Xcode 再開，到 Accounts 重新登入（或移除再加入帳號）。
  查法：`/usr/bin/log show --last 1d --predicate 'process == "xcodebuild"' | grep DVTDeveloperAccountManager`（zsh 的 `log` 是內建指令，要用絕對路徑）
- 從 Finder 開的 app 拿不到 shell 的 PATH：`SystemProcessRunner` 自己補 `/opt/homebrew/bin`，flutter 用 `zsh -lc 'command -v flutter'` 找

## 常用指令

```bash
~/Developer/tools/flutter_check.sh          # format + analyze + test，只印錯誤
flutter build macos --debug                 # → build/macos/Build/Products/Debug/auto_resign.app
open build/macos/Build/Products/Debug/auto_resign.app
# 更新已安裝的正式版（/Applications/auto_resign.app，登入項目指向它）
flutter build macos --release && pkill -x auto_resign; rm -rf /Applications/auto_resign.app && ditto build/macos/Build/Products/Release/auto_resign.app /Applications/auto_resign.app && open /Applications/auto_resign.app
# 對真的 iPhone 跑外部 .ipa 全流程（會用掉 1 個 App ID，跑完記得從手機刪掉）
flutter test integration_test/ipa_e2e_test.dart --dart-define=IPA=<path.ipa> --dart-define=UDID=<udid>
```
