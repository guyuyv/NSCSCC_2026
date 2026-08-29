# 第十届龙芯杯个人赛 LoongArch CPU

本仓库用于开源本人参加第十届全国大学生计算机系统能力大赛 CPU 设计赛（龙芯杯）个人赛所完成的 LoongArch CPU 设计，包含处理器 RTL、Vivado 工程以及决赛使用的汇编程序。

## 项目简介

处理器采用 32 位 LoongArch 架构，整体为单发射、顺序执行的解耦流水结构。按主执行路径的固定时序边界，可概括为六个处理阶段：取指（IF）、译码（ID）、操作数准备（RR）、执行（EX）、访存（MEM）和写回（WB）。取指端另设 4 项 FetchFIFO 作为弹性缓冲，同时实现 ICache、DCache、分支预测、数据前递、冒险检测和有序 Store Buffer，支持异步 SRAM 的握手访问与流水停顿，最终实现主频为 133 MHz。

## 比赛成绩

获得 2026 年第十届全国大学生计算机系统能力大赛 CPU 设计赛个人赛全国二等奖。

初赛性能测试总运行时间为 345 ms。
决赛题目为二值点积，采用软件解法（见 asm/）：

```text
32 - 2 * popcount(A ^ B)
```

最终决赛成绩为 263 ms。

## 仓库结构

```text
.
├── asm          # 决赛答题使用的 LoongArch 汇编程序
├── README.md    # 项目说明
├── run_vivado   # Vivado 工程、约束和构建脚本
└── src          # CPU / SoC RTL 源代码
```

## 联系方式

如对处理器设计或本项目有任何问题，欢迎交流。

[WHU:徐光远](mailto:guangyuanxu@whu.edu.cn)
