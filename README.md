# C++ CI/CD 公共工作流

`wwjszz/.github` 提供 C++ 仓库统一的构建、单测、覆盖率、自动打标和服务器发布工作流，底层调用构建镜像内 `git_setup` 生成的 `./build.sh`。

## 前置条件

- 已为业务仓库授权 Secret `CI_SSH_KEY`（需具备拉取私有依赖及推送 tag 的权限）。
- 已有在线自托管 runner，标签包含 `self-hosted, linux, x64, cpp-cicd-runner`，且能访问目标构建镜像。
- 发布类项目（`app` / `strategy`）需在 runner 端配置并挂载发布根目录（`APPLICATION_RELEASE_ROOT` / `STRATEGY_RELEASE_ROOT`）。
- 自动打标需业务仓库根目录存在 `./version` 文件（如 `1.0`）。

## 1. 安装到业务仓库

### 方式一：脚本安装（推荐）

在业务仓库根目录执行：

```bash
# 仅构建测试与打 tag，不发布文件（默认）
bash /path/to/install-workflows.sh --deploy-target none

# 系统发布 / 策略发布
bash /path/to/install-workflows.sh --deploy-target app
bash /path/to/install-workflows.sh --deploy-target strategy

# 可选：指定公共工作流版本（默认自动取远端最新 tag，无 tag 时回退 main）与构建镜像版本（默认 1.4，如 1.5）
bash /path/to/install-workflows.sh --deploy-target app --ref 1.0.0 --build-image 1.5
```

脚本会从 `wwjszz/.github` 的指定 `--ref`（默认自动取远端最新 tag，无 tag 时回退 `main`）拉取模板并安装 `workflow-templates/` 下的全部 `.yml`/`.yaml` 模板到 `.github/workflows/`，自动写入 `deploy-target`、`@<ref>` 与 `build-image`（相同文件跳过，已有差异文件直接覆盖）。

### 方式二：GitHub 页面或手动复制

- 在业务仓库打开 **Actions → New workflow**，选择 **C++ CI** 与 **C++ Tag and Release**；
- 或直接将 [`workflow-templates/ci.yml`](workflow-templates/ci.yml) 和 [`workflow-templates/release.yml`](workflow-templates/release.yml) 复制到业务仓库的 `.github/workflows/`。

### 默认流程

| 入口文件 | 触发条件 | 执行内容 |
| --- | --- | --- |
| `ci.yml` | 非 `master` 分支 push、目标为 `master` 的 PR | `Release` 编译测试 → `Debug` 覆盖率构建并上传 Artifact（保留 30 天） |
| `release.yml` | `master` 分支 push | `Release` 编译测试 → 自动打 tag → 校验 tag → `RelWithDebInfo` 编译测试（发布时自动 `-i` 安装并落盘到服务器 `bin/`） |

## 2. Workflow 参数配置

所有公共 workflow 均需传入 Secret `CI_SSH_KEY`，通过 `@main`（或指定 tag / commit SHA）引用。

### [`cpp-build.yml`](.github/workflows/cpp-build.yml) / [`cpp-coverage.yml`](.github/workflows/cpp-coverage.yml)

| 参数 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `build-image` | string | 是 | 完整构建镜像名称，如 `localhost:5000/cxx_builder_devtoolset_8:1.4` |

### [`cpp-release.yml`](.github/workflows/cpp-release.yml)

| 参数 | 类型 | 必填 / 默认值 | 说明 |
| --- | --- | --- | --- |
| `build-image` | string | 必填 | 完整构建镜像名称 |
| `deploy-target` | string | `none` | `none`（仅构建打标）、`app`（系统发布）、`strategy`（策略发布） |
| `release-name` | string | 当前仓库名 | 发布目录名；`deploy-target` 为 `none` 时无需填写 |
| `publish-dir` | string | runner 配置 | 项目内产物目录（如 `build/product/bin`）；`none` 时无需填写 |

产物落盘路径为 `{发布根目录}/{release-name}/{tag}/bin/`（同版本已存在时覆盖旧目录，仅落盘不重启进程）。

### [`cpp-ci.yml`](.github/workflows/cpp-ci.yml)（自定义参数）

如需调整构建类型、runner 标签或单测/覆盖率开关，可直接调用 `cpp-ci.yml`：

```yaml
jobs:
  ci:
    uses: wwjszz/.github/.github/workflows/cpp-ci.yml@main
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
| [`actions/tag`](actions/tag/action.yml) | `build-image`（必填） | 执行 `./build.sh -T` 创建并推送新 tag，输出 `outputs.tag` |
| [`actions/publish`](actions/publish/action.yml) | `deploy-target`、`release-name`、`release-tag`（必填）、`publish-dir`（可选） | 将产物目录移动到服务器发布目录 `bin/` |

示例：

```yaml
steps:
  - uses: wwjszz/.github/actions/setup@main
    with:
      ssh-key: ${{ secrets.CI_SSH_KEY }}

  - uses: wwjszz/.github/actions/build-test@main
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
