# Sonicove

Sonicove 是一款 iOS 第三方音乐播放器，聚合网易云音乐、QQ 音乐与酷狗音乐的歌单同步与播放能力，仅供个人学习研究使用。

## 功能

详见 [FEATURES.md](FEATURES.md)。

## 构建

项目使用 [XcodeGen](https://github.com/yonaskolb/XcodeGen) 生成工程：

```bash
brew install xcodegen
xcodegen generate
open Sonicove.xcodeproj
```

或直接命令行构建无签名 App：

```bash
xcodebuild -project Sonicove.xcodeproj -scheme Sonicove \
  -configuration Release -sdk iphoneos -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" build
```

## 无签名 IPA

推送到 `main` 分支或在 Actions 里手动运行 **Build Unsigned IPA** 工作流，会产出 `Sonicove-unsigned.ipa`（已签名设备需自行用 AltStore / Sideloadly / TrollStore 等工具重签安装）。

## 说明

- 音乐版权归各平台所有，本项目不提供任何音源。
- 仅用于个人学习研究，禁止商业及非法用途。

## 许可

[MIT](LICENSE)
