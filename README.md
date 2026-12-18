# SubCraft

本地优先的字幕 / 视频字幕工作台，包含 **macOS 版** 与 **Android 版**。

![SubCraft 界面预览](docs/screenshots/macos.png)

## 功能

- 打开本机视频，导入或新建字幕（SRT / VTT）；macOS 版还可直接拖入 / 打开 VP9 / WebM / MKV（自动生成仅预览用的 H.264 代理，原文件不改）
- **语音识别（本地运行，音频不上传）**
  - macOS：WhisperKit（CoreML）。首次使用从 `hf-mirror.com` 下载模型，之后可离线识别
  - Android：whisper.cpp（arm64-v8a）。内置 Base 多语言模型，可选 Small / large-v3-turbo（首次按需下载）
- **可选「识别后翻译」**：接入任意 OpenAI 兼容大模型接口（接口地址 / API Key / 模型名称 / 系统提示词 / 快速模式），字幕逐条翻译：第一行为译文、第二行为原文
- **字幕校对**：单击定位，双击编辑文字与时间；添加 / 删除；时间可填秒数或 `时:分:秒.毫秒`
- **时间轴**：点击 / 拖动定位，视频缩略图轨道 + 字幕轨道
- **字幕样式（macOS）**：预设（电影白 / 暖阳黄 / 演讲底板 / 文艺宋体）、字体、字号、颜色、加粗、半透明底板、底部距离，全片统一
- **导出**：SRT / VTT；macOS 另支持 ASS 与 MP4 压制（需带 libass + libx264 的 FFmpeg）
- 撤销 / 重做；本地编辑体验优先

## 仓库结构

```
macos/     macOS 版：SwiftUI + SwiftPM；WhisperKit 源码内置于 vendor/WhisperKit
android/   Android 版：Kotlin + Jetpack Compose；whisper.cpp 预编译库（whisper-android）
docs/      README 截图
```

## macOS 版

要求：macOS 14+、Apple 芯片、Xcode Command Line Tools。

```bash
cd macos
./build.command          # 生成 macos/SubCraft.app
```

- `Resources/Lake.mp4` 是内置的 20 秒演示短片；`Resources/SubCraft.icns` 是应用图标
- 首次语音识别会从 `hf-mirror.com` 下载 WhisperKit 模型（模型与端点可在界面中配置）；之后可离线使用
- 字幕翻译调用你配置的 OpenAI 兼容接口；只有字幕文本会发送，音频不会上传
- MP4 压片需要本机 FFmpeg（带 libass + libx264，例如 Homebrew 安装）
- 详细使用说明见 `macos/使用说明.txt`

## Android 版

要求：JDK 17+、Android SDK（API 35）；已带 Gradle Wrapper（8.11.1）。

```bash
cd android
./gradlew :app:assembleDebug
# 侧载用 release（使用 debug 签名）：
./gradlew :app:assembleRelease
```

- **仓库不包含模型文件**：完整 APK 需要把 whisper.cpp 的 `ggml-base-q5_1.bin`（约 57 MB）放到 `app/src/main/assets/models/`；不放也能构建，首次使用时会按 `Speech.kt` 中的地址从 hf-mirror 下载
- 仅支持 arm64-v8a，Android 8.0+
- 详细使用说明见 `android/使用说明.txt`

## 下载

见本仓库 **Releases**（macOS DMG；Android 完整 APK 与 lite APK）。

## 隐私与说明

- 音频识别在设备本地完成，不上传；只有字幕文本会发送到你配置的大模型接口（启用翻译时）
- API Key 等配置只保存在本机（macOS `UserDefaults` / Android 应用私有存储），不随代码提交
- macOS 版为 ad-hoc 签名（未公证），首次打开可能需要在「隐私与安全性」中放行
- 第三方组件：WhisperKit（MIT，见 `macos/vendor/WhisperKit/LICENSE`）、whisper.cpp / whisper-android（MIT）。请使用有权处理的内容
- 暂未添加开源许可证（默认保留所有权利）
