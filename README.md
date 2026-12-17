# TKShift

基于 [Hotd0g](https://github.com/lostfnm/hotd0g)（iOS 15.0–27.3 RC 沙盒逃逸，无需越狱）的 TikTok 地区 / SIM 检测改写工具。
目标是让 TikTok 在这台设备上按目标地区正常打开、正常刷。

## 两条轨道

| 轨道 | 手段 | 改什么 | 前提 |
|---|---|---|---|
| **A 文件层**（`TKShift` App，Hotd0g） | 扫描 TikTok 容器里的 region / SIM / locale 画像缓存 → 快照 → 写回 → 读回校验 → 只读锁 | `region / country / storefront`、`sim/carrier mcc/mnc/iso/carrierName`、`locale / language / timezone`（plist / json / sqlite；mmkv 仅提示） | 只需侧载 TKShift（无 entitlement） |
| **B 运行时层**（`TKShiftHook.dylib`） | Hook `CTCarrier` / `CTTelephonyNetworkInfo` / `NSLocale` / `NSTimeZone` | SIM 返回 `MCC/MNC/ISO/carrier` 或 `hideSim` 隐藏 SIM；locale / language / region / timezone | 越狱 / TrollStore / 解密 IPA 注入重签 |

> Hotd0g 能读写 `/private/var/mobile/{Containers,Media,Library}`（不含 Keychain / TCC），但触达不到 CoreTelephony —— 所以“真·SIM 检测”归轨道 B；轨道 A 不改 IPA、不重签、保留原签名。

## 仓库结构

```
App/                     TKShift（SwiftUI + Hotd0gShim）
  Hotd0g/                Hotd0gShim.h/.m —— 构建时由 scripts/vendor_hotd0g.sh 拉取（GPL-3.0）
  Hotd0gFS.swift         hd_* C 接口封装 + 可达路径读写/只读锁
  KVScanner.swift        plist/json/sqlite/mmkv 扫描（命中键 + 值 + 可 patch 性）
  KeyMatcher.swift       键语义匹配与替换值（simMcc/simMnc/simIso/simCarrier/region/locale/language/timeZone）
  ProfilePatcher.swift   快照 / 写回 / 校验 / 锁 / 回滚
  AppModel.swift         流程状态
  ContentView.swift      UI
tweak/                   TKShiftHook（Theos / Logos）
scripts/                 vendor_hotd0g.sh · package_unsigned_ipa.sh · inject_tweak.sh
.github/workflows/       CI：macOS 构建未签名 IPA（发布到 Releases）+ 构建 tweak dylib
project.yml              XcodeGen 工程定义
```

## 获取 IPA

- 方式一：本仓库 **Releases** 里 `build-*` 标签下的 `TKShift-unsigned.ipa`（每次 push 到 `main` 自动构建）。
- 方式二：**Actions → build → 对应 run → Artifacts** 下载 `TKShift-unsigned-ipa`；tweak 作业额外产出 `TKShiftHook-dylib`（`TKShiftHook.dylib` + filter plist + 配置示例）。
- 本地构建（macOS + Xcode + XcodeGen）：

```bash
bash scripts/vendor_hotd0g.sh
xcodegen generate
xcodebuild -project TKShift.xcodeproj -scheme TKShift -configuration Release \
  -sdk iphoneos -destination 'generic/platform=iOS' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGN_IDENTITY="" build
bash scripts/package_unsigned_ipa.sh
```

### 安装（未签名 IPA 需签名）

- **Sideloadly / AltStore**：打开 `TKShift-unsigned.ipa`，用你的 Apple ID 签名并安装（免费证书 7 天）。
- **TrollStore**：直接把 ipa 分享进 TrollStore 安装（若系统支持）。
- 安装后打开系统「开发者模式」。部署目标 iOS 17.0；Hotd0g 本身覆盖 iOS 15.0–27.3 RC，具体能否连上以设备的 `siriactionsd` 是否放行为准（日志会打印 `reach ... ok=`）。

## 使用（轨道 A）

1. 打开 TKShift → **连接**（成功显示 `VoiceShortcuts.xpc 已连接`）。
2. **定位 TikTok 容器**：默认 bundle id `com.zhiliaoapp.musically`（美区/国际版）；若找不到，改成你设备上 TikTok 的实际 bundle id 再点一次。
3. 选 **Profile**（US/JP/KR/GB/SG/DE/FR/CA/AU，内置 MCC/MNC/ISO/carrier/locale/timezone）。
4. 先 **强制关闭 TikTok** → 点「扫描」→ 在「命中键」里逐键勾选（默认只勾核心业务键，AppsFlyer 归因缓存 / Heimdallr 遥测快照标为“归因/遥测”不默认勾选，可手动勾）→ 点「应用所选 Patch」。每个键会显示 `旧值 → 新值`，只改勾中的键。
5. 可选：点「锁定为只读」防止 TikTok 启动后用真值覆盖（如遇闪退/回退，先「解除只读锁定」并回滚）。
6. 启动 TikTok 验证：不黑屏、For You 出目标区内容、`Settings → Content preferences` 地区一致。
7. 出问题：点「回滚到最近快照」→ 按 sha256 逐文件校验还原（快照在 App 的 `Documents/snapshots/<bundleID>/<时间戳>/`）。

> 想让判定“三轴一致”：**出口 IP 必须与 Profile 同地区**，账号注册地/商店地区尽量一致；不一致时 TikTok 仍可能黑屏或把地区拉回。Profile 的 MCC 与 IP 不一致时优先修 IP，不要同时改 SIM 又留本地 IP。

## 使用（轨道 B：运行时 hook）

配置（可选，不装则默认 US / T-Mobile / 310-260）：

```bash
# 设备上写入 /var/mobile/Library/Preferences/com.tkshift.hook.plist
# 键：carrierName iso mcc mnc region locale language timeZone hideSim(bool)
# hideSim=true 时：serviceSubscriberCellularProviders 返回空字典、subscriberCellularProvider 返回 nil、
#                CTCarrier 各字段返回 nil、无蜂窝制式，模拟“无 SIM”（TikTok 启动期读不到任何 SIM 信息）
```

注入与重签（需要**你自己的**解密版 TikTok.ipa，仓库不提供也不分发）：

```bash
# 1) 注入（产物未重签）
bash scripts/inject_tweak.sh /path/TikTok_decrypted.ipa out/TKShiftHook.dylib out/TikTok_TKShift.ipa

# 2) 重签（TrollStore：ldid 伪签名，保留 bundle id）
unzip -q out/TikTok_TKShift.ipa -d work && cd work
ldid -S Payload/TikTok.app/TikTok
ldid -S Payload/TikTok.app/Frameworks/TKShiftHook.dylib
zip -qry ../TikTok_TKShift_signed.ipa Payload

# 或：开发者证书重签（AltStore/Sideloadly；bundle id 需改，容器不通用，要重新登录）
codesign -f -s "Apple Development: <TEAM>" Payload/TikTok.app/Frameworks/TKShiftHook.dylib
codesign -f -s "Apple Development: <TEAM>" --entitlements ent.plist Payload/TikTok.app
```

Hook 覆盖：

- `CTCarrier`：`carrierName / isoCountryCode / mobileCountryCode / mobileNetworkCode / allowsVOIP`
- `CTTelephonyNetworkInfo`：`serviceSubscriberCellularProviders`（无 SIM/飞行模式下也返回一张伪卡）、`subscriberCellularProvider`、`currentRadioAccessTechnology`、`serviceCurrentRadioAccessTechnology`
- `NSLocale`：`currentLocale / autoupdatingCurrentLocale / preferredLanguages / countryCode / languageCode`
- `NSTimeZone`：`systemTimeZone / localTimeZone`
- `hideSim` 开关：让 TikTok 看到“无 SIM”环境（配合海外 IP 与本地 region 缓存）。注意：这是运行时屏蔽返回值，不是系统级阻止读取；容器 Patch / 沙箱 App 无法拦截别的 App 调 CoreTelephony，不注入时只能物理拔卡。

## 已知边界

- 轨道 A 只能改容器里**已持久化**的画像/缓存。如果某版 TikTok 的 SIM 检测完全走运行时 CoreTelephony、容器里没有任何 SIM 键（扫描结果里只有 region/locale 键），SIM 必须用轨道 B。
- MMKV 文件格式变长且带校验，App 只报告候选键不自动改写；需要时用轨道 B。
- TikTok 的地区最终由服务端（IP + SIM + 账号/商店地区）综合判定；本工具改的是本地输入。
- iOS 更新后 Hotd0g 被修复则轨道 A 失效；轨道 B 不依赖 Hotd0g。
- 仅用于自有设备与合规测试；账号风险（风控/限流）自负。

## License

GPL-3.0-or-later。Hotd0g 部分 © 2026 Simon Münch (lostfnm)，GPL-3.0；详见 `third_party/hotd0g/NOTICE.md`。
