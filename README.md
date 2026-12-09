# 微星阅读（WeixingReader）

微信读书风格的 iOS 本地阅读器，完整复刻核心阅读体验，兼容 **iOS 14.2.1（iPhone 12 Pro Max）**。

- 书架 / 发现 / 榜单 / 我的 四大页面
- 阅读器：仿真翻页、上下滚动、字体字号、行距、羊皮纸/护眼/夜间主题、进度跳转、目录
- 划线笔记、书签、阅读时长统计、TTS 听书
- 内置公版中文经典（三国演义、西游记、水浒传、红楼梦、鲁迅作品、论语、道德经、孙子兵法、唐诗三百首等）
- TXT / EPUB 导入

> 本项目仅为个人学习用途的界面与交互复刻，不包含微信读书的登录、付费书城、云同步等服务端功能，也不使用其商标与美术资源。

## 构建

构建在 GitHub Actions 的 macOS 运行器上完成（Xcode 16.x，`IPHONEOS_DEPLOYMENT_TARGET=14.2`，不签名）：

1. 推送代码到 `main` 分支，或在 Actions 页面手动触发 `Build Unsigned IPA`。
2. 在 Actions 运行产物里下载 `WeixingReader-unsigned-ipa`，得到 `WeixingReader-1.0.0-unsigned.ipa`。

## 安装（Sideloadly）

1. Windows 安装 [Sideloadly](https://sideloadly.io/) 和 iTunes（来自 Apple 官网，不是 Microsoft Store 版）。
2. iPhone 用数据线连接电脑，选择设备。
3. 把 `WeixingReader-1.0.0-unsigned.ipa` 拖入 Sideloadly，填写自己的 Apple ID，点击 Start。
4. 首次安装后，在 iPhone「设置 → 通用 → VPN 与设备管理」中信任开发者证书。
5. 免费 Apple ID 的签名 7 天后过期，到期用 Sideloadly 重新签名安装即可。

详细步骤见 `Docs/安装指南.md`。