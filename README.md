# 微星阅读（WeixingReader）

微信读书风格的 iOS 本地阅读器，针对 **iPhone 12 Pro Max（iOS 14.2.1）** 构建与验证。

> 本项目为个人学习用途的界面与交互复刻，不包含微信读书的登录、付费书城、云同步、评论等依赖官方服务器的功能，也不使用其商标与美术资源。

## 功能

- **书架**：最近阅读卡片、三列书封宫格、阅读进度、长按移除
- **发现**：搜索入口、推荐轮播、为你推荐、8 个分类、热门榜单、新书上架
- **榜单**：飙升榜 / 新书榜 / 好评榜 / 热读榜 / 总榜
- **我的**：阅读时长/天数/读完书籍统计、我的笔记、我的书签、阅读记录、导入书籍
- **书籍详情**：书封、作者、分类、字数、预计阅读时长、简介、开始/继续阅读、加入书架
- **搜索**：按书名 / 作者 / 分类 / 简介实时检索
- **阅读器**
  - CoreText 分页排版：中文首行缩进、两端对齐、分页不丢字
  - 仿真翻页 / 左右平移两种模式
  - 点击屏幕左侧 / 右侧翻页，点击中间呼出顶部与底部工具栏
  - 目录 / 书签 / 笔记三栏面板，章节当前定位
  - 阅读进度面板，按百分比跳转
  - 阅读设置：字号 A-/A+、系统/宋体/楷体/圆体、行距、白色/羊皮纸/护眼/夜间四种主题
  - 书签、长按正文划线 / 写想法 / 复制
  - TTS 听书（逐句朗读、自动翻页、暂停/继续）
  - 阅读进度与阅读时长自动记录
- **导入**：UTF-8 编码 TXT 文件（我的 → 导入书籍）
- **内置公版书**：三国演义、西游记、水浒传、红楼梦、呐喊、朝花夕拾、论语、道德经、孙子兵法、唐诗三百首

## 环境

- 目标设备：iPhone（arm64），最低系统 **iOS 14.2**
- 构建：Xcode 16.4（GitHub Actions macOS 运行器）+ XcodeGen
- 产物：未签名 `.ipa`，由 Sideloadly 使用个人 Apple ID 签名后安装

## 构建方式

1. 推送代码到 `main` 分支，或在 GitHub Actions 页面手动触发 `Build Unsigned IPA`。
2. 打开 Actions 运行记录，下载产物 `WeixingReader-unsigned-ipa`。
3. 解压得到 `WeixingReader-1.0.0-unsigned.ipa`。

## 安装

详见 [Docs/安装指南.md](Docs/安装指南.md)。简要步骤：

1. Windows 安装 Apple 官网版 iTunes 和 [Sideloadly](https://sideloadly.io/)。
2. 手机连接电脑并在手机上点「信任」。
3. 把 `.ipa` 拖进 Sideloadly，填写 Apple ID，点 Start。
4. 手机「设置 → 通用 → VPN 与设备管理」中信任开发者证书。
5. 打开「微星阅读」。

免费 Apple ID 签名为 7 天有效期，到期用 Sideloadly 重新签名安装即可。

## 工程结构

```
WeixingReader/
  Info.plist                  # 应用配置（iOS 14.2，Scene，启动色）
  Sources/
    App/                      # AppDelegate / SceneDelegate
    Core/                     # 主题、模型、书架存储、TXT 解析、分页排版、听书
    UI/Main/                  # 四 Tab 主框架
    UI/Shelf/                 # 书架、书封、书籍详情
    UI/Discover/              # 发现、搜索、分类
    UI/Ranking/               # 榜单
    UI/Profile/               # 我的
    UI/Reader/                # 阅读器、阅读面板
  Resources/
    Books/                    # 10 本公版书 + manifest.json + SOURCES.md
    Assets.xcassets/          # AppIcon + 启动色
.github/workflows/build-ipa.yml
project.yml                   # XcodeGen 工程定义
scripts/make_ipa.sh           # 打包未签名 IPA
```

## 说明

- 内置书籍均为公版作品，来源与公版依据见 `WeixingReader/Resources/Books/SOURCES.md`。
- 阅读数据（进度、笔记、书签、时长）保存在 App 本地沙盒，卸载 App 会清除。