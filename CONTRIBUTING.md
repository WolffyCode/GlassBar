# 参与贡献

欢迎提 Issue 和 Pull Request。

## 开始之前

- 构建、测试的方法见 `README.md` 的「从源码构建」。需要先用 `Scripts/create-signing-identity.sh` 创建自己的签名身份。
- 想了解原理，先读 `docs/how-it-works.md`。
- 改动比较大的话，先开一个 Issue 说说想法，免得白做。

## 提交前请确认

- 核心测试通过：`swift test --package-path Packages/GlassBarCore`。
- 改了发布脚本的规则，就跑一下：`python3 -m unittest discover -s Scripts/tests`。
- 工程文件由 `project.yml` 生成（`xcodegen generate`）。请改 `project.yml`，不要手改 `GlassBar.xcodeproj`。
- 能单独测试的规则放进 `Packages/GlassBarCore`，并配上单元测试。
- 不引入新的第三方依赖，除非事先讨论过。
- 不提交个人信息、密钥或本机路径。

## 几条约定

- 不用的时候不做任何事：不加定时轮询，空闲时 CPU 应该接近 0。
- 只按软件实际提供的能力处理图标，不为个别软件写特殊处理。
- 合成事件之前，先确认目标图标的身份和位置。确认不了，就明确报告失败，不要去猜。
- 注释写「为什么」，不写「是什么」。
