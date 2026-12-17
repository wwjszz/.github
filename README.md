# C++ CI/CD 公共工作流

`wwjszz/.github` 提供 C++ 仓库统一的构建、单测、覆盖率、手动发版和服务器部署工作流，底层调用构建镜像内 `git_setup` 生成的 `./build.sh`。

## 前置条件

- 已为业务仓库授权 Secret `CI_SSH_KEY`（需具备拉取私有依赖及推送 tag 的权限）。
- 已有在线自托管 runner，标签包含 `self-hosted, linux, x64, cpp-cicd-runner`，且能访问目标构建镜像。
- 发布类项目（`app` / `strategy`）需在 runner 端配置并挂载发布根目录（`APPLICATION_RELEASE_ROOT` / `STRATEGY_RELEASE_ROOT`）。
- 发布时可手动指定 tag，留空则根据仓库根目录的 `version` 文件（如 `1.0`）自动生成。若未指定 tag 且不存在 `version` 文件，发布失败。

## 1. 安装到业务仓库

### 方式一：脚本安装（推荐）

在业务仓库根目录执行以下命令。脚本默认选用远端最新 tag，无 tag 时回退到 `master`。

> `1.0.0` 仍使用合并后自动发版的旧模板。在包含手动发版的新版本发布前，请显式指定 `--ref manual`。

```bash
# 手动发版时只编译、测试和打 tag（默认）
bash /path/to/install-workflows.sh --ref manual --deploy-target none

# 系统发布 / 策略发布
bash /path/to/install-workflows.sh --ref manual --deploy-target app
bash /path/to/install-workflows.sh --ref manual --deploy-target strategy

# 可选，指定构建镜像版本（默认 1.4）
bash /path/to/install-workflows.sh --ref manual --deploy-target app --build-image 1.5
```

脚本从 `wwjszz/.github` 拉取指定版本的模板，将 `ci.yml` 和 `release.yml` 安装到 `.github/workflows/`，并写入 `deploy-target`、`@<ref>` 和 `build-image`。相同文件会跳过，有差异的同名文件会被覆盖。

### 方式二：GitHub 页面或手动复制

- 在业务仓库打开 **Actions → New workflow**，选择 **C++ CI** 与 **C++ Manual Tag and Release**。
- 或直接将 [`workflow-templates/ci.yml`](workflow-templates/ci.yml) 和 [`workflow-templates/release.yml`](workflow-templates/release.yml) 复制到业务仓库的 `.github/workflows/`。

手动复制时，确保 `uses` 引用的公共工作流版本支持 `release-tag`。联调时将 `@master` 改为 `@manual`。

升级已有仓库时，检查 `.github/workflows/`，移除旧的 `release-manual.yml` 和重复的发版入口。确认改动后，将两个入口文件合入业务仓库的默认分支。

### 默认流程

| 入口文件 | 触发条件 | 执行内容 |
| --- | --- | --- |
| `ci.yml` | 任意分支 push、目标为 `master` 的 PR | `Release` 编译测试 → `Debug` 覆盖率构建并上传 Artifact（保留 30 天） |
| `release.yml` | 从 `master` 手动触发 | `Release` 编译测试 → 创建并推送 tag → 校验 tag 对应的提交 → `RelWithDebInfo` 编译测试 → 按配置安装和部署 |

PR 合入 `master` 后只运行 CI，不自动打 tag。推送 tag 不会触发 CI。同一分支或同一 PR 的新 CI 会取消对应的旧任务。分支 push 和 PR 检查各自独立。

### 手动发版

1. 在业务仓库确认目标提交的 CI 结果，打开 **Actions → C++ Release Manual → Run workflow**。
2. 选择 `master`，按需填写 **Release tag**，点击 **Run workflow**。选择其他分支时，发布任务会跳过。

| Release tag | 仓库根目录的 `version` | 结果 |
| --- | --- | --- |
| 填写新 tag，如 `11.1.3-1` | 无要求 | 创建并推送指定 tag，已有同名 tag 时失败 |
| 留空 | 存在且格式正确，如 `1.2` | 执行 `./build.sh -T` 自动生成并推送 tag |
| 留空 | 缺失 | 打标失败，提示 `version missing` |

手动发版会重新编译测试，不会等待独立的 CI 工作流完成。若打标后的构建或部署失败，已推送的 tag 会保留。

## 2. Workflow 参数配置

所有公共 workflow 均需传入 Secret `CI_SSH_KEY`，通过 `@master`（或指定 tag / commit SHA）引用。

### [`cpp-build.yml`](.github/workflows/cpp-build.yml) / [`cpp-coverage.yml`](.github/workflows/cpp-coverage.yml)

| 参数 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `build-image` | string | 是 | 完整构建镜像名称，如 `localhost:5000/cxx_builder_devtoolset_8:1.4` |

### [`cpp-release.yml`](.github/workflows/cpp-release.yml)

| 参数 | 类型 | 必填 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `build-image` | string | 必填 | 完整构建镜像名称 |
| `release-tag` | string | `""` | 由手动入口的 `tag` 传入，留空时根据 `version` 自动生成 |
| `deploy-target` | string | `none` | `none`（仅构建打标）、`app`（系统发布）、`strategy`（策略发布） |
| `release-name` | string | 当前仓库名 | 发布目录名；`deploy-target` 为 `none` 时无需填写 |
| `publish-dir` | string | runner 配置 | 项目内产物目录（如 `build/product/bin`）；`none` 时无需填写 |

产物落盘路径为 `{发布根目录}/{release-name}/{tag}/bin/`（同版本已存在时覆盖旧目录，仅落盘不重启进程）。

### [`cpp-ci.yml`](.github/workflows/cpp-ci.yml)（自定义参数）

如需调整构建类型、runner 标签或单测/覆盖率开关，可直接调用 `cpp-ci.yml`：

```yaml
jobs:
  ci:
    uses: wwjszz/.github/.github/workflows/cpp-ci.yml@master
    with:
      build-image: localhost:5000/cxx_builder_devtoolset_8:1.4
      runner-label: cpp-cicd-runner
      build-type: Debug
      run-tests: true
      coverage: true
    secrets:
      CI_SSH_KEY: ${{ secrets.CI_SSH_KEY }}
```

| 参数 | 类型 | 必填 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `build-image` | string | 必填 | 完整构建镜像名称 |
| `runner-label` | string | `cpp-cicd-runner` | 自定义 runner 标签 |
| `build-type` | string | `Release` | `Debug` / `Release` / `RelWithDebInfo` |
| `run-tests` | boolean | `true` | 是否运行单测（`coverage: true` 时始终运行） |
| `coverage` | boolean | `false` | 是否生成并上传 `build/test_coverage/` Artifact |

## 3. 独立 Action（自定义步骤编排）

| Action | 参数 | 说明 |
| --- | --- | --- |
| [`actions/setup`](actions/setup/action.yml) | `ssh-key`（必填）、`ref`（可选） | 检出源码并启动 SSH agent |
| [`actions/build-test`](actions/build-test/action.yml) | `build-image`（必填）、`build-type`（`Release`）、`run-tests`（`"true"`）、`coverage`（`"false"`）、`install`（`"false"`） | 单容器执行 `git_setup` + `./build.sh`（`-b`/`-u`/`-Cu` 及可选 `-i`） |
| [`actions/tag`](actions/tag/action.yml) | `build-image`（必填） | 环境变量 `RELEASE_TAG` 指定要创建的 tag，留空时执行 `./build.sh -T`。推送成功后输出 `outputs.tag` |
| [`actions/publish`](actions/publish/action.yml) | `deploy-target`、`release-name`、`release-tag`（必填）、`publish-dir`（可选） | 将产物目录移动到服务器发布目录 `bin/` |

示例：

```yaml
steps:
  - uses: wwjszz/.github/actions/setup@master
    with:
      ssh-key: ${{ secrets.CI_SSH_KEY }}

  - uses: wwjszz/.github/actions/build-test@master
    with:
      build-image: localhost:5000/cxx_builder_devtoolset_8:1.4
      build-type: Debug
      coverage: "true"

  - uses: actions/upload-artifact@v7.0.2
    with:
      name: coverage-report
      path: build/test_coverage/
      if-no-files-found: warn
      retention-days: 30
```
