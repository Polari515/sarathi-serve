# 动态分块与提前降级组合实验

从已恢复的 Orin 消融分支出发。保持 QoServe 原有 deadline、混合优先级、动态批次预测器及 decode 优先机制，通过两个开关比较动态总 token 预算上限与降级后等待保护。等待从调度器实际降级时起算；达到阈值后提升到 prefill 队列前部，受保护请求按降级时间排序并保持优先级直至完成 prefill。已有 `drop` 标志保留，避免重复降级。该阈值规定优先级提升时机，在持续过载或无可用 prefill 预算时不能保证完成时间。

| 组别 | 总 token 上限 | Eager Relegation | 降级保护阈值 |
|---|---:|---|---:|
| full | 2552 | 开启 | 无 |
| cap1024 | 1024 | 开启 | 无 |
| cap1024_age30 | 1024 | 开启 | 30 秒 |
| age30 | 2552 | 开启 | 30 秒 |
| cap1024_age10 | 1024 | 开启 | 10 秒 |
| cap1024_no_relegate | 1024 | 关闭 | 无 |

Code 1.5 QPS，种子 43、42、44，每组 128 条请求。沿用 Llama-3-8B-Instruct FP16 DUMMY、单卡、8192 token 上限、原始 trace 和 QoS 定义。同一提交分别运行全部组别，对请求和到达序列配对，并核验实际批次大小、降级保护触发时间及请求最终是否至少开始 prefill。逐轮保存达标率、达标请求/秒、严格 QoS TTFT P50/P95/P99、首 token 超时和 token 间隔。结果根据该条件比较，其他负载需独立验证。

本机提交后通过 `deploy.ps1` 部署，在该部署目录中激活相同环境并链接已验证的 Orin 扩展后运行 `bash source/experiments/orin/run_chunk_relegation.sh`。输出位于部署目录内 `chunk_relegation/`，执行先做 8 请求预检。
