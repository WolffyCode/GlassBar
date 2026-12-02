# GlassBar · 玻璃栏

**GlassBar** is a native macOS menu bar manager. It tucks the status icons you rarely use into a glass panel that
opens under the menu bar when you click GlassBar's own icon; left and right clicks in the panel do what they do on
the real icons. Free and open source under the MIT License. The documentation below is in Chinese.

---

菜单栏图标太多？GlassBar 把不常用的图标收起来，菜单栏马上清爽。要用的时候点一下菜单栏里的 GlassBar 图标，下面会打开一块玻璃面板，收起的图标都在里面。在面板里左键、右键点它们，和在菜单栏里直接点完全一样。

## 截图

截图稍后补充。设计稿在 `docs/design/`，用浏览器打开 `panel-compact.html` 和 `settings-window.html` 可以看到面板和设置窗口的样子。

## 能做什么

- **收起图标**：在设置的「图标」页点一下就能收起或放回，也可以拖动排序。还可以直接在菜单栏里按住 ⌘ 拖动图标：拖到 GlassBar 图标左边就是收起。
- **用的时候才出现**：只有点 GlassBar 图标才会打开面板，鼠标划过菜单栏不会弹出任何东西。
- **左键右键都保留**：面板里的图标，左键、右键各做原来的事。图标自己有菜单的，菜单直接出现在面板下面。
- **多块屏幕**：在哪块屏幕上点开 GlassBar，就整理哪块屏幕的菜单栏。
- **安静**：不用的时候它什么都不做，不占 CPU。

## 安装

1. 下载最新版：
   - 下载站：地址是 `Configuration/Updates.xcconfig` 里 `UPDATE_SITE_HOST` 的值，默认是 `app.opencodebay.com`；
   - 或者本仓库的 GitHub Releases 页面。
2. 解压 zip，把 GlassBar 拖进「应用程序」文件夹。
3. 以后的新版本可以在设置的「通用」页检查并安装，也可以让它每天自动检查。

### 第一次打开时放行

GlassBar 还没有经过苹果公证，第一次打开时 macOS 会拦一下。这很正常，放行一次就行，以后不会再问：

1. 双击打开 GlassBar。系统提示无法打开时，点「完成」。
2. 打开「系统设置 › 隐私与安全性」，往下拉到「安全性」。
3. 在「已阻止使用 GlassBar」那一行，点「仍要打开」，然后输入密码确认。

熟悉终端的话，也可以去掉下载标记后直接打开：`xattr -dr com.apple.quarantine /Applications/GlassBar.app`。只从下载站或本仓库的发布页下载；下载页上有 sha256 校验码，可以用来核对文件有没有被改动。

### 需要的权限

GlassBar 只需要一项权限：**辅助功能**。它要靠这项权限读出别的软件放在菜单栏里的图标，替你点它们、移动它们。

第一次打开时按提示开启。也可以自己去「系统设置 › 隐私与安全性 › 辅助功能」，打开 GlassBar 的开关。

## 系统要求

- macOS 15 或更高。macOS 26 及以上有完整的玻璃效果，更早的系统用普通的半透明材质。
- macOS 27 暂不支持：GlassBar 会保持菜单栏原样，并在设置里说明原因。

## 已知限制

- 全屏应用把菜单栏收上去的时候，不能移动图标。GlassBar 会直接拒绝并告诉你原因，不会乱动。
- 有些软件的图标本来就没有右键功能，在面板里右键它们也没有反应，和在菜单栏里一样。还有少数软件的右键菜单读不出来，比如 QQ，在面板里右键同样没有反应。
- 有些软件的菜单要真正打开才有内容。点这类图标时，面板会问你要不要在菜单栏里打开原来的菜单。这时菜单栏会短暂露出那个图标。
- 面板里显示的是各个软件自己的应用图标，不是菜单栏里图标的截图。

## 隐私

- 所有数据都只在这台 Mac 上处理，不会上传，也没有任何统计或分析。
- GlassBar 唯一会访问的网络地址是下载站：检查和下载更新。可以在设置里关掉自动检查。

## 坦白说明：用到的非公开接口

GlassBar 大部分功能用的是苹果公开的接口，主要是「辅助功能」接口和系统窗口列表。有两处用到了没有公开文档的东西：

- **`CGSMainConnectionID` 和 `CGSSetConnectionProperty`**：私有的窗口服务器调用。移动图标时，GlassBar 用它们在后台把鼠标指针临时隐藏，免得你看到指针跳来跳去。
- **鼠标事件里一个未公开的字段（编号 0x33）**：用来注明事件是给哪个图标窗口的。移动图标（模拟 ⌘ 拖动）和在面板里右键都要靠它。

这些东西在 macOS 更新后可能失效。真的失效时，GlassBar 会明确报告失败，不会去点别的地方。原理见 `docs/how-it-works.md`。

## 从源码构建

需要 Xcode 26 和 [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）。

1. **创建自己的签名身份**（只做一次）：

   ```sh
   Scripts/create-signing-identity.sh
   ```

   这个脚本会在你的登录钥匙串里生成一个自签名证书，名字是 `GlassBar Local Development`。名字写在 `Configuration/Signing.xcconfig` 里，可以改。之所以要固定身份，是因为 macOS 按签名记住辅助功能授权：每次构建都用同一个身份，重新编译后就不用再授权。

2. **构建并运行**：

   ```sh
   Scripts/dev.sh build   # 生成工程并构建 Debug 版
   Scripts/dev.sh run     # 构建后打开
   ```

   产物在 `build/DerivedData/Build/Products/Debug/GlassBar.app`。如果 `xcode-select` 指向的是命令行工具，需要在命令前加上 `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`。

3. **运行测试**：

   ```sh
   swift test --package-path Packages/GlassBarCore
   python3 -m unittest discover -s Scripts/tests
   ```

设置 `GLASSBAR_TRACE=1` 再启动，GlassBar 会把详细的诊断日志写到标准错误。`Scripts/` 里的 `probe-*` 脚本是开发用的探针，会真的点击或移动菜单栏图标，运行前先看脚本开头的说明。

发布新版本的方法见 `docs/releasing.md`。

## 反馈与贡献

- 遇到问题或有建议，请在 GitHub 上开 Issue。最好写清楚 macOS 版本、出问题的图标是哪个软件的，并附上 `GLASSBAR_TRACE=1` 时的日志。
- 想贡献代码，请先看 `CONTRIBUTING.md`。
- 安全问题请不要公开发 Issue，私下报告的方法见 `SECURITY.md`。

## 许可证

MIT，见 `LICENSE`。GlassBar 用 [Sparkle](https://sparkle-project.org) 做应用内更新，Sparkle 也是 MIT 许可证。
