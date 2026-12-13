# Changelog

## v1.4.3 (2026-12) — 环境变量校验
### 修复
- 环境变量绑定来的值**没有做类型校验**（`MYTOOL_TIMEOUT=abc` 能绕过 `int` 检查）
  → 绑定值同样走 `_cli_validate_flag_value`，报错时注明"来源：环境变量 XXX"，rc=2
- 持久 flag 的**环境变量绑定未随继承传递**给子命令
  → `_cli_apply_inherited_flags` 同步复制 `_CLI_ENV_BIND`

### 测试
- 165 → **171 项断言**

## v1.4.2 (2026-12) — i18n 惰性生效
### 修复
- `CLI_LANG` / `LANG` 在 **source 框架之后**才设置时不生效（i18n 只在加载时初始化一次）
  → `_cli_t` 每次调用检查语言是否变化并自动重新初始化；生成的 CLI 可以在 source 之后
  再决定语言（如 fleetctl 默认 `CLI_LANG=zh`）

### 测试
- 162 → **165 项断言**；新增语言切换 ×3（含 LC_ALL 优先级）

## v1.4.1 (2026-12) — 补全功能可见化
### 改进
- **新增可见命令 `completion`**（cobra 惯例）：`<cli> completion bash` 输出补全脚本；
  `--generate-completion` 保留为隐藏的脚本化入口
- **根帮助页脚新增提示行**：`bash completion: run '<cli> completion bash' ...`（中英双语）
- **帮助布局**：未分组命令统一放到分组之后，带 `OTHER:/其他` 小标题
- 空项目判定改为"真实命令数为 0"（框架内置 `completion`/`__complete` 不再顶掉"暂无命令"提示）

### 测试
- 153 → **162 项断言**；新增补全可发现性 ×9

## v1.4.0 (2026-12) — flag 类型 / 持久 flag / Hooks / 补全
### 新增能力
| 能力 | API | 对应 cobra |
|---|---|---|
| bash 补全 | `--generate-completion`（隐藏 flag）+ 隐藏命令 `__complete` | `completion bash` |
| flag 类型 | `int` / `duration` / `count` / `slice`（逗号或重复累加） | pflag `IntVar/DurationVar/CountVar/StringSliceVar` |
| 持久 flag | `cli_register_persistent_flag <cmd> ...`（继承给所有子孙命令） | `PersistentFlags()` |
| 生命周期 hooks | `cli_set_hook <cmd> pre\|post <func>`（pre: root→cmd，post: cmd→root） | `PreRun/PostRun/PersistentPreRun` |
| 帮助分组顺序 | `cli_set_group_order <组1> <组2> ...` | `CommandGroup` 顺序 |

### 修复
- **符号链接安装坏掉**：生成的脚本用 `dirname "$0"` 定位 `commands/`，`ln -s` 到 `~/bin` 后找不到命令文件
  → 生成模板改为解析符号链接得到 `CLI_HOME`（`init` 与 `add` 生成的 source 行同步更新）
- **打包器**未识别 `${CLI_HOME}` 写法，且 `sed -E` 规范化在部分环境报 `unterminated s command`
  → 新增 `${CLI_HOME}` 分支；去掉有问题的 sed 规范化（内核本身能解析 `//` `../`）
- 隐藏 flag 判定只查 `${cmd}_${flag}`，导致 root 级隐藏 flag 在子命令帮助里仍然显示
- 空项目"暂无命令"提示被框架内置隐藏命令 `__complete` 顶掉
- 帮助分组原先按字母序反复输出同名组头 → 改为先归桶再输出，支持显式顺序

### 测试
- 104 → **153 项断言**；新增：flag 类型 ×7、持久 flag ×2、hooks ×6、补全 ×5、符号链接 ×4、分组顺序 ×1

## v1.3.0 (2026-12) — 对标 cobra 的常用能力
### 新增 API
| API | 说明 | 对应 cobra |
|---|---|---|
| `cli_register_alias <alias> <cmd>` | 命令别名（`cli d` == `cli deploy`），别名不出现在帮助中 | `Command.Aliases` |
| `cli_hide_command <cmd>` | 隐藏命令（可执行但不在帮助列出） | `Command.Hidden` |
| `cli_hide_flag <cmd> <flag>` | 隐藏 flag | `Flag.Hidden` |
| `cli_bind_env <cmd> <flag> <VAR>` | flag 环境变量绑定，优先级 **命令行 > 环境变量 > 默认值** | pflag/viper `BindEnv` |
| `cli_expect_args <cmd> <min> <max\|->` | 位置参数数量校验，失败 rc=2 | `Args: cobra.ExactArgs/RangeArgs` |
| `cli_mutually_exclusive <cmd> <组> <f1> <f2>` | 互斥 flag 组，冲突 rc=2 | `MarkFlagsMutuallyExclusive` |
| `cli_set_group <cmd> <组名>` | root 帮助按组展示命令 | `Command.Group` |
| `cli_deprecate <cmd> <msg>` | 命令弃用告警（v1.1.0 已有） | `Command.Deprecated` |

### 内部
- 新增 `_CLI_EXPLICIT` 记录命令行显式设置的 flag，保证环境变量不会覆盖用户输入。

## v1.2.7 (2026-12)
### 修复
- **无 `.sh` 后缀的主脚本（如 `bash-cli.sh init mycli`）下 `add <cmd>` 探测失败**
  → 命令文件生成但未 source，表现为"子命令不存在"。
  探测逻辑不再依赖扩展名：扫描当前目录所有文件，按 **shebang（bash/sh）+ 调用 `cli_run`** 判定，
  并继续排除框架自身/副本。
- `init` 目前不支持在子目录创建（source 路径与框架副本会错位），现在**明确报错并给出指引**
  （`cd 目标目录 && bash-cli.sh init mycli.sh`），而不是生成不可用的项目。

## v1.2.6 (2026-12)
### 修复
- **在项目目录内 `bash-cli.sh add user`（不带 `--main-script`）未能自动探测主脚本**
  → 命令文件生成了但没被 source，表现为"子命令不存在"。
  根因：`init` 会把框架副本 `bash-cli.sh` 拷入项目，而自动探测按 `cli_run "$@"` 匹配时
  把框架自身也算了进去（框架内含该模板文本）→ 报 "Multiple potential main scripts" 并跳过更新。
  现在探测会**排除 `bash-cli.sh` 及其副本**（按文件名与 `CLI_BASH_CLI_VERSION=` 特征判定）。

## v1.2.5 (2026-12)
### 修复
- **`bash-cli.sh --help` 看不到 `-V/--version`**：生成器帮助的通用 FLAGS 补齐 `-V, --version`，
  并在 AVAILABLE COMMANDS 中列出 `version` 子命令。
- **全新 `init` 后根帮助的 "AVAILABLE COMMANDS" 整块消失**（只有 root 命令时）：现在会显示
  标题并提示 `（暂无命令：用 bash-cli.sh add <name> --main-script <cli> 添加）`，
  避免被误认为"命令没生成/子命令不存在"。

## v1.2.4 (2026-12)
### 修复
- CI：`upgrade` 测试改为用框架绝对路径调用（此前假定 `bash-cli.sh` 在 PATH，CI 环境不存在）。

## v1.2.3 (2026-12)
### 新增
- **`bash-cli.sh upgrade [main-script]`**：刷新**已存在项目**里的框架副本（旧副本自动备份为
  `bash-cli.sh.bak.<时间戳>`）。解决"项目用的是创建时的旧框架，工具升级后项目仍带 bug"的问题。

### 修复
- **父命令缺失的子命令在根帮助中隐身**（`add user.add` 之后手动删了父命令、或旧版本创建的项目）：
  根帮助现在会兜底列出这类命令并标注 `(父命令缺失)`，不再完全不可见。

## v1.2.2 (2026-12)
### 修复
- **只 `add user.add` 时子命令"隐身"**：父命令未注册 → 根帮助不显示、`user --help` 报未知命令。
  现在 `add` 会**自动补建缺失的父命令**（占位父命令，运行即显示子命令帮助），并插入其 source 行。
- 父命令 source 行插入的判定改为"仅匹配非注释 `source` 行"——此前会被生成模板里的
  `# Example: source .../commands/user.sh` 示例注释误命中而跳过插入。

## v1.2.1 (2026-12)
### 修复
- **帮助输出泄漏字面量 `\033[0;36m`**：修 SC2059 时把颜色变量移入 `printf` 参数，而 `printf` 不解释参数中的转义。
  改为 **ANSI-C 引用**（颜色变量存真实 ESC 字节），`echo -e`/`printf '%s'` 两条路径均正确；新增 4 条回归断言。

### 新增
- **版本号机制**：`VERSION` 文件 → `build.sh` 注入 `CLI_BASH_CLI_VERSION`（产物可复现）。
- `bash-cli.sh --version` / `-V` / `version` 打印自身版本；生成器帮助顶部显示版本。
- 生成的项目支持自报版本：主脚本内 `CLI_TOOL_VERSION="0.1.0"` → `mycli --version` 输出
  `mycli.sh 0.1.0 (bash-cli 1.2.1)`；全局 `-V/--version` 出现在每个命令的 FLAGS 中。
- bundler 产物头部写入框架版本与时间戳。
- Release 流程校验 `tag == VERSION`，防止版本漂移。

## v1.2.0 (2026-12) — 企业级工程化
### 架构
- **源码模块化 + 构建拼接**：`src/*.sh` → `./build.sh` → `bash-cli.sh`（单文件分发产物，逐字节等价）。
  CI 增加 `build-check`：产物与 src 不同步即失败。开发期可读可测，分发期仍 `curl` 单文件即用。
- **退出码契约**：`CLI_EX_OK=0 / USAGE=2 / CONFIG=3 / RUNTIME=4 / INTERNAL=5`；所有用法错误统一 rc=2。

### 健壮性
- **原子写入**：bundler 输出改为 `mktemp` + `chmod` + `mv`，中断不留半成品。
- **性能**：消灭 `dirname`/`basename`/`sed` 子进程（外部命令调用 ~70 → ~10）；新增 `tests/bench.sh` 基准与 CI 门禁（阈值可配 `BENCH_LIMIT_MS`）。
- **NO_COLOR / CLI_PLAIN**：遵循 no-color.org，CI 截图/日志友好。
- `cli_reset()`：多次 `cli_run` 不串味；flag 索引查找 O(1)。

### 可观测性 / 弃用
- 全局 flag：`-v/--verbose`、`-q/--quiet`、`--trace`（`set -x`），`CLI_LOG_LEVEL` 0-3。
- `cli_deprecate <command> <msg>`：命令弃用告警。

### i18n
- 帮助标题/错误提示支持中英（`CLI_LANG=en` 或按 `LANG` 自动，缺省中文）。

### 工程基建
- **CI 矩阵**：ubuntu(bash5) / macOS(brew bash5) / **alpine(busybox 环境)** × 语法 + shellcheck(错误级阻塞) + 64 项测试 + bench + bundle 冒烟。
- **Release**：打 `v*` tag 自动产出 `bash-cli.sh` + `sha256` + `tar.gz`。
- **Golden-file 契约测试**：帮助输出快照（`GOLDEN_UPDATE=1` 更新）。
- 治理：`SECURITY.md`、`CONTRIBUTING.md`（要求只改 src + `git commit -s`）、Issue/PR 模板。
- **许可 GPL-3.0 → MIT**。

## v1.1.0 (2026-12)
### 修复
- **全局 flag 可出现在命令前后任意位置**：两遍解析重构（第一遍记录命令段下标，第二遍从 argv[0] 起完整扫描）。此前 `cli --verbose run ...` 会报 `Unknown flag`。
- **短 flag 支持 `-n=value`**，与长 flag `--name=value` 对齐。
- **新增 `cli help <command>`**，等价于 `<command> --help`。
- **未知命令不再静默**：输出 `Did you mean '<cmd>'?`（前缀/编辑距离≤2）；`CLI_STRICT=1` 时以 rc=1 失败。
- `shellcheck` 清理 27 项（错误 0 / 警告 0）；`BASH_VERSINFO` 数组判空修正；`mapfile` 替代命令替换数组；`printf` 格式串不再内嵌变量；`${var#$prefix}` 模式展开加引号。

### 新增
- **`cli_reset()`**：重置解析状态，支持同进程内多次 `cli_run`（测试/嵌套调用不串味）。`cli_run` 自动调用。
- **flag 索引**（`_CLI_FLAG_INDEX` / `_CLI_SHORT_INDEX`）：短 flag 查找由全表遍历降为 O(1)。
- **帮助宽度适配**：按 `COLUMNS`（默认 100，下限 40）折行描述文本。
- **测试套件** `tests/run-tests.sh`：56 项断言，零依赖；覆盖解析/帮助/错误/子命令/bundle 一致性/路径无关性/退出码透传。
- **CI**（GitHub Actions）：`bash -n` + `shellcheck(错误级阻塞)` + 56 项测试 + bundle 端到端冒烟。

### 文档
- 补 `cli_get_flag <flag-name>`（单参）与 `cli_get_global_flag` 签名。
- 明确 Bash 4+ 要求；macOS 自带 bash 3.2，需 `brew install bash`。

## v1.0.1
- 初始单文件框架：命令注册、多级子命令、flag（长/短/布尔/必填/默认）、自动帮助、生成器（init/add/bundle）。
