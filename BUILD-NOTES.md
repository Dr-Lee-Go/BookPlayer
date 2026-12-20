# 构建说明（未签名 IPA）

本分支在 `BookPlayer` 原工程之上加了两样东西，其余源码未改：

- `TranscriptKit/`：原文对齐文稿的纯逻辑 SwiftPM 包（不参与 App 构建，单独跑测试）；
- `.github/workflows/unsigned-ipa.yml`：用 GitHub Actions 的 macOS 机器编出未签名 IPA。

## 前提

- 工程里 `IPHONEOS_DEPLOYMENT_TARGET = 26.0`，所以必须用带 iOS 26 SDK 的镜像，工作流固定 `runs-on: macos-26`；
- `BuildConfiguration/Release.xcconfig` 里 `DEVELOPMENT_TEAM` 等为空、`BP_BUNDLE_IDENTIFIER = com.replace.me`，构建时不签名（`CODE_SIGNING_ALLOWED=NO`），所以能出包但不能直接安装。

## 出包

推送 `feature/transcript` 分支，或在 Actions 页面手动运行 **Unsigned IPA**：

- 产物：Actions → 该次运行 → Artifacts → `BookPlayer-unsigned-ipa`；
- 包内结构：`Payload/BookPlayer.app`，无 `_CodeSignature`，无 `embedded.mobileprovision`；
- 安装：下载后用 Sideloadly / AltStore / 全能签 用自己的证书签名，免费证书 7 天过期，重签不用重新编译。

## 已知坑

- macOS runner 在免费额度下排队很久，15 分钟内没被分配会以 `The job was not acquired by Runner of type hosted` 失败，重跑即可；
- iCloud / Sign in with Apple / CarPlay / Siri 这些 entitlement 在免费证书下签不上，真机装完这些功能会失效或直接闪退，需要按需裁掉。
