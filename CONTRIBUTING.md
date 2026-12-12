# 贡献指南

## 开发流程
1. **只改 `src/*.sh`**，不要手改 `bash-cli.sh`（它是构建产物）
2. 修改后运行：
   ```bash
   ./build.sh            # src/ → bash-cli.sh
   bash tests/run-tests.sh
   bash tests/bench.sh
   shellcheck --severity=error bash-cli.sh src/*.sh tests/*.sh build.sh
   ```
3. 帮助文本变更时更新快照：`GOLDEN_UPDATE=1 bash tests/run-tests.sh`
4. 提交信息遵循 Conventional Commits；变更需在 `CHANGELOG.md` 记一条

## 必需签名
提交须带 `Signed-off-by`（DCO）：`git commit -s`

## 代码约定
- Bash 4.0+；不使用 `eval`
- 新函数：`cli_*` 为公开 API，`_cli_*`/`_bundler_*` 为内部实现
- 错误路径必须返回明确退出码（见 `CLI_EX_*` 契约：0 ok / 2 usage / 3 config / 4 runtime / 5 internal）
- 面向用户输出遵循 `NO_COLOR` 与 `CLI_PLAIN=1`
