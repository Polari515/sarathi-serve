# QoServe 在 Orin 上的代码和实验管理

## 仓库

- `origin` 是个人仓库 `https://github.com/Polari515/sarathi-serve.git`。
- `upstream` 是微软仓库 `https://github.com/microsoft/sarathi-serve.git`；本机禁用了向它推送。
- `niyama_asplos2026` 是原版 QoServe 加单 GPU Orin 运行适配的基准。`cc5ea5b07cd0dfc40029606f1f64dc7f6b86ecce` 是本次整理前的基准提交。
- `exp/orin-scheduler-ablation` 保存既往 Orin 上的动态预算上限、降级开关与跟踪实现。`exp/orin-dynamic-floor` 在其上保存动态预算下限实现。这些是历史实验源码的恢复快照，不代表新方法已验证或合并。
- 新机制从基准创建 `exp/<名称>` 分支；同一机制的参数对照使用同一代码提交与不同配置。组合实验应记录各项改动的来源。

从 `D:\Learning\LLM_Scheduler\sarathi-serve-niyama` 操作，例如：

```powershell
git status -sb
git switch niyama_asplos2026
git pull --ff-only origin niyama_asplos2026
git switch -c exp/my-scheduler
# 修改并验证后
git add <相关文件>
git commit -m "Describe the change"
git push -u origin exp/my-scheduler
```

## 离线部署

Windows 接入可访问 GitHub 和 Orin 的网络，在本机运行：

```powershell
cd D:\Learning\LLM_Scheduler\sarathi-serve-niyama
.\experiments\orin\deploy.ps1 -Name experiment_001 -Revision HEAD
```

脚本只打包指定的 Git 提交，在本机 `部署临时/QoServe_ORIN/transfers` 生成 tar，上传至 Orin 的 `~/ctl/QoServe_ORIN/deployments/<Name>/` 并核验 SHA-256。目录中 `COMMIT` 和 `ARCHIVE_SHA256` 记录来源。每次使用不同名称，已经存在的目标会保留并报错。中途失败时先检查对应目录，再选择新名称重试。工作区未提交的修改不会进入源码包。

源码包只包含 Git 跟踪文件，模型、trace、Conda 环境、编译扩展和实验日志仍使用已有的 Orin 资产。现有环境为 `~/ctl/QoServe_ORIN/env`。运行时先激活环境，再进入新部署的 `source` 目录，并确认 Python 导入路径指向该目录。当前环境有多个 Sarathi 安装，不能仅凭环境名判断实际加载的是哪个源码。

```bash
source ~/miniconda3/etc/profile.d/conda.sh
conda activate ~/ctl/QoServe_ORIN/env
cd ~/ctl/QoServe_ORIN/deployments/experiment_001/source
python -c 'import sarathi; print(sarathi.__file__)'
```

新源码目录需要与环境兼容的 aarch64/CUDA 编译扩展。当前已有扩展位于 `~/ctl/QoServe_ORIN/source/sarathi/*.so`，复用前应确认 Python ABI、PyTorch、CUDA 和源码接口兼容。已经验证相同 C++/CUDA 源码的情况下，可在新源码的 `sarathi/` 目录内创建指向这些现成扩展的符号链接。更改扩展源码或环境后应重新构建并验证。

当前环境可能把 Python 源码加载自新目录，却通过 editable 安装从 `~/ctl/Sarathi_ORIN/source-786d144` 加载扩展。检查时应同时打印 `sarathi.__file__` 和 `sarathi.activation_ops.__file__` 等扩展路径。实际运行使用明确的模型、trace 和输出路径。导入检查不能替代一次小规模推理验证。

## 实验记录与对照

每次实验在部署临时目录下保存独立结果及记录，至少写明：代码提交、源码和环境路径、修改开关、模型与真实或 DUMMY 权重、精度、trace 版本与筛选、请求规模、到达分布、随机种子、硬件状态、运行命令、指标定义和原始日志位置。每个对照使用相同请求 ID、输入输出长度、QoS 和到达间隔，并核查完整 token 记录。统计报告区分各轮值与跨轮中位数，达标率、每秒达标请求数和论文 goodput 的口径分别说明。

代码、可复用的脚本、配置和小型汇总可以提交到 GitHub。模型权重、完整 trace、环境、编译产物与大型原始日志留在本机或 Orin 的离线资源和部署目录。原始数据回传时保留路径和来源。实验得到的改动应先在本机整理成提交，再部署该提交以便结果可追溯。

既往代码和结果来自无 Git 元数据的 Orin 源码副本。历史实验日志无法证明其当时运行的是后来创建的 Git 提交。恢复快照对应整理时比对到的源码内容，逐项实验还需保留原有启动脚本、开关和日志作为证据。

既往实验位置见 [历史实验索引](历史实验索引.md)，新实验可使用 [实验记录模板](实验记录模板.md)。

`legacy/` 归档此前实际使用的脚本，保留原有硬编码路径和目录依赖，供查看历史实验，不应直接用于新部署。`results/` 包含 Sarathi 对照汇总与高负载消融的逐轮轻量汇总。原始日志、逐请求数据和其他脚本仍在历史索引列出的部署目录。
