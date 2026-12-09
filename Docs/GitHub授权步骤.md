# 如何给构建授权（3 步，约 3 分钟）

> 为什么要做这一步：iOS 的 `.ipa` 必须在 macOS 上编译。你的电脑是 Windows，所以我们要借 GitHub 免费提供的 macOS 电脑来构建。下面就是给这次构建开一个「7 天有效的临时钥匙」。

## 第 0 步：确认你有 GitHub 账号

- **有账号** → 直接看第 1 步。
- **没有账号** → 打开 https://github.com/signup 注册（邮箱、密码、用户名、验证码）。注册完成后回复我「注册好了」，我再继续。

## 第 1 步：生成 token（临时钥匙）

1. 登录 GitHub 后，直接在浏览器打开：**https://github.com/settings/tokens/new**
2. **Note**（备注）填：`weixing-build`
3. **Expiration**（有效期）选：`7 days`
4. 下方复选框勾选**两个**：
   - ✅ `repo`（第一个大类，勾选后子项会自动全选，正常）
   - ✅ `workflow`（在 `repo` 下面一点点）
5. 拉到页面最底部，点绿色按钮 **Generate token**
6. 页面顶部会出现一串以 `ghp_` 开头的字符 → 点右边的复制按钮（这串只会显示一次）

## 第 2 步：保存到文件

1. 打开「记事本」
2. 粘贴刚才复制的 token
3. 点「文件 → 另存为」
4. 位置选：`E:\微星阅读\_private`
5. 文件名填：`token.txt`
   （保存类型选「所有文件」，避免变成 token.txt.txt）
6. 保存

## 第 3 步：回复我

回复一句「**好了**」即可。我会自动：
1. 用 token 创建私有仓库 `weixing-reader`
2. 推送本项目代码
3. 启动 GitHub macOS 构建
4. 下载未签名 `.ipa` 到你电脑
5. 继续写 Sideloadly 安装教程

## 安全说明

- 这串 token 只是 7 天有效的临时钥匙，权限仅够推送代码和跑构建，不能动你的密码和支付信息。
- 构建全部完成后，我会提醒你到 https://github.com/settings/tokens 立即删除它。
- token 保存在 `_private/token.txt`，该目录已被 `.gitignore` 忽略，不会上传到 GitHub。