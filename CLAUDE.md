# auto_resign（自動續簽）

通用規則見上層 `~/Developer/CLAUDE.md`（開發迴圈、何時發問、git 規則）。這份只記這個 app 自己的事。
接手工作先讀 `HANDOFF.md`（現在做到哪、下一步；新對話用 `/pickup auto_resign`）。進度只寫在 HANDOFF.md，這份只放穩定的決定。

## 目標

satori 用免費 Apple ID 裝到 iPhone/iPad 的 app，簽名 7 天就過期。這個 **macOS 選單列常駐 app**：
登入 Mac 就在背景跑，iPhone/iPad 一插上 USB 就自動把快到期的 app 重新簽名並重裝，完成跳通知。
只有自己用，只在 Mac 上跑。

## 功能清單

- [ ] 選單列圖示（無 Dock 圖示）、登入時自動啟動
- [ ] 偵測 iPhone/iPad USB 插上 → 自動續簽快到期的 app
- [ ] App 庫：加入 `~/Developer/apps` 裡自己的 app（從原始碼 build）
- [ ] App 庫：加入外部 `.ipa`（自動換成 `com.satori.sideload.<slug>`、拿掉不支援的 entitlement）
- [ ] 手動「立即續簽」、每個 app 剩幾天、失敗原因、log

## 技術決定

- 平台：只有 macOS（Flutter），沒有 iOS target
- **App Sandbox 關閉**：要跑 xcrun / xcodebuild / codesign、讀 `~/Library/Developer`。自用不上架
- **不碰 Apple ID 密碼**：借 Xcode 已登入的帳號。拿描述檔 = 對 `stub/` 專案跑
  `xcodebuild -allowProvisioningUpdates -allowProvisioningDeviceRegistration PRODUCT_BUNDLE_IDENTIFIER=<id> DEVELOPMENT_TEAM=<team>`
- 簽名：`codesign`（先簽 Frameworks，再用描述檔的 Entitlements 簽主 app）；安裝：`xcrun devicectl device install app`
- 原生功能（選單列、USB 偵測、登入啟動、通知、選檔）寫在 `macos/Runner/*.swift`，用 MethodChannel/EventChannel，不加 pub 套件
- 所有外部指令都經過 `ProcessRunner`（測試時換成 fake）
- 資料：`~/Library/Application Support/auto_resign/`（`library.json` + 每個 app 存一份 `.app`）

## 已知的坑（2026-11 spike：`playground/resign_spike/NOTES.md`）

- 本機描述檔還有效時，xcodebuild **會沿用舊的**（不會延長）。要先把該 App ID 的舊描述檔從
  `~/Library/Developer/Xcode/UserData/Provisioning Profiles/` 移走，Xcode 才會拿一份全新 7 天的
- `devicectl list devices --json-output` 的 `hardwareProperties` 等欄位已 deprecated，用 `properties.*`
- 免費帳號：每台裝置最多 3 個自簽 app；每 7 天最多新建 10 個 App ID（同一個 bundle ID 續簽不耗）
- Flutter iOS **debug** build 不能從主畫面直接開，自己的 app 一律用 `flutter build ios --release`
- App Store 下載的加密 .ipa（`cryptid 1`）不能重簽

## 常用指令

```bash
~/Developer/tools/flutter_check.sh          # format + analyze + test，只印錯誤
flutter build macos --debug                 # → build/macos/Build/Products/Debug/auto_resign.app
open build/macos/Build/Products/Debug/auto_resign.app
```
