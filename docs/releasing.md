# 发布新版本与应用内更新

这份说明讲三件事：GlassBar 怎么检查和安装更新、第一次发布前要准备什么、每次发布怎么做。

## 它是怎么工作的

- GlassBar 用开源的 [Sparkle](https://sparkle-project.org) 检查更新。应用每天自动看一次下载站上的「更新源」（appcast.xml），其他时候不做任何事，空闲时不占 CPU。设置「通用」页的「更新」一行可以手动「检查更新」，也可以关掉「自动检查更新」。
- 更新源和下载文件都放在下载站上，默认是 `https://app.opencodebay.com`。站点的页面在另一个仓库（默认是本仓库旁边的 `app-opencodebay`）里生成。
- 每个下载包都有两道保护：
  - 一个 EdDSA 签名。私钥只在发布用的这台 Mac 的钥匙串里，公钥写在应用里，应用只装签名对得上的包。
  - 一个 sha256 校验码，写在下载页上，方便手动核对。
- 更新完成后应用会自动重启。这次重启不会弹出设置窗口。

**所有可以改的设置只写在一个地方：`Configuration/Updates.xcconfig`。** 别的文件里都没有写死，换域名只改这里：

| 设置 | 意思 |
|---|---|
| `UPDATE_SITE_HOST` | 下载站的域名，固定走 HTTPS |
| `UPDATE_APP_ID` | 应用在站点上的编号：`data/apps.json` 里的 `id`，以及 `apps/<编号>/`、`downloads/<编号>/` 两个文件夹 |
| `SPARKLE_PUBLIC_KEY` | 更新签名的公钥，由 `Scripts/release-keys.sh` 写入。留空时应用完全不检查更新，适合别人自己编译的版本 |
| `SITE_REPO_PATH` | 站点仓库的位置，相对于本仓库主目录所在的文件夹；临时想用别的位置，可以设环境变量 `GLASSBAR_SITE_REPO` |
| `SITE_DEPLOY_SCRIPT` | 站点仓库里的部署脚本，`--deploy` 时运行 |

## 更新后为什么不会丢「辅助功能」授权

macOS 是按「签名身份」记住授权的。新版本和旧版本只要用同一个身份签名，系统就认为是同一个应用，授权会保留下来。

Sparkle 自带的程序是它的作者签过名的，包括框架本身、`Autoupdate`、`Updater.app` 和两个 XPC 服务。负责安装和重启的正是这些程序，所以构建时会用 GlassBar 自己的身份 `GlassBar Local Development` 把它们从里到外重新签一遍。这一步由 Xcode 构建阶段 `Scripts/sign-sparkle.sh` 完成，构建过程中不会混进临时（ad hoc）签名。

**自己核对**：构建出应用后运行

```sh
Scripts/check-signing.sh path/to/GlassBar.app
```

每一项都显示 `ok`，最后一行写着「All code … is signed by 'GlassBar Local Development'」，就说明签名一致。有任何一项是 `FAIL`，这个包就不能发布。发布脚本每次都会自动跑这项检查。

## 第一次发布前（只做一次）

1. **签名身份**：如果还没有，运行一次 `Scripts/create-signing-identity.sh`。
2. **更新密钥**：运行 `Scripts/release-keys.sh`。
   - 它会生成一对密钥：私钥存进登录钥匙串，公钥写进 `Configuration/Updates.xcconfig`。
   - 把这个改动提交到仓库。公钥可以公开，私钥不在仓库里。
   - **私钥一定要备份。** 丢了之后，已经装好的 GlassBar 就再也收不到更新。备份方法：找到 `generate_keys`（位置见下面的常见问题），运行 `generate_keys -x 备份文件路径`，把导出的文件放到安全的地方。
3. **GitHub 命令行**：安装 `gh` 并登录：`brew install gh`，然后运行 `gh auth login`。
4. **站点仓库**：放在本仓库旁边（或者设置 `GLASSBAR_SITE_REPO`），并且它的 `data/apps.json` 里已经有 `glassbar` 这一项（应用介绍页的文字由站点那边写）。

## 每次发布

先在 `main` 分支上，确保所有改动都已经提交。

1. **先试运行**，确认一切正常：

   ```sh
   Scripts/release.sh 0.2.0 --dry-run
   ```

   试运行会构建、签名、打包，所有产物都放在 `build/release/0.2.0/`，然后列出正式发布会做的每一步。它**不会**提交、打标签、推送、上传，也不会改站点仓库。如果有会让正式发布停下来的问题，最后会一并列出来。

   > 加上 `--ad-hoc` 可以连钥匙串都不碰（用临时签名，跳过更新签名），只用来检查流程能不能走通。这样做出来的包不能发布。

2. **正式发布**：

   ```sh
   Scripts/release.sh 0.2.0            # 只写进站点仓库
   Scripts/release.sh 0.2.0 --deploy   # 写进站点仓库后，顺便运行站点的部署脚本
   ```

   脚本会按顺序做这些事：

   1. 检查版本号。必须是 `1.2.3` 这样的三段数字，并且比上一个标签新。
   2. 把版本号写进 `project.yml`，重新生成工程。内部的构建号每次自动加一。
   3. 构建 Release 版并签名，然后检查签名一致。
   4. 用 `ditto` 打成 `GlassBar-<版本>.zip`，算出 sha256，再用 Sparkle 的 `sign_update` 加上更新签名。
   5. 生成发行说明：取上一个标签以来的提交标题，去掉合并提交。第一次发布只写「首个版本」。想自己写，可以加 `--notes 文件`。
   6. 往站点仓库写三样东西：下载包放进 `public/downloads/glassbar/`，更新源 `public/apps/glassbar/appcast.xml` 加上新的一条，`data/apps.json` 记下这个版本。
   7. 提交「Release <版本>」，打标签 `v<版本>`，推送到 GitHub，在发布页上传下载包和发行说明。
   8. 加了 `--deploy` 时，运行站点的部署脚本。部署脚本会先传下载包，最后才传更新源，所以更新源永远不会指向还没传完的文件。

3. **没加 `--deploy` 的话**，到站点仓库里提交改动，再自己部署。

## 常见问题

- **构建失败**：完整日志在 `build/release/<版本>/build.log`。如果失败发生在提交之前，`project.yml` 会自动还原。
- **推送或上传失败**：这时本地已经提交并打了标签。网络恢复后，手动执行 `git push origin main v<版本>`，再运行 `gh release create v<版本> build/release/<版本>/GlassBar-<版本>.zip --notes-file build/release/<版本>/notes.md`。
- **更新签名和公钥对不上**：应用会拒绝安装，所以不会装上坏包。检查 `Configuration/Updates.xcconfig` 里的公钥是不是钥匙串里那把私钥对应的。
- **Sparkle 的命令行工具在哪**：构建时会下载到 `build/release/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/`，包括 `sign_update`、`generate_keys` 等。
- **规则的单元测试**：版本比较、发行说明、appcast 和 apps.json 的写法都在 `Scripts/release_tool.py` 里。测试命令：`python3 -m unittest discover -s Scripts/tests`。
