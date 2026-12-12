# Changelog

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
