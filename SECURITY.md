# 安全策略

## 报告漏洞
请**不要**通过公开 Issue 报告安全问题。请发邮件至仓库维护者（见 GitHub 个人主页），
或在 GitHub 上使用 **Private vulnerability reporting**（Security → Report a vulnerability）。

- 首次响应：7 天内
- 修复版本：视严重度，critical 48 小时内给出缓解方案

## 支持版本
| 版本 | 支持 |
|---|---|
| 1.1.x | ✅ |
| < 1.1 | ❌ 建议升级 |

## 设计层面的安全约定
- **不使用 `eval`**（CI 强制 shellcheck 检查）
- flag 值不参与命令拼接，不 `eval` 执行
- 打包/生成文件采用 **mktemp + mv 原子写**，中断不留半成品
- 未知命令默认仅告警；脚本化场景建议 `CLI_STRICT=1`
