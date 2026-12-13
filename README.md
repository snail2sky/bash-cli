-----

## 🚀 Bash-CLI Framework: 您的下一代 Bash 命令行接口工具

Bash-CLI 是一个强大、模块化且易于使用的 Bash 命令行接口 (CLI) 框架，旨在简化复杂的 Bash 脚本开发，使其更具可维护性和可扩展性。它支持命令注册、参数解析、灵活的标志处理、自动帮助生成以及子命令结构，让您的 Bash 脚本像专业工具一样。

### ✨ 核心特性

  * **命令注册与组织**: 轻松定义顶级命令和多层级子命令（例如 `user add`），使您的 CLI 结构清晰。
  * **灵活的参数和标志处理**:
      * 支持长标志 (`--flag-name`) 和短标志 (`-f`)。
      * 支持带值的标志（`--flag value` 或 `--flag=value`）。
      * 支持布尔型标志（`--enable-feature`，默认 `true`）。
      * 支持必填标志和默认值。
      * 自动解析位置参数。
  * **智能帮助文档生成**: 根据注册的命令和标志自动生成详细、美观的帮助信息，包括用法、描述、可用命令和标志列表。
  * **模块化设计**: 将每个命令的代码分离到单独的文件中，方便团队协作和代码维护。
  * **代码生成工具**: 内置 `bash-cli.sh` 生成器，帮助您快速初始化项目和创建新的命令文件，并自动更新主脚本的引入。
  * **无需子目录的子命令**: 支持 `command.subcommand` 这种扁平化的命令文件结构（例如 `commands/user.add.sh`），而非 `commands/user/add.sh`，简化文件管理。
  * **命令文件权限管理**: 确保主脚本在添加新的命令源文件后仍然保持可执行权限。
  * **对 `bash-cli.sh` 工具本身的帮助支持**: 您可以直接运行 `bash-cli.sh --help` 来获取生成器工具的使用说明。
  * **`add` 命令的智能主脚本识别**: `bash-cli.sh add` 命令在不指定 `--main-script` 时，会自动尝试识别当前目录下最可能的主 CLI 脚本，提高便利性。
  * **支持打包功能**：您可以直接运行 `bash-cli.sh bundle MAIN-SCRIPT` 来将所有分散的资源文件打包到一个单一文件中，方便携带

-----

### 📦 安装与快速开始

1.  **下载框架文件**:
    将 `bash-cli.sh` 文件下载到您的项目根目录。

    ```bash
    curl -o bash-cli.sh https://raw.githubusercontent.com/snail2sky/bash-cli/main/bash-cli.sh 
    chmod +x bash-cli.sh
    ```

2.  **初始化新项目**:
    使用 `bash-cli.sh` 生成器初始化您的 CLI 项目。这将创建您的主 CLI 脚本（例如 `mycli.sh`）和 `commands/` 目录，其中包含 `root.sh`。

    ```bash
    ./bash-cli.sh init mycli.sh
    # 这将创建 mycli.sh 和 commands/root.sh
    ```

3.  **运行您的 CLI**:
    尝试运行您新创建的 CLI。

    ```bash
    ./mycli.sh --help
    # 或者直接
    ./mycli.sh
    ```

-----

### 🛠️ 使用示例

#### 1\. 创建新命令

要创建一个名为 `user` 的新命令：

```bash
./bash-cli.sh add user --main-script mycli.sh
# 或者，如果 mycli.sh 在当前目录且是唯一的CLI主脚本，可以省略 --main-script
./bash-cli.sh add user
```

这将在 `commands/` 目录下创建一个 `user.sh` 文件。其内容如下：

```bash
#!/bin/bash

# Function for the 'user' command.
cli_user_func() {
    echo "Executing command: user"
    echo "Positional arguments: $@"

    # 示例：访问全局标志
    # local verbose_global=$(cli_get_global_flag "verbose")
    # if [[ "$verbose_global" == "true" ]]; then
    #     echo "Verbose output enabled."
    # fi
}

# Register the 'user' command.
cli_register_command \
    "user" \
    "cli_user_func" \
    "Manage user accounts." \
    "This command provides subcommands to manage user accounts, including adding, deleting, and listing users." \
    "${CLI_TOOL_NAME} user [command] [flags]"

# 示例：为 'user' 命令注册一个本地标志
# cli_register_flag \
#     "user" \
#     "dry-run" \
#     "d" \
#     "false" \
#     "Perform a dry run without making changes." \
#     "bool" \
#     "false"
```

#### 2\. 添加子命令

要为 `user` 命令添加一个名为 `add` 的子命令（即 `user add`）：

```bash
./bash-cli.sh add user.add --main-script mycli.sh
# 同样，也可以省略 --main-script 让其自动检测
./bash-cli.sh add user.add
```

这将在 `commands/` 目录下创建一个 `user.add.sh` 文件。其内容如下：

```bash
#!/bin/bash

# Function for the 'user.add' command.
cli_user_add_func() {
    echo "Executing command: user.add"
    echo "Positional arguments: $@"

    # 获取名为 'username' 的位置参数
    local username="${1:-}" # 第一个位置参数
    if [[ -z "$username" ]]; then
        echo -e "${CLI_COLOR_RED}Error: Username is required.${CLI_COLOR_RESET}" >&2
        cli_display_help "user.add"
        return 1
    fi
    echo "Adding user: $username"

    # 示例：获取标志值
    # local force_creation=$(cli_get_flag "force")
    # if [[ "$force_creation" == "true" ]]; then
    #     echo "Forcing user creation."
    # fi
}

# Register the 'user.add' command.
cli_register_command \
    "user.add" \
    "cli_user_add_func" \
    "Add a new user to the system." \
    "This command creates a new user account with specified details. Requires a username as the first positional argument." \
    "${CLI_TOOL_NAME} user add <username> [--force]"

# 示例：为 'user.add' 命令注册一个本地标志
cli_register_flag \
    "user.add" \
    "force" \
    "f" \
    "false" \
    "Force user creation even if user exists." \
    "bool" \
    "false"

cli_register_flag \
    "user.add" \
    "email" \
    "e" \
    "" \
    "Email address for the new user." \
    "string" \
    "false"
```

#### 3\. 运行命令和访问参数/标志

在您的 `mycli.sh` 中引入新创建的命令（如果 `bash-cli.sh add` 自动添加了就无需手动操作）：

```bash
# mycli.sh
# ...
source "$(dirname "$0")/commands/user.sh"
source "$(dirname "$0")/commands/user.add.sh"
# ...
cli_run "$@"
```

现在您可以运行这些命令了：

```bash
./mycli.sh user add bob --email bob@example.com -f
# Output:
# Executing command: user.add
# Positional arguments: bob
# Adding user: bob
# Forcing user creation. # 如果您在 cli_user_add_func 中取消了注释并使用了该标志
```

获取帮助信息：

```bash
./mycli.sh user --help
# 这将显示 'user' 命令的帮助，包括其子命令 'add'。

./mycli.sh user add --help
# 这将显示 'user.add' 命令的详细帮助，包括其标志。
```
#### 4\. 打包

将所有的资源文件打包成一个独立的文件，方便携带使用，这样也符合我们对常规Shell脚本的理解

```bash
./bash-cli.sh bundle mycli.sh --output mycli-bundled.sh

cp mycli-bundled.sh ANYWHERE/mycli-bundled.sh

ANYWHERE/mycli-bundled.sh --help
```

-----

### 📝 重构与维护注意事项

在重构和维护基于 Bash-CLI 的项目时，请考虑以下几点：

1.  **版本兼容性**: Bash-CLI 框架需要 **Bash 4.x 或更高版本**。在项目开始时或环境部署时，务必检查 Bash 版本。
2.  **命令命名约定**:
      * 使用小写字母和连字符（`-`）或点（`.`）来命名命令（例如 `my-command`, `user.add`）。
      * 对应的函数名建议使用 `cli_command_path_func` 的形式（例如 `cli_user_add_func`）。
3.  **模块化组织**:
      * 将每个命令的代码放在其自己的 `.sh` 文件中，例如 `commands/my-command.sh`。
      * 子命令使用点分隔符对应文件名，例如 `user.add` 命令的文件名为 `commands/user.add.sh`。
      * 在主 CLI 脚本（例如 `mycli.sh`）中，按需 `source` 这些命令文件。建议将 `root.sh` 放在最前面。
4.  **清晰的帮助信息**:
      * 在 `cli_register_command` 中提供清晰的 `short_description` 和 `long_description`。
      * 为每个命令及其标志提供 `example` 用法，这会直接显示在帮助输出中。
      * 为每个标志提供有意义的 `description`。
5.  **参数和标志的访问**:
      * **位置参数**直接通过 `$1`, `$2` 等在命令函数中访问，或者通过 `"$@"` 访问所有参数。
      * **标志值**应始终通过 `cli_get_flag "flag_name"` 或 `cli_get_global_flag "flag_name"` 来获取，而不是直接访问 `$1` 或 `$2`。这能确保正确处理解析后的值，包括默认值。
6.  **错误处理与退出**:
      * 在命令函数内部，当发生错误时，使用 `echo -e "${CLI_COLOR_RED}Error: ...${CLI_COLOR_RESET}" >&2` 将错误信息输出到标准错误。
      * 错误发生后，通常应调用 `exit 1` 来表示程序非正常退出，或者 `return 1` 让当前函数返回失败状态。
      * 如果需要显示特定命令的帮助，可以调用 `cli_display_help "command.path"`。
7.  **`source` 路径管理**:
      * 使用 `source "$(dirname "$0")/bash-cli.sh"` 确保框架文件能被正确引入，无论主脚本在哪里被调用。
      * 同样，在主脚本中引入命令文件时，使用 `source "$(dirname "$0")/${commands_dir}/command.sh"` 这种相对路径，以提高项目的可移植性。
8.  **变量命名**:
      * 框架内部变量统一使用 `CLI_` 前缀，以避免与用户脚本中的变量名冲突。
      * 在您的命令函数中，建议使用 `local` 关键字声明变量，防止变量污染全局作用域。
9.  **调试**:
      * 利用 `echo` 语句进行调试，特别是在解析参数和标志的复杂逻辑中。
      * 使用 `set -x` 可以在脚本执行时打印所有命令，帮助追踪执行流程（在生产环境中谨慎使用）。
10. **代码风格与规范**:
      * 遵循一致的 Bash 编码风格，例如 [ShellCheck](https://www.shellcheck.net/) 工具可以帮助您检查语法错误和潜在问题。
      * 保持代码缩进和格式的统一，提高可读性。
      * 添加充分的注释来解释复杂逻辑和命令用途。

通过遵循这些指南，您将能够构建出健壮、可维护且用户友好的 Bash CLI 应用程序。

-----

---

## 🆕 健壮性更新（2026-12）

### 修复
| 问题 | 修复 |
|---|---|
| **全局 flag 放在命令前会失效**（`cli --verbose run ...` 直接报 Unknown flag） | 参数解析改为两遍夹逼：第一遍跳过 flag 与命令段、第二遍从 argv[0] 起完整解析，**flag 可出现在任意位置** |
| **短 flag 不支持 `-n=value`** | 支持 `-n=value`（与长 flag `--name=value` 对齐） |
| **`cli help <command>` 不支持** | 新增 `help` 子命令，等价于 `<command> --help` |
| **未知命令静默通过（rc=0）** | 拼错时输出 `Did you mean '<cmd>'?` 建议；设置 `CLI_STRICT=1` 时直接 rc=1 失败 |
| 文档缺 `cli_get_flag` 签名 | 见下方「取值 API」 |

### 取值 API
```bash
cli_get_flag <flag-name>     # 单参数！局部优先，回退到同名全局 flag
cli_get_global_flag <name>   # 仅取全局 flag
```

### 测试（56 项断言）
```bash
bash tests/run-tests.sh      # 本地，零依赖
```
覆盖：生成器(init/add)、帮助渲染、长/短 flag 全形态、必填/未知/缺值错误、默认值、
位置参数与 `--` 分隔、多级子命令、全局 flag 位置、未知命令建议与 CLI_STRICT、
**bundle 打包一致性**、打包版路径无关性、退出码透传、语法检查。

CI（GitHub Actions）：`bash -n` + `shellcheck(错误级阻塞)` + 56 项测试 + bundle 端到端冒烟。

### 运行环境要求
- **Bash 4.0+**（使用关联数组）。macOS 自带 bash 3.2 无法运行，请 `brew install bash` 后用 `/usr/local/bin/bash` 执行，或 `#!/usr/bin/env bash` 指向新版本。
- Linux 发行版默认可用；Termux（Android）需 `pkg install bash`。

### 状态隔离与多次调用
`cli_run` 内置 `cli_reset()`：同一进程内多次调用（如测试、嵌套脚本）不会残留上一次的 flag/位置参数状态。

### 安全默认
未知命令默认仅告警（兼容"根命令接收位置参数"的场景）；脚本化场景建议 `export CLI_STRICT=1`，让拼写错误以 rc=1 失败。

---

## 🏢 企业级工程结构（v1.2.0）

```
src/            # 源码模块（只改这里）
  00-init.sh      # 版本/颜色/NO_COLOR/全局数组
  10-log.sh       # 日志级别 / i18n 词表 / 弃用机制
  20-bundler.sh   # 路径解析与内容提取
  30-core.sh      # 命令与 flag 注册、取值 API
  40-help.sh      # 帮助渲染（宽度自适应）
  50-parse.sh     # 参数解析 / 校验 / cli_run
  60-generator.sh # 生成器帮助 / bundle
  70-generator-add.sh # init / add / 主分发
build.sh        # src/ → bash-cli.sh（单文件产物）
bash-cli.sh     # ⚠️ 构建产物，勿手改（CI 校验同步）
tests/          # 64 项断言 + 性能基准 + golden 快照
```

### 开发与发布
```bash
./build.sh                      # 重建单文件产物
bash tests/run-tests.sh         # 功能测试
bash tests/bench.sh             # 性能门禁（BENCH_LIMIT_MS 可调）
GOLDEN_UPDATE=1 bash tests/run-tests.sh   # 帮助文本变更后更新快照
git tag v1.2.0 && git push --tags          # 触发 Release（产物+sha256+tar.gz）
```



### 安装到 PATH（全局可用）
```bash
ln -sf /path/to/bash-cli/bash-cli.sh ~/bin/bash-cli.sh   # 或 cp 一份稳定副本
chmod +x ~/bin/bash-cli.sh
bash-cli.sh --version        # 任意目录可用
bash-cli.sh init mycli.sh    # 会自动把框架拷到项目目录（项目自包含，可直接分发）
```
> 注意：文件名必须是 `bash-cli.sh`（生成器模式按 basename 判定）。
> `init` 会把当前框架复制到项目里，因此生成的项目不依赖 PATH 里的那份。


### 升级项目内的框架（重要）
`init` 会把框架**拷贝**到项目目录，因此工具升级后老项目仍带旧框架。用 `upgrade` 刷新：

```bash
bash-cli.sh upgrade mycli.sh      # 自动备份为 bash-cli.sh.bak.<时间戳>
# 旧版本: 1.2.2 → 已升级框架: ./bash-cli.sh → v1.2.3
```

### 版本号
```bash
bash-cli.sh --version        # → bash-cli.sh 1.2.1
bash-cli.sh -V               # 同上
# 生成的项目（主脚本里设 CLI_TOOL_VERSION="0.1.0"）
mycli.sh --version           # → mycli.sh 0.1.0 (bash-cli 1.2.1)
```
版本来源是仓库根 `VERSION` 文件，由 `build.sh` 注入产物；发布时 CI 校验 `tag == VERSION`。

### 退出码契约
| 码 | 含义 |
|---|---|
| 0 | 成功 |
| 2 | 用法错误（未知 flag/命令、缺必填、缺值、非法 bool）|
| 3 | 配置错误 |
| 4 | 运行时错误 |
| 5 | 内部错误 |

### 可观测性
```bash
mycli -v ...        # CLI_LOG_LEVEL=2
mycli -q ...        # CLI_LOG_LEVEL=0
mycli --trace ...   # set -x
CLI_LANG=en mycli --help   # 英文帮助
NO_COLOR=1 mycli --help    # 无颜色
```

### 兼容性
- Bash **4.0+**（Linux 默认可用；Termux `pkg install bash`；macOS 需 `brew install bash`）
- CI 覆盖 **ubuntu / macOS / alpine(busybox)**；busybox 下缺失的 `realpath` 有纯 bash 兜底
- 许可：**MIT**

## 📊 与 cobra 的能力对照

| 能力 | cobra | bash-cli |
|---|---|---|
| 命令树 / 多级子命令 | ✅ | ✅ |
| 自动帮助 | ✅ | ✅ |
| 长短 flag / `=` 形式 / 短 flag 组合 | ✅ | ✅ |
| 必填 flag | ✅ | ✅ |
| `--` 分隔符 / 位置参数 | ✅ | ✅ |
| 未知命令建议（Did you mean） | ✅ | ✅ |
| 版本号（`--version`） | ✅ | ✅ |
| **命令别名** | ✅ | ✅ `cli_register_alias` |
| **隐藏命令/flag** | ✅ | ✅ `cli_hide_command` / `cli_hide_flag` |
| **flag 环境变量绑定** | ✅(viper) | ✅ `cli_bind_env` |
| **位置参数数量校验** | ✅ | ✅ `cli_expect_args` |
| **互斥 flag 组** | ✅ | ✅ `cli_mutually_exclusive` |
| **帮助分组** | ✅ | ✅ `cli_set_group` |
| 命令弃用标记 | ✅ | ✅ `cli_deprecate` |
| **持久 flag 继承到子命令** | ✅ | ✅ `cli_register_persistent_flag` |
| **flag 类型 int/duration/count/slice** | ✅ | ✅ 已支持 |
| **Shell 补全（bash）** | ✅ `completion bash` | ✅ `completion bash`（帮助里可见） |
| **Hook（PreRun/PostRun）** | ✅ | ✅ `cli_set_hook` |
| 文档生成（man/markdown） | ✅ | ❌ 未实现 |
| 配置中心（viper） | ✅ | ❌ 未实现 |

> 结论：**命令定义、参数解析、帮助、校验这一层已与 cobra 对齐**；  
> 差的是"生态能力"（补全、hooks、文档生成、配置中心），这些在 bash 里价值/成本比明显更低。

### 新增 API 用法速查
```bash
cli_register_alias "d" "deploy"                 # 别名
cli_hide_command "internal-task"                # 隐藏命令
cli_hide_flag "deploy" "debug-trace"            # 隐藏 flag
cli_bind_env "deploy" "env" "DEPLOY_ENV"        # 命令行 > 环境变量 > 默认值
cli_expect_args "deploy" 1 3                    # 1~3 个位置参数
cli_mutually_exclusive "deploy" "out" json yaml # json/yaml 互斥
cli_set_group "deploy" "运维"                    # 帮助分组
cli_deprecate "oldcmd" "请改用 deploy"           # 弃用告警
cli_register_persistent_flag "root" json "" "false" "JSON 输出" "bool" "false"  # 全局继承
cli_register_flag "job" "retries" "r" "3" "重试" "int" "false"                 # 类型校验
cli_register_flag "job" "tags" "" "" "标签" "slice" "false"                   # 可重复
cli_set_hook "root" pre preflight && cli_set_hook "job" post report           # hooks
cli_set_group_order "查看" "操作"                                              # 分组顺序
./mycli completion bash > /etc/bash_completion.d/mycli                        # 补全（root 帮助页脚会提示）
```
