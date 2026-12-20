---
title: "从 Unity 6.6 升级至 Unity 6.7 LTS 的平台迁移与基础设施影响深度分析"
date: 2026-12-21 02:30:00 +0700
categories: [Game Development, Unity]
tags: [unity, unity6, unity67-lts, migration, urp, ecs, netcode, ui-toolkit, iap, devops]
description: "深度解析从 Unity 6.6 升级至 Unity 6.7 LTS（6000.7.1f1）：核心包整合、Package Security Policy、URP 17.7、Unified Upscaling、Surface Cache GI、ECS/Netcode 7.x、Windows 动态 CRT、IAP 5 与回归审计。"
lang: zh-CN
translation_id: unity-6-6-to-6-7-lts-migration-infrastructure-impacts
---

本文为截至 2026 年 12 月 21 日的深度技术分析报告，承接从 Unity 6.5 升级至 6.6（`6000.6.12f1`）的迁移路线，进一步覆盖基于 Mono 虚拟机的最后一个长期支持版本——Unity 6.7 LTS（`6000.7.0f1` 及补丁版本 `6000.7.1f1`）。

| 指标 / 里程碑 | 状态（2026 年 12 月 21 日） |
| :---- | :---- |
| `6000.7.1f1` | 最新补丁版本（2026 年 12 月 17 日） |
| 2028 年 12 月 9 日 | 标准支持结束（Enterprise 至 2029 年） |
| `6000.6` EOL | 自 2026 年 12 月 9 日起停止安全支持 |
| `7000.0.0b2` | Unity 7.0 已进入 Public Beta |

如果说从 Unity 6.5 迁移至 6.6 扮演了中转站的角色，用于清理原生内存分配器、字典序列化与托管代码解耦层面的瓶颈，那么从 **Unity 6.6（`6000.6.12f1`）迈向 Unity 6.7 LTS（`6000.7`）** 则是整个 Unity 6 世代在生态全面转向 Unity 7.0 CoreCLR 时代前的最终基础设施收口节点[^1][^2]。Unity 6.7 LTS 于 12 月 4 日公布、12 月 9 日发布正式版（GA）构建 `6000.7.0f1`，并于 2026 年 12 月 17 日收到首个补丁 `6000.7.1f1`；它是最后一个在 Mono 虚拟机上运行编辑器的长期支持分支，Personal/Pro 计划的安全补丁支持持续至 2028 年 12 月 9 日，Enterprise/Industry 计划持续至 2029 年 12 月 9 日[^3][^4][^2]。

在技术层面，从 6.6 升级至 6.7 LTS 并不止于将大量过时警告升级为硬编译错误（例如 Entities 的 Managed Components 与多回放 ECB、彻底移除 40 余个 `Unity.Hierarchy` API、移除 Playables Delay、清理 25+ 个遗留 uGUI/TMP API，以及锁定 Android 上 `com.unity3d.player` Java 类的内部访问权限）[^5][^3]。该版本还带来了深远的基础设施变革：Windows 端改为动态链接 Visual C++ 运行时（`vcruntime140.dll`），默认强制启用 `PackageManager.policy` 包安全策略，将 `com.unity.inputsystem` 纳入锁版本核心包但反向将 Netcode for Entities 拆出内核为独立的 **Unity Netcode 7.x** 包，默认内置 **IAP 5**（会导致未迁移的 IAP 4 项目直接构建失败），在 URP 17.7 上推出 **Unified Upscaling Framework** 与 **Surface Cache GI**，同时恰逢 Unity DevOps Build Automation V1 API 于 2026 年 12 月 21 日左右正式关闭[^5][^6][^7][^8]。

然而，截至 2026 年 12 月 21 日的实测审计数据显示，早期稳定性仍存在诸多需严密控制的风险。尽管补丁 `6000.7.1f1` 已及时修复了 API Updater 导致程序集损坏（`UUM-164419`）和 Content Directory 场景内存泄漏（`UUM-161067`）问题，6.7 分支仍存在多个尚未修复的严重缺陷：Accelerator V2 在 CI `-batchmode` 模式下无法工作（`UUM-165903`）、Addressables 在启用 Optimize Mesh Data 时误删网格顶点数据（`UUM-167223`）、Content Directory 关闭编辑器时不报崩溃（`UUM-166252`）、单脚本编译耗时飙升与资源导入器卡死反馈，以及致命回归——**Unified Upscaling Framework 不支持 XR**（`IN-162564`）[^4][^9]。因此，对于仍停留在 `6000.6.12f1`（已于 2026 年 12 月 9 日停止支持）的工作室，我们的战略建议是：**立即基于 `6000.7.1f1` 启动试点分支以完整处理破坏性变更，但等待 `6000.7.2f1+`（2027 年第一季度）后再推进大规模生产迁移**；至于依赖超分辨率（upscaling）的 PCVR/XR 项目，则应继续锚定 Unity 6.3 LTS[^2][^9]。

## **1. 支持生命周期、核心包整合与包安全策略**

仅在 2026 年 12 月中旬的两周内，Unity 的产品生命周期格局便迎来了关键转折。在 2026 年 12 月 13–15 日编制 6.5 升 6.6 报告时，Unity 7.0 仍处于 Public Alpha（`7000.0.0a23`）阶段，Unity 6.7 LTS 也才刚发布首个版本 `6000.7.0f1`。而截至 2026 年 12 月 21 日，**Unity 7.0 已正式步入 Public Beta 阶段**，接连发布了 `7000.0.0b1`（12 月 14 日）和 `7000.0.0b2`（12 月 17 日），目标在 2027 年初正式发布，届时将彻底移除 Mono 编辑器及桌面端/Android 端的 Mono Player，全面运行于纯粹的 CoreCLR、.NET 10 和 C# 14 之上[^10][^11][^1]。与此同时，Unity 6.6（`6000.6.12f1`）已于 2026 年 12 月 9 日终止安全支持生命周期，使 Unity 6.7 LTS 成为越过 6.3 LTS 节点的项目唯一可选的长期停靠港[^2]。

![对比 2024 年至 2030 年各 Unity 分支支持生命周期的甘特图](/assets/img/posts/2026-12-21/unity-6-7-lts-support-lifecycle-gantt-en.png){: .shadow .rounded-10 }
_图 1：Unity 6.7 LTS 将 Mono 支持生命周期延续至 2029 年底，而 6.6 分支的安全支持已告终止。发布里程碑与安全支持承诺统计截至 2026 年 12 月 21 日[^2][^4][^11]。_

### **1.1 核心包整合（Core Consolidation）与 Netcode 的反向拆分**

Unity 6.7 LTS 完成了此前从 6.6 延期的多项核心包整合任务，同时对多人联机板块进行了一次引人注目的反向架构调整。将项目从 6.6 升级至 6.7 时，团队需立即更新 `Packages/manifest.json`{: .filepath} 中以下战略包组的依赖管理方式：

| 包 / 模块 | Unity 6.7 LTS 中的结构变化 | 基础设施影响与修复措施 |
| :---- | :---- | :---- |
| `com.unity.inputsystem` | 转为随编辑器打包的**锁定版本核心包（Core Package）**[^3][^12]。 | 无法脱离编辑器版本独立升级 Input System（registry/GitHub 上的 `1.20.x` 分支仅继续为 Unity ≤ 6.6 提供修复补丁）。由模板创建的项目自带该包，但空项目（Empty）需在 Package Manager 中自行安装[^12][^13]。 |
| `com.unity.collections` | 并入内核模块 `ManagedKernelModule`；UPM 包仅保留为类型转发器（*typeforwarders*）[^3]。 | `UNITY_DOTS_DEBUG` 符号**不再控制 Player 中针对 `Native*` 与 `Unsafe*` 的额外安全检查**（仅仍作用于 Entities 中的多项检查）；必须改用 Managed Code Variant 的 Checked 或 Debug 变体[^3]。 |
| `com.unity.charactercontroller` | 直接嵌入为与编辑器版本同步的核心包[^3][^14]。 | 若项目此前引用了独立包，需从 `manifest.json`{: .filepath} 中移除旧的手动版本约束，随 6.7 LTS 编辑器同步生命周期[^14]。 |
| Netcode for Entities（`com.unity.netcode`） | **从内核反向拆出**，自 `7.0.0` 起恢复为独立包（于 `7.2.0` 更名为 Unity Netcode）[^3][^6]。 | 与核心整合趋势相反，团队可脱离编辑器周期更快获取 Netcode 更新（目前已发布 `7.2.0`/`7.3.0`），但必须承担命名空间及 `NetcodeWorld` 的破坏性变更[^6][^15]。 |
| 新增与弃用包 | 新增 `com.unity.external-dependency-manager@2.2.0`、`com.unity.pipeline@1.0.1` 及内置 Localization 与 Smart Strings 模块；弃用 `com.unity.analytics`、`com.unity.connect.share` 与 Oculus XR[^3]。 | 从 `com.unity.analytics` 迁移至 `com.unity.services.analytics`；使用 Web 构建配置中的 *Publish to Play* 替代 WebGL Publisher；从 3D URP 默认模板移除 Visual Scripting，加快编辑器启动速度[^3]。 |

### **1.2 基于 Unity Core Standards 的包安全设置（Package Security Settings）**

如果说 Unity 6.6 仅停留在允许为 `.unitypackage` 文件和 UPM `.tgz` 包进行数字签名的阶段，那么 Unity 6.7 LTS 则正式通过 `ProjectSettings/PackageManager.policy`{: .filepath} 文件（首次打开项目时自动生成，且必须提交至版本控制系统）启用了**项目级包安全强制策略**[^5][^16]。系统依据三项标准评估每个包：签名状态（有效、无效或缺失）、签名组织以及安装来源（Unity registry、scoped registry、Asset Store、本地 tarball 或按名称安装）[^17]。

*Edit > Project Settings > Package Manager* 中的默认级别对新项目和从旧版升级至 6.7 的项目均生效，设置为 **“Accept packages from Unity, Asset Store, or my organizations”**——直接拦截所有缺乏有效签名或来自外部组织来源的新包[^16][^17]。对于从 6.6 升级的项目，此前已安装的包不会被立即卸载，但在打开编辑器时会标记警告；拦截策略仅适用于升级后新安装的包[^17]。另外两个更宽松的选项分别是 *Accept all signed packages*（针对外部组织已签名包弹出“Install Anyway”警告，仍拦截未签名包）和 *Accept any package*（仅建议用于实验测试）[^17]。为支撑企业基础设施和 CI，Unity 6.7 新增了命令行参数 `-packageSecurityPolicy`、用于签名 Git 来源包的 `upmSign` 标志、面向内部隔离网络的 *Closed Network* 选项（附带 `6000.7.1f1` 补丁，允许在封闭网络内导出未签名 UPM 包），并完成了 Windows 编辑器中全部源码/分析器 DLL 的数字签名，以避免被 Windows Smart App Control 拦截（`UUM-162390`、`UUM-163628`）[^3][^4]。

## **2. 运行时架构、C# 编译、序列化与 Project Auditor**

Unity 6.7 LTS 为编辑器保留了 **Mono 虚拟机与 .NET Standard 2.1 / C# 9 API 表面**，以确保在研商业项目的稳定性，同时深层嵌入了通向 Unity 7.0 的过渡基础设施[^3][^18]。`6000.7.0f1` 将编辑器自带的 .NET SDK 升级至 **.NET 10**（移除旧版 `NetCoreRuntime`，将 Bug Reporter 升级至 `.NET 10.0.14`），在 Project Settings 中新增 **MSBuild script compilation pipeline** 选项，并开放面向 Windows、macOS 与 Linux 的实验性 **CoreCLR Player** 构建（基于 **.NET 10.0.15** 运行时，已修复 `CVE-2026-50524`、`CVE-2026-50528`、`CVE-2026-57108`、`CVE-2026-62901` 四个安全漏洞），以及基于 .NET 10 BCL 的实验性 iOS IL2CPP 选项[^3]。一项微小但对自动化测试极其实用的改进是：编辑器和 Player 二进制文件如今均会导出名为 `UnityScriptingBackend`（取值 `IL2CPP`、`CoreCLR` 或 `Mono`）的 C 符号，方便 CI 脚本仅凭 `nm` 或 `dumpbin /exports` 即可准确校验脚本后端[^14]。

在编译生命周期管理层，**Fast Enter Play Mode（Reload Scene Only）** 现已扩展为默认应用于通过 `-createProject` 命令行、脚本代码创建或缺失 `EditorSettings.asset`{: .filepath} 的项目（从 6.6 升级的项目仍保留原有设置）[^3]。预处理器符号 `UNITY_64` 与 `DEVELOPMENT_BUILD` 在 6.7 LTS 中继续保持弃用状态，留出窗口供团队彻底迁移至 **Managed Code Variants**（Debug、Checked、Instrumented、Release），随后它们将在 **Unity 7.0 Beta 中被彻底停止定义**（`7000.0.0b1` 同时彻底移除了 `BuildOptions.ForceEnableAssertions`、`ScriptCompilationOptions.DevelopmentBuild`、`ContentBuildFlags.DevelopmentBuild`，并将 `CoreBuildData.developmentBuild` 升级为硬编译错误）[^19][^10]。

### **2.1 放宽 Dictionary 序列化约束与升级 Unity Linker**

`Dictionary<TKey, TValue>` 的原生序列化系统（依然保持强制标注 `[SerializeField]` 以及禁止直接在字典字段上挂载 `[SerializeReference]` 的机制）在 Unity 6.7 LTS 中迎来了一项颇有价值的架构升级：**解除了在结构体键和值内部使用 `[SerializeReference]` 的限制**[^20][^3]。在 Unity 6.6 中，若作为键的结构体或类包含多态 `[SerializeReference]` 字段，会触发 `UAC1019`/`UAC1020` 错误；而在 Unity 6.7 中，类/结构体键以及结构体值均允许直接或在继承图中嵌套包含 `[SerializeReference]`[^3]。字典 Inspector 还为被跳过的重复键条目增加了 *Select First* / *Select All* 按钮（`UUM-151199`）；通用序列化器则修复了多对象 `[SerializeReference]` 列表重排时的崩溃（`UUM-161455`）、深层嵌套引用链的栈溢出（`UUM-159032`），以及 `6000.7.1f1` 中结构体↔类切换时 `EditorJsonUtility.FromJsonOverwrite` 的崩溃问题[^3][^4]。在 Unity Linker（代码裁剪）方面，6.7 新增了对 `link.attributes.xml`{: .filepath} 和 `link.substitutions.xml`{: .filepath} 的自动扫描机制，遵循与 `link.xml`{: .filepath} 相同的约定（`UUM-161610`）[^3]。

### **2.2 Project Auditor 6.7：CoreCLR 桥梁、URP 向导与 API 变更**

Project Auditor 重新设计了首页，成为 Unity 6.7 LTS 官方的迁移审计中枢，新增了 **Migrate to CoreCLR** 视图（在升向 Unity 7.0 前对依赖 Mono 的行为进行严重度分级）、**Migrate to URP** 向导、在线包版本数据库（`UUM-162500`）、按 Issue ID 屏蔽警告功能，以及 `List` 比较中的结构体装箱（boxing）检测[^3][^1]。编写自定义审计规则的团队需更新两处破坏性变更：`com.unity.project-auditor-rules` 包最低需升级至 **2.0.0**（移除了手动启停 Roslyn 的选项），并且枚举值 `IssueCategory.FirstCustomCategory` 已被删除（迁移至 `IssueCategoryExtensions` 的静态字段）[^3]。补丁 `6000.7.1f1` 还修复了开启 MSBuild 并在 `csc.rsp`{: .filepath} 中配置 `-warnaserror+` 时 Project Auditor 将编译器警告误报为错误的问题（`UUM-163174`），同时新增了针对 `VisualEffectAssets` 的网格 Read/Write 标志检查（`UUM-161609`）[^4]。

## **3. 图形管线重塑：URP/HDRP 17.7、Unified Upscaling Framework 与光照系统**

围绕 URP 统一图形管线的战略在 Unity 6.7 LTS（URP/HDRP 17.7）迎来了 Unity 6 周期内最大的一次跃升。尽管 **Built-in Render Pipeline（BiRP）** 已自 6.5 起弃用，但 Unity 仍承诺在整个 Unity 6.7 LTS 生命周期内提供完整的维护与错误修复支持（彻底移除的时间点仍未锁定，将视社区反馈而定）；而 **HDRP 17.7** 则维持稳定维护模式，并重点支持 Nintendo Switch 2[^21][^22]。为消除从 BiRP 迁移至 URP 时的光照鸿沟，Unity 6.7 在 *Project Settings > Graphics > URP > Lighting* 中新增了全局设置 **Light Falloff Mode = Quadratic**，使实时与烘焙的点光源/聚光灯都能匹配 BiRP 的光强衰减曲线，而无需重新布光整个场景[^14][^23]。

与此同时，6.7 升级文档正式将四项大型图形特性（及静态合批默认项）标记为过时：`PlayerSettings.gpuSkinning` 被弃用并由 `PlayerSettings.meshDeformation`（`MeshDeformation.CPU` 或 `MeshDeformation.GPUBatched`）取代；**Baked Occlusion Culling** 在新建项目中被隐藏（升级项目保留原有数据）；**Enlighten Realtime GI** 进入最后一个支持版本，并在 `DynamicGI`、`LightingSettings.realtimeGI` 和 `UpdateGIMaterials` 上触发编译器警告；**Surface Shaders** 正式标记为过时；此外，为兼容 Surface Cache GI，所有新建 URP/HDRP 项目默认关闭 **Static Batching**[^5][^3]。团队还需明确区分属于 **Unity 7.0 Beta**（不包含在 6.7 LTS 中）的特性，包括 URP 的 π 归一化光照修正、16/32 位阴影贴图深度切换、PCSS、Persistent Constant Buffer，以及彻底移除 Progressive CPU Lightmapper[^24]。

### **3.1 URP 17.7 特性突破、Shader Graph 与动态分支（Dynamic Branching）**

URP 17.7 凭借六项核心升级大幅缩小了与 HDRP 的画质差距：**Tile-Only Mode** 扩展至 Deferred 与 Deferred+ 路径（含 XR），将完整的 G-buffer 与光照 Pass 保留在片上内存中；通过 Renderer Feature 和 Volume 覆盖集成 **Screen Space Reflections（SSR）**；**Ground Truth Ambient Occlusion（GTAO）** 成为新的默认环境光遮蔽算法（配置迁移至 Volume 覆盖，具备计算着色器路径与光栅化回退）；**AgX Tone Mapping**；**Fixed Exposure**，方便直接将 HDRP 中制作的光照搬入 URP 而不会被 HDR > 1 截断；以及新项目默认的阴影 **Slope-Scale Depth Bias**[^14]。URP 同时引入自动跳过机制——当 Camera Culling Mask 与 Renderer Layer Mask 的交集为空时跳过阴影/预渲染 Pass 以减轻 CPU 负载；在 Unity CLI 中新增 `unity command render_graph` 命令以实现 Render Graph 自动化审计；并在 Android 与 Windows 的 Vulkan 后端上推出 **Unity Graphics Kernel（UGK）** 早期实验版本[^14][^23]。

在着色器编译层面，**DXC** 依然仅在 **Windows + DirectX 12** 上达到生产就绪标准（Vulkan 与 Metal 仍为实验状态，且同时开启 DX11 + DX12 仍会触发 FXC + DXC 双重编译）[^25]。对构建基础设施收益最显著的变更来自 URP 对 **Dynamic Branching** 的扩展（新增覆盖光照贴图、阴影与法线贴图），搭配 Graphics Settings/Build Profiles 中的全局 **Fast Build** 开关，可自动将关键字转换为动态分支，将干净构建（clean build）耗时削减 **30% 至 70%**（在 Unity 内部 URP 测试项目中，变体数从约 65,000 降至约 20,000，构建时间从 43 分钟骤降至 18 分钟，代价是存在需在目标设备上重新测量的轻微 GPU 运行时开销）[^14][^24]。Shader Graph 则在 Graph Inspector 中直接新增了 Override Stencil、Override Depth 与 Write Color，免去手写 ShaderLab 的麻烦；**GPU Resident Drawer（GRD）** 分析体系也迎来四层工具套件：Profiler Rendering 模块、Frame Debugger 中的 `GRD Exclusion Cause` 属性、Rendering Debugger 中的 *Batching Type* 着色视图，以及 Rendering Statistics 中的实时统计项[^14]。

![对比 Unity 在 6.7 LTS 上公布的各项开销削减百分比的横向柱状图](/assets/img/posts/2026-12-21/unity-6-7-lts-build-memory-reductions-en.png){: .shadow .rounded-10 }
_图 2：Dynamic Branching 与内核优化在 Unity 6.7 LTS 上削减了 28.5% 至 70% 的构建、包体与内存开销。汇总自 Unity 官方为 6.7 LTS 公布的内部基准测试数据：URP 着色器变体样本（约 65,000 → 约 20,000）与构建耗时（43 分钟 → 18 分钟）取自内部测试项目；UI Toolkit 对比 Windows 编辑器上的 Unity 6.3；Web 数据为多款移动设备的平均值（无 LTO 时帧时间 +5.25%，有 LTO 时 +6.19%）[^14][^26][^24]。_

### **3.2 Unified Upscaling Framework（IUpscaler）与致命的 XR 瓶颈**

Unity 6.7 LTS 最受期待的新特性之一是位于 SRP Core 中的 **Unified Upscaling Framework**，它通过统一的 `IUpscaler` 接口及 **Upscaler Priority List** 标准化了各类超分辨率方案[^27]。项目无需再针对不同管线编写独立集成代码，只需从 *Package Manager > Built-in* 安装超分包并排列优先级（例如 DLSS 4.5 → FSR 3/4 → MetalFX → STP）；运行时引擎会自动选用首个与硬件兼容的超分器，也允许玩家在设置界面自行切换[^27][^21]。需注意官方文档存在一处细微不一致：分辨率缩放参考表标注为 DLSS 4 Super Resolution，而 *What's New 6.7* 与发布博客写的是 DLSS 4.5（Intel XeSS 虽在社区讨论中被提及，但尚未列入官方支持表格）[^21][^14][^27]。

> **PCVR / XR 项目高危警告：** Unity 6.7 LTS 的 Unified Upscaling Framework **不支持 XR**。在 URP 6.7 的 XR 设备上启用超分辨率会导致右眼无法渲染，且 Unity QA 团队已以 *“by design”* 为由关闭了该缺陷报告（后续追踪编号 `IN-162564`）[^9]。这一架构变更同时破坏了内置的 STP（在 6.3 URP 上运行稳定）以及 TND Upscaler 等第三方 Asset Store 超分插件[^9]。此外，该新框架目前**尚不支持 Frame Generation**，**不会在构建时自动裁剪未使用的超分包**（需手动卸载包以缩减包体），且 STP 仍与 Dynamic Resolution 不兼容[^27][^21]。
{: .prompt-danger }

### **3.3 Surface Cache GI、Unity Compute Light Baker 与降噪器状态**

为逐步替代已弃用的 Enlighten Realtime GI，URP 6.7 LTS 推出了 **Surface Cache GI**——一种基于计算着色器的实时漫反射间接光照方案（在硬件支持时自动利用硬件光线追踪）[^28]。部署 Surface Cache GI 需满足四个强制条件：添加对应的 Renderer Feature 与 Volume 覆盖、**关闭 Static Batching**，以及在 Graphics Settings 中将 `Default Mesh Buffer Target` 设为 `Raw`（允许计算着色器直接读取 GPU 缓冲区，无需逐网格开启 CPU Read/Write）[^28][^14]。然而，该技术显存占用巨大，会忽略 Alpha 裁剪（树叶会像实心块体一样遮挡并反弹光线），不会出现在 Reflection Probes 中，且在 URP `17.7.0` 首发版本上已出现 `D3D12` 显存无限增长崩溃报告（在 24 GB 的 RTX 3090 显卡上飙升至 72 GB）[^28][^29]。与此同时，`6000.7.1f1` 已修复 Surface Cache GI 在单面几何体下出现暗斑的问题（`UUM-163517`）[^4]。

在烘焙光照方面，**Unity Compute Light Baker** 仍保持可选启用（opt-in，仅限 URP/HDRP）状态，且存在三项已知限制：计算模拟模式下速度慢于 Progressive GPU、多卡环境下无法指定特定 GPU，以及缺乏交互式预览[^30]。**Progressive CPU Lightmapper** 继续保留过时标签（将在 Unity 7.0 彻底移除），而全新的 **Runtime Light Probes API** 允许在运行时完全通过代码为程序化生成世界创建并注册 `LightProbes`[^14][^23]。关于降噪器，尽管部分沿袭自 6.5 的旧文档曾写明 OptiX 将在 6.7 移除，但核对 `6000.7` 官方 API 参考可确认 `LightingSettings.DenoiserType.Optix` **仍以过时（obsolete）状态保留**，预计延至 Unity 7.0 才彻底撤下，建议团队提前切换至 OpenImage Denoiser（OIDN）[^31][^32]。

## **4. ECS/DOTS 6.7、Unity.Hierarchy API 清理与 Unity Netcode 7.x 架构**

不同于从 6.5 升至 6.6 时仅对 DOTS 托管组件发出警告，Unity 6.7 LTS 是对 `com.unity.entities` 与 `Unity.Hierarchy` 中诸多遗留架构模式**彻底断舍离**的节点，同时也见证了 Unity 联机生态三年来最大规模的重组[^5][^6]。关于 6.7 发售日后社区和 Unity 员工的一项重要勘误：发布博客草稿中曾出现的口号 *“ECS for All — 每个 GameObject 如今都是一个 Entity”* 已被**正式撤回**，因为该特性尚未准备好进入 6.7 LTS[^26][^33]。

### **4.1 Entities 6.7.0：Managed Components、ECB 与 PostLoad 升级为硬编译错误**

所有在 6.6 中被标记为过时的 **Managed Components**（class `IComponentData`）读写 API，现已在 `com.unity.entities` `6.7.0` 中正式升级为**硬编译错误**[^34]。编译器与源码生成器将通过三个错误码拦截构建：`CS0619`（调用 `EntityManager.GetComponentObject`、`GetSharedComponentManaged`、`Baker.AddComponentObject`、`SystemAPI.ManagedAPI`）、`CS8377`（向要求非托管类型的泛型 API 如 `SystemAPI.Query<T>` 传入托管类型），以及 `SGJE0025`（`IJobEntity` 的 `Execute` 参数包含托管组件）[^34]。仅包含托管字段的 `ISharedComponentData` 结构体目前仍暂止于 `EA0017` 警告级别[^34]。所有指向 `UnityEngine.Object` 的引用必须改用 `UnityObjectRef<T>`，SubScene 实体切换为非托管组件 `SubSceneReference`（通过 `SubSceneReference.SubScene.Value` 读取），伴生组件（Light、AudioSource）则在主线程改用 `EntityManager.GetCompanion<T>`[^5][^34]。

另有三项 Entities 变更同步转为硬编译错误：移除了 `EntityCommandBuffer` 的多次回放模式（`PlaybackPolicy.MultiPlayback`，每次回放须重新录制 ECB）；`PostLoadCommandBuffer` 被 `SceneSystem.LoadParameters` 或 `RequestSceneLoaded.ImportEntity` 中的 `ImportEntity` 字段替代；`SubScene.HierarchyColor` 被移除[^5][^34]。此外，由于 Entity 内存对齐调整为 8 字节，Entities 序列化文件格式升级了 `CurrentFileFormatVersion`，迫使项目在 6.7 中打开后**重建全部 SubScene 缓存**[^3]。工具链升级方面，6.7 在 Scene View 中新增 `id=` 过滤器与 `F` 键聚焦实体快捷键；将 Memory Profiler 筛选语法改为 `t:`/`w:`/`entities>100`；允许通过 *Memory Settings* 或 CLI 配置 Archetype 与 Query Allocator 内存预算（默认每 World 16 MB）；同时弃用了 Write Groups（`[WriteGroup]`，改用标签组件配合 `WithNone<T>()`）及 `UnityEngine.Experimental.AI` 命名空间（迁移至 `Unity.AI.Navigation.LowLevel` 下的 `NavWorld` + `NavQueryBuffer`）[^14][^5]。

### **4.2 彻底移除 40+ 个 Unity.Hierarchy API 与下一轮编译错误浪潮**

`Unity.Hierarchy` 命名空间严格执行了两阶段淘汰路线：所有在 Unity 6.6 中曾报编译错误的 40 余个 API——包括 `HierarchyWindow.InitializingView`（替换为 `BindView`/`UnbindView`）、`HierarchyViewModel` 的整个 `*AllFlags`/`*AnyFlags` 方法族与 `bool recurse` 重载、`RegisterNodeTypeHandler`/`UnregisterNodeTypeHandler`、`HierarchyNodeTypeHandlerBase` 接收 `Hierarchy` 的构造函数及 `Dispose`/`ChangesPending`/`IntegrateChanges`，以及 `HierarchyFlattenedNodeChildren` 与 `HierarchyViewNodesEnumerable`——现已**从源码中彻底删除**（编译器不再给出替代建议）[^5]。与此同时，6.6 中尚处于警告级别的 API 现已升级为**硬编译错误**：`HierarchyExtensions.GetEntityId`/`GetEntityIds`/`GetNode`/`GetNodes`（迁至 `Hierarchy` 类上的对应方法）、`Hierarchy.GetHashCode(node)` 与 `GetNodeHashCode`（改为重写 `GetUIDInfo`/`WriteUIDs`/`ReadUIDs`），以及 `HierarchySearchFilter.NumValue`（改为 `string` 类型的 `Value`）[^5]。作为补偿，6.7 的 Hierarchy 窗口为损坏的 Prefab 增加红色图标、为缺失首个脚本的 GameObject 增加灰暗图标、在搜索框内直接显示结果计数，并新增 *Update Time Budget* 更新时间预算选项（默认 0.5 ms）[^14]。

![对比 Unity 6.6、Unity 6.7 LTS 与 Unity 7.0 Beta 三列中 API 破坏程度升级的矩阵图](/assets/img/posts/2026-12-21/unity-6-7-lts-breaking-api-escalation-matrix-en.png){: .shadow .rounded-10 }
_图 3：API 破坏性升级路线将 6.6 中的大批警告在 Unity 6.7 LTS 推进为硬编译错误。对比七组结构性破坏变更在 Unity 6.6、Unity 6.7 LTS 与 Unity 7.0 Beta 之间的严重程度[^5][^3][^10]。_

### **4.3 联机生态重构：Unity Netcode 7.x（GhostObjects）、NGO 3.x 与 Transport 7.0**

一处极易引起版本号混淆的重大结构变动在于：自 `6000.7.0b1` 起，**Netcode for Entities** 脱离核心内置包队列，回归独立包模式并直接从 **7.0.0** 起步，随后在 `7.2.0`（2026 年 11 月 5 日；现已更新至 `7.3.0`）正式更名为 **Unity Netcode**[^6][^15]。升至 `7.0.0` 带来三项需仔细排查的破坏性变更：所有操作 Netcode World 的 API 将参数/返回类型由 `World` 改为 **`NetcodeWorld`**（需手动修改返回类型及 `List<World>`）；大小写规范化 `NetCode` → `Netcode`，并将 `NetworkTime`/`NetworkTimeSystem` 迁至 `Unity.Netcode.NetcodeTime`——**隐藏陷阱**在于 Entities 会在缺乏 `UpdateBefore`/`UpdateAfter` 时对系统全名取哈希来决定执行顺序，更改命名空间可能静默打乱预测系统的更新次序；此外，`AutoConnectPort` 默认变为非零值，*Single-World Host Mode* 成为默认模式[^6][^5]。最大亮点在于 `7.2.0` 正式发布了 **GhostObjects**（`GhostBehaviour`、`PredictionUpdate()`、`PredictionPhysicsUpdate()`），结合 6.7 物理内核对 `Rigidbody` 回滚的改进，将客户端预测与延迟补偿直接带入了 GameObject 工作流[^15]。

在 **Netcode for GameObjects（NGO）** 分支，`3.0.0`（自 `6000.7.0b3` 起默认预置在 manifest 中；仅支持 Unity 6.7+）建立起了对 **Netcode for Entities 7.0.0 的硬依赖**，并在打开项目时自动生成 **`NetcodeConfig`** 配置文件（即便 NGO 3.0 尚未用到 N4E，也建议立即提交至 VCS），同时重命名了程序集与命名空间（`Unity.Netcode.Editor` → `Unity.Netcode.GameObjects.Editor`、`NetworkTime` → `Unity.Netcode.GameObjects.Timing`）[^35][^5]。NGO `3.2.0`（2026 年 11 月 5 日）正式解锁了在同一 GameObject 上并行运行 NGO 与 Unity Netcode 的混合会话模式（hybrid sessions）[^15]。传输层方面，`com.unity.transport` 由 `6.7.0` 升级至 `7.0.0`，将 `DataStreamReader`/`DataStreamWriter` 迁入 `com.unity.collections`，并解除了 `DefaultDriverConstructor` 中 `INetworkInterface` 的非托管约束[^36][^6]。

## **5. UI Toolkit、uGUI/TMP、2D 生态、动画、Graph Toolkit 与音频**

Unity 6.7 LTS 的 UI 领域见证了 UI Toolkit 与 uGUI 的同步成熟，但也伴随直接影响界面样式与遗留代码的破坏性变更。

在 **UI Toolkit** 中，最关键的破坏性变更位于 **Theme Priority** 规则：Theme Style Sheet（`.tss`）及其导入的 USS 文件中的所有选择器，如今**无论 CSS 特异性（specificity）高低，始终覆盖 Unity 内置样式**[^5]。例如，TSS 中一条设置按钮颜色的规则会直接覆盖默认的 `:hover` 状态，除非开发者显式定义 `:hover`；打开项目时，Console 会列出受影响的选择器并将详细报告保存至 `Logs/`{: .filepath} 目录（处理期间可在 *Project Settings > UI Toolkit* 中临时启用 *Legacy theme priority*）[^5]。新特性方面，UI Toolkit 6.7 正式将以下能力推向生产就绪：直接在 Scene/Hierarchy 中编辑 UI、针对 `VisualElement` 的关键帧动画（通过 Animator/Timeline 与 GameObject 共享 Animation Clip）、所有运行时面板默认启用 **Advanced Text Generator（ATG）**（完整支持 Unicode、RTL/BiDi、ZWJ Emoji，文本生成 CPU 性能提升 10%–40%）、现代 CSS 属性（`linear-gradient()`、`radial-gradient()`、`gap`、`z-index`、`box-shadow`）、不依赖 Addressables 的内置 **Localization & Smart Strings**、**Font Subsetting**、`PanelRenderer.trackScreenSpacePosition` 以及 `com.unity.ui.figma` 包[^14][^37]。相较 Unity 6.3，UI Toolkit 6.7 的 USS 处理速度提升 **1.5×–2×**，托管/原生内存降低最高 **31%**，元素创建提速 **1.18×–2.3×**（于 Samsung Galaxy A14 IL2CPP 上测得），并修复了 OpenGL ES / WebGL 2.0 超出顶点 Uniform 上限时 UI 消失的缺陷[^14]。

在 **uGUI 与 TextMesh Pro** 方面，`6000.7.0f1` 移除了 25 余个已弃用多年的旧 API——包括 `TouchInputModule`、`StandaloneInputModule.inputMode`、`TMP_Text.enableWordWrapping`、`TMP_Text.enableKerning`、`TMP_FontAsset.fontInfo`、`Graphic.OnPopulateMesh(Mesh)`、`BaseMeshEffect.ModifyMesh(Mesh)` 与 `Selectable.allSelectables`——并将 `TMP_FontUtilities`、`KerningPairKey` 以及 `EventSystem.SetUITookitEventSystemOverride` 升级为硬编译错误[^3]。`CanvasScaler` 的默认参考分辨率从 800×600 调整为 1920×1080[^3]。作为补偿，uGUI 获得了极实用的新组件：**Safe Area**（自动适配刘海/挖孔屏）、**Raycast Receiver**（零绘制调用的隐形点击区域，替代透明 Image）、`ContentSizeFitter` 上的 Max Width/Max Height 及 Clamped 模式、TMP 实验性 ATG 支持（注意仅适用于 *dynamic font assets*）、零 GC 分配的 `TMP.SetText(ReadOnlySpan<char>)`，以及移动内容未变的世界空间画布（World Space Canvas）时不再重建合批的优化[^14][^38]。

其余支撑子系统中，技术团队需要重点把控五项核心破坏与升级：

- **动画（Playables Delay）：** 全部 Playables 延迟 API（自 2019.1 起弃用）——包括 `PlayableExtensions.SetDelay`、`GetDelay`、`IsDelayed`、`PlayableBehaviour.OnBehaviourDelay`、`FrameData.effectiveParentDelay` 与 `PlayState.Delayed`——现已**引发硬编译错误**，必须改由父级 `PlayableBehaviour` 自行控制速度与延迟[^5]。
- **音频（Scriptable Audio 与旧版 API）：** `ProcessorInstance.CreationParameters` 被弃用并转向 `GeneratorInstance.CreationParameters` / `RootOutputInstance.CreationParameters`——重新编译源码仅会产生警告，但**预编译 `.dll`（包括 Asset Store 插件）若不基于 6.7 重新编译，将在运行时抛出 `MissingMethodException`**[^5]。同时，`AudioClip.isReadyToPlay`、返回新数组的 `AudioSource.GetOutputData(int, int)`、`AudioSettings.SetDSPBufferSize` 与 `roomRolloffFactor` 等旧音频 API 升级为硬编译错误[^5]。新能力方面，6.7 推出了在主线程之外异步处理设备连接的 **Enhanced Audio Foundation（EAF）**、原生 **7.1.4** 环绕声输出、Android 上 VideoPlayer 的 **Dolby Atmos（E-AC3-JOC）** 解码，以及内置的 1–3 阶 **Unity Quad+ Ambisonic Decoder**[^14]。
- **2D 与物理：** URP 2D 从 `Core2D.hlsl` 中移除了 `SetUpSpriteInstanceProperties()`，但新增了 `Light2D` 与 `Shadow2D` Shader Graph；`com.unity.2d.physics` 补充了 Physics 2D（Core）组件（`Physics Pose`、`Physics Area`、`Physics Constraint`）与独立 Profiler 模块；**Entity Tiles** 脱离实验状态；3D `BoxCollider` 新增 *Fit to Self / Fit to Children* 按钮[^3][^14]。
- **Graph Toolkit：** 新增 **State Machines** 图类型、*Set Variable* 节点、多态端口（`WithDataTypes`），以及通过 `NodeView<T>`/`StateView<T>` 自定义节点界面，但悄然改变了 `DataTypeStyleMapper.Register(Type, null, Color)` 的行为（如今会隐藏图标而非保留默认图标；需使用 `Register(Type, Color)` 重载来保留图标）[^14]。
- **Content Directories 与预制体：** Content Directories 切换为逐资产独立的**单遍构建（single-pass）**，将 Addressables 报告整合进 Build Analysis 统一窗口，新增支持增量构建的 `AssetPostprocessor.OnProcessScene(Scene, SceneImportContext)`；同时对 Unity 3.3 及更早版本的预制体格式发出弃用警告（Unity 7.0 将移除升级路径）[^14][^5]。

## **6. 跨平台基础设施：Windows 动态 CRT、Android、Apple Swift、XR、Web 与 Linux**

在目标发布平台层面，Unity 6.7 LTS 触及了操作系统最底层的二进制规范——从 Windows 的 C 运行时链接方式、Android 的 Java 类可见性锁定、Apple Swift 工程标准化，一直到 Linux 构建服务器支持矩阵的更新。

### **6.1 Windows：动态链接 Visual C++ 运行时（/MD）与 Steam 构建配置**

Unity 6.7 LTS 一项核心二进制变更在于：Windows Desktop 与 Windows Dedicated Server 的全部原生二进制文件（`UnityPlayer.dll`、主可执行文件、`UnityCrashHandler64.exe`、`mono-2.0-bdwgc.dll`、`GameAssembly.dll`）从静态链接（`/MT`）切换为**动态链接（`/MD`）Microsoft Visual C++ 运行时**[^5][^39]。默认情况下，Unity 会通过 **Copy Visual C++ runtime libraries** 选项（`PlayerSettings.Windows.copyVCRuntime`，默认开启）自动将 `vcruntime140.dll`、`vcruntime140_1.dll` 和 `msvcp140.dll` 三个文件复制至 `UnityPlayer.dll` 同级目录（无需复制 `ucrtbase.dll`，因为 Windows 10 及以上系统已内置）[^5]。

如果完整分发整个构建目录，游戏可正常运行。但任何仅提取固定文件清单的**自定义安装程序、文件过滤打包脚本、补丁程序（patcher）或 DRM 壳**，都必须同步更新以纳入这三个新 DLL；否则若玩家电脑未安装 VC++ 可再发行组件包，程序将在执行第一行代码前直接崩溃并报错 `VCRUNTIME140.dll was not found`[^5]。仅当通过 Steamworks Common Redistributables 等自动安装 VC++ 运行库的渠道分发时才应关闭 `copyVCRuntime`，且绝不允许第三方 C++ 插件将旧版 `vcruntime140.dll` 覆盖写入根目录，因为 Windows 始终优先加载应用程序目录中的 DLL[^5]。与此同时，Unity 6.7 在 Platform Browser 中新增独立的 **Steam** 配置（基于 Windows/macOS/Linux），为新建 Windows Standalone 项目默认启用 **DirectStorage**（仅在 Windows 11 上发挥满血性能，不使用 GPU 解压），并继续提醒 **Windows on Arm 不支持 Vulkan** 的限制[^14][^3][^40]。

### **6.2 Android：锁定内部 Java 类、移除 libmain.so 与升级 Gradle 9.3.1 / AGP 9.1.1**

在 Android 平台上，Unity 6.7 LTS 实施了三项直接冲击原生插件与移动端代码的破坏性变更：（1）将 `com.unity3d.player` 包内一批内部类与接口（如 `NativeLoader`、`UnityPermissions`、`Camera2Wrapper`、`GoogleARCoreApi`、`AudioVolumeHandler`、`NetworkConnectivity`、`UnityPlayer.setMainSurfaceViewAspectRatio`）的访问权限**由 `public` 收紧为 package-private**，导致任何直接挂钩内部类的 Java/Kotlin 插件编译失败（仅 `UnityPlayer` 及其子类维持 `public`）[^5]；（2）**彻底移除 `libmain.so`**（Java 层现直接加载 `libunity.so` 与 `libil2cpp.so`）[^3]；（3）将 `TouchScreenKeyboard.Android.consumesOutsideTouches`、`closeKeyboardOnOutsideTap` 及内置旧版 ARCore API（`ARCoreEnabled`、`ARCoreUpdate`——需迁至 Google ARCore XR Plug-in；Unity 7.0 Beta 彻底删除）升级为硬编译错误[^5][^10]。此外，RenderGraph 改由 `UvOrigin` 自动处理 Y 轴翻转，并将 blit helper 的默认目标 slice 索引从 `0` 改为 `-1`，因此任何在 Android 上手动翻转 Y 轴的代码都需排查以防画面倒置[^39]。

| 工具链组件 | Unity 6.6（`6000.6.12f1`） | Unity 6.7 LTS（`6000.7.1f1`） | 部署与兼容性说明 |
| :---- | :---- | :---- | :---- |
| Gradle / Android Gradle Plugin | `9.1.0` / `9.0.0` | **`9.3.1` / `9.1.1`**[^41] | 新增与 Target API Level 解耦的独立 Compile API Level 设置（`compileSdkVersion`，支持次版本 `36.1`）[^14]。 |
| Android NDK / OpenJDK / Build Tools | `r27c` / JDK 17 / `36.0.0` | `r27c` / JDK 17 / `36.0.0`[^42] | CLI Tools `21.0`、Platform Tools `37.0.1`、CMake `3.22.1`；Hub 默认安装 Android SDK 16（API 36）；维持最低 API 26、OpenGL ES 3.1+ 及 16 KB 页面大小警告[^42][^43]。 |
| Apple iOS / iPadOS / tvOS 与 Xcode | OS 15+ / Xcode 16+ | **OS 16.0+ / Xcode 26+**[^40] | 在 6.7 中打开的项目会自动将最低版本升至 `16.0`；移除旧版 GameCenter 并弃用 `iPhoneInput`；**Swift Xcode Project Type** 达到生产就绪[^5][^44]。 |
| Desktop Linux 编辑器与 CI | Ubuntu 22.04 / 24.04 | **Ubuntu 24.04 / 26.04**[^40] | 编辑器终止支持 Ubuntu 22.04（彻底解决 6.6 在 Ubuntu 26.04 上的 `libxml2.so.2`/ICU ABI 错误）；推出官方 Docker 镜像 `unity/editor-base`[^14]。 |

### **6.3 Apple Swift Xcode、XR（OculusXR 与 Android XR）、Web 与 Linux Docker**

在 **Apple 生态**方面，Unity 于 2026 年 12 月 10 日正式将面向 iOS/iPadOS/tvOS 的 **Swift Xcode Project Type** 移出实验状态、推进至**生产就绪**——同时将最低 OS 版本由 15 提升至 **16.0** 并要求 **Xcode 26+**（Intel `x86_64` Mac 继续保持弃用，而 Swift 下的 *Unity as a Library* 则延后至 Unity 7.x）[^44][^40]。迁移至 Swift 后，Xcode 后处理脚本（`PostProcessBuild`）必须更新路径，因为 `Info.plist`{: .filepath} 与 tvOS storyboard 文件已移至 **`MainApp`**{: .filepath} 目录；Firebase 与 LevelPlay 等主流 SDK 已支持该新标准[^44]。需留意一处文档细节：6.7 系统要求表中 visionOS 2 一栏仍误标为 Xcode 16 Beta 6（大概率尚未与 iOS/tvOS 的 Xcode 26+ 要求同步更新）[^40]。

在 **XR 平台**方面，需记录 2026 年 6 月计划公告（宣称升至 6.7 将自动彻底移除 `com.unity.xr.oculus`）与 2026 年 12 月 9 日实际发布升级文档（表明该包处于弃用状态且在编辑器中 *“不建议用于生产”*）之间的差异[^39][^5]。即便如此，迁移至 **Unity OpenXR: Meta**（`com.unity.xr.meta-openxr` 2.1+）仍是必行之路[^45]。Unity 6.7 新增对 **Android XR**（Samsung Galaxy XR，API 34+，推荐 Vulkan 1.1）的支持，为 Meta Quest 带来 **Temporal Pixel Synthesis（TPS）**，优化 Quad views，并在使用 OpenXR `1.19.0+` 时支持后处理阶段跳过 foveation（仅在关闭 MSAA 时生效）[^40][^14][^46]。

在 **Web 平台**方面，*WebGPU Device Filter Asset* 现已按浏览器内核默认预置——**Chromium 146+、Firefox 152+、Safari 26+**（更低版本自动回退至 WebGL 2）——并新增 **Maximum Size Reduction** 压缩模式，可将代码体积平均削减 **28.5%**（代价是无 LTO 时帧时间 +5.25%，有 LTO 时 +6.19%）；同时新增面向 **WebAssembly64（最高 16 GB 堆内存）的 Burst** 支持，并保持 Progressive Asset Loading（与 *Name Files as Hashes* 及 *Decompression Fallback* 不兼容）[^14][^47]。最后，在 **Linux 与嵌入式系统**领域，编辑器转向 Ubuntu 24.04 与 26.04 并配发 Docker Hub 官方镜像 **`unity/editor-base`**，彻底免除了 Unity 6.6 在 Ubuntu 26.04 上必须手动执行的 `patchelf` 补丁操作；QNX 则为 RTOS 7.1 新增 Network Stack（`io-pkt`/`io-sock`）选择项[^14]。

## **7. 商业 SDK 生态（IAP 5、EDM 2.2）与 DevOps CI/CD**

向 Unity 6.7 LTS 的迁移恰逢变现 SDK 与自动化构建管线层的三处关键基础设施断点，需要 DevOps 团队与游戏研发组同步介入。

第一，**Unity 6.7 LTS 在标准 manifest 中默认预装 Unity IAP 5**[^7]。鉴于 Unity IAP 4 已于 2026 年 6 月终止支持，**任何使用 IAP 4 且未完成代码迁移就直升 Unity 6.7 LTS 的项目都会在构建阶段立即失败**[^7]。迁移至 IAP 5.4+（2026 年 12 月 3 日最新 `5.6.2`）同时解决了 Apple App Store 向 **StoreKit 2** 过渡的要求（收据格式变动将影响后端校验服务器），并为预计 2027 年 8 月生效的 **Google Play Billing Library 9** 截止期限做好准备（API 重命名如 `GooglePlayProrationMode` → `GooglePlayReplacementMode`）[^7][^48]。需特别留意：IAP 5+ 已将 Amazon Appstore 转为 *custom store* 流程，并**停止支持 Windows Store / UWP**[^7]。

第二，继 Google 于 2026 年 9 月 26 日正式弃用 EDM4U 并于 10 月 26 日归档冻结代码库后，Unity 6.7 LTS 将官方包 **External Dependency Manager（`com.unity.external-dependency-manager@2.2.0`**，承接 9 月首发的 `2.1.0`）直接纳入 UPM 生态，保持 XML 文件兼容并同时支持 Gradle、CocoaPods 与 Swift Package Manager（移除了 Pre-Gradle 解析、ABI Stripping 并弃用了 `VersionHandler`）[^49][^3]。

第三，在 **DevOps 与 CI/CD 自动化**层面，基础设施工程师必须立即处理以下四项要点：

1. **Unity DevOps Build Automation V1 API 关停节点（约 2026 年 12 月 21 日）：** 就在当下时间点，V1 API 端点被彻底下线并返回 HTTP `410 Gone` 或 `404 Not Found`[^8]。CI 脚本需迁至 V2 API（以 `GET /orgs/{orgid}/projects` 替代 `/api/v1/projects`，按项目查询构建目标，直接在 Unity Dashboard 上创建项目与管理 Webhook）[^8]。同时，云构建节点仅继续保留 Windows 11 `24H2`（`22H2` 仅限主机平台）、macOS Sequoia 以及 Xcode 16.2–16.4 / Xcode `26.x`[^8]。
2. **Diagnostic Data Collection 自动重新开启陷阱：** Unity 6.7 将诊断数据收集设置从 *Project Settings > Services > Diagnostics* 迁至各个 **Build Profile** 中[^5]。升级后，所有曾继承项目默认值的 Build Profile 都会被**重置为 Enabled，即便项目此前已将其关闭**（不过若项目未绑定 Unity Cloud，Unity 不会实际收集数据）[^5]。要在 CI 上彻底关闭，必须创建并提交带有 `Disabled` 标志的 Build Profile 文件，并在构建时传入 `-activeBuildProfile`[^5]。
3. **CI 缓存与 Accelerator V2 局限：** `Library/DataStore`{: .filepath} 与 `Library/BuildHistory`{: .filepath} 目录结构沿袭自 6.6（并在 Build Profile 中新增固定输出目录的 *Build Destination* 选项，以及 `6000.7.1f1` 中的 CLI 标志 `-skipSceneTemplateDialog`）[^50][^14][^4]。然而，已知缺陷 **`UUM-165903`** 导致 **Accelerator V2 仅在通过 Unity Hub 打开项目时工作，在 `-batchmode` 下完全失效**——这对自动化构建农场构成了重大障碍[^4]。
4. **提交包安全策略：** 在 6.7 上启用构建管线前，必须将 `ProjectSettings/PackageManager.policy`{: .filepath} 提交至代码仓库，并核查全部内部包的签名状态[^5]。

## **8. 早期回归审计（6000.7.0f1–6000.7.1f1）与第三方兼容性**

尽管贴有 LTS 标签，Unity 历史发版规律表明最初的补丁（`.0f1`–`.1f1`）往往伴随较高的稳定性波动。截至 2026 年 12 月 21 日，`6000.7` 分支距离 GA 仅过去 12 天，仅发布了 **`6000.7.1f1`**（12 月 17 日）一个补丁版本，而 **`6000.7.2f1`** 已作为修复目标出现在 Unity Issue Tracker 上，但尚未发布[^4][^51]。

![展示 6000.7.0f1、6000.7.1f1 与 6000.7.2f1+ 中已修复和未修复缺陷状态的流程图](/assets/img/posts/2026-12-21/unity-6-7-lts-patch-regression-audit-en.png){: .shadow .rounded-10 }
_图 4：补丁 `6000.7.1f1` 解决了程序集损坏问题，但仍有 5 项生产风险需等待 `6000.7.2f1+`。汇总截至 2026 年 12 月 21 日的 Unity 6.7 LTS 补丁审计状态。注：`UUM-164418`（Steam Deck < 1 FPS）已从 `6000.7.1f1` 的 Known Issues 列表中撤下，但未出现在 Fixes 中且在 `7000.0.0b2` 上仍为未修复状态，面向 Steam Deck 发布前必须自行实测[^3][^4][^52][^51]。_

### **8.1 官方已知问题与社区反馈回归**

除 Unity 在 `6000.7.1f1` 发布说明中公开承认的问题（如 `UUM-163863` 导致 MPPM Virtual Players 上 Burst 失效、`UUM-164727` 导致 macOS 调整窗口大小时 Metal 内存泄漏，以及 `UUM-164737` 导致 CoreCLR 下丢失自定义动画曲线）[^4]之外，2026 年 12 月下旬 Unity Discussions 与 Reddit 的技术社区还集中反映了四类值得关注的编辑器性能回归：

- **单脚本编译耗时飙升：** 开发者 FcsVorfeed 反馈，保存单个脚本时的编译耗时从 **`6000.6.12f1` 的 10 秒暴增至 `6000.7.0f1` 的至少 24 秒**（+140%）；Unity 员工（`jivalenzuela`）确认这并非预期行为，正在征集缺陷报告以展开调查[^53]。
- **资源导入器卡死、Library 损坏与编辑器内存膨胀：** 多位开发者报告在按下 `Ctrl+S` 或退出 Play Mode 时编辑器彻底卡死并导致 `Library/`{: .filepath} 目录损坏，被迫耗时 1–2 小时重新导入；r/Unity3D 上的 b4nto 因退出 Play Mode 长达 1–2 分钟而被迫回退至 6.6，并发现默认自动开启的 **Deep Scene and Prefab Indexing** 会使内存翻倍（关闭后退出耗时降至约 40 秒），OCASM 也记录到编辑器内存相比 6.3 增加了约 2 GB，且无法再设置 `standby import worker count = 0`[^53][^33]。
- **Project Auditor 与 Unity Cloud 绑定提示：** 部分升级团队抱怨更新本地项目时会弹出关联 Unity Cloud 的提示以及运行审计时出现卡死（但 Player7 的反证表明，部分卡死源于旧版第三方资产如 VoxelPlay < `v4`，已在 `v4` 修复）[^26][^53]。
- **6.3 直跳 6.7 用户的额外警告：** 新披露的 `UUM-168088` 会使为 `6000.3` 编写且继承 `ILayoutElement` 与 `LayoutGroup` 的自定义脚本在 `6000.6+` 上编译失败；`UUM-167274` 则会在项目将 API Compatibility Level 设为 `.NET Framework` 时引发 `CS0433`（`ApplicationSettingsBase` 冲突）[^4]。

### **8.2 6000.7 上的第三方生态兼容性**

| 包 / 中间件 | Unity 6.7 LTS 验证状态 | 回归、陷阱与应对措施 |
| :---- | :---- | :---- |
| **FMOD for Unity** | **`2.03.16`**（2026 年 12 月 10 日）官方支持 6.6 与 6.7[^54]。 | 退出播放模式崩溃：`RuntimeManager.HandlePlayModeStateChange` 在 `OnApplicationQuit` 执行前便在 `ExitingPlayMode` 触发 `Destroy()`，引发 `fmodstudioL.dll` 内存访问错误（搭配 Photon Voice 时尤为明显）。由于该实例现已标注 `[AutoStaticsCleanup]`，临时解法为同时移除 `ExitingPlayMode` 判断并改为 `[NoAutoStaticsCleanup]`[^54]。 |
| **Odin Inspector** | 最新补丁已支持 `6000.7`[^55]。 | 已修复在 `6000.7` 与 `7000.0` 上触发 `"UnityEngine.EntityId is 0 in this version of Unity"` 日志报错的问题[^55]。 |
| **Addressables** | 报告已整合至 6.7 Build Analysis[^14]。 | `UUM-167223`：在 `6000.7.1f1` 启用 **Optimize Mesh Data** 时会误删材质所需的网格顶点数据；若出现网格显示异常需临时关闭该选项[^4]。 |
| **XR Interaction Toolkit / TND Upscaler** | XRI **`3.7.0`** 已面向 6.7 发布；TND Upscaler **在 XR 上损坏**[^56][^9]。 | 无论是否将 XRI 升至 `3.7.0`，PCVR/OpenXR 项目均直接受到 Unified Upscaling Framework 缺乏 XR 支持（`IN-162564`）的影响[^9]。 |
| **Cinemachine / Behavior / Wwise** | Cinemachine 3（核心包）、Behavior **`1.0.17`**（维护态）；**Wwise 尚无针对 6.7 的官方公告**[^57][^58]。 | Cinemachine 修复了 Timeline 预览时 Game View 闪烁的问题（`UUM-163014`）[^3]。使用 Wwise 的团队在截至 2026 年 12 月 21 日尚未见 Audiokinetic 官方确认前，需直接通过 Wwise Launcher 核查支持情况。 |

## **9. 架构决策框架与 10 步实战迁移流程**

在 2026 年 12 月底决定升至 Unity 6.7 LTS 的时机，必须在 6.6 分支终止安全支持的紧迫性与 `6000.7.x` 补丁序列尚处早期阶段之间取得平衡。下表为五类典型项目明确了行动策略：

| 项目背景 | 行动建议（截至 2026 年 12 月 21 日） | 技术依据与策略反转条件 |
| :---- | :---- | :---- |
| **当前运行于 Unity 6.6（`6000.6.12f1`）** | **短期发版维持 `6000.6.12f1`；立即基于 `6000.7.1f1` 开设试点分支；于 `6000.7.2f1+` 锁定生产切换。** | 6.6 分支已于 2026 年 12 月 9 日 EOL，必须迁离；但应等待 `UUM-165903`、`UUM-167223`、`UUM-166252` 与 FMOD `2.03.16` 在 2027 年初趋稳后再推动全员迁入 6.7[^2][^4]。 |
| **依赖超分辨率的 PCVR / OpenXR 项目** | **暂缓升至 6.7 LTS；继续锚定 Unity 6.3 LTS（`6000.3.31f1`）。** | Unified Upscaling Framework 不支持 XR（`IN-162564`），会导致右眼渲染损坏并波及 STP 与 TND Upscaler；6.3 LTS 标准支持可持续至 2027 年 12 月 4 日（Enterprise 至 2028 年 12 月）[^9][^2]。 |
| **在 6.3 LTS 上稳定运营的在线服务产品** | **在 2027 年第一季度内维持 6.3 LTS；自 `6000.7.3f1+` 起重新评估。** | 2027 年内无 EOL 压力；仅当急需 URP SSR/GTAO、Surface Cache GI，或 `BatchDrawCommandIndirect` 的 CPU 性能红利（社区实测 `6000.7.0f1` 较 `6000.3.19f1` 降低 35–45% CPU 耗时）时才值得提前升级[^59]。 |
| **2027 年及之后上线的新项目** | **直接基于 `6000.7.1f1` 立项（并持续跟进 `6000.7.x` 补丁）。** | 完整享受持续至 2028/2029 年底的 LTS 周期、现代化的 URP 17.7 架构、内置 Localization、单遍 Content Directories，以及通向 Unity 7.0 最干净的演进路径[^1]。 |
| **提前筹备 Unity 7.0（CoreCLR / C# 14）** | **搭建独立 CI 分支，在 6.7 LTS 上运行 Project Auditor *Migrate to CoreCLR* 与实验性 CoreCLR Player。** | 严禁在 6.7 上用 CoreCLR 进行商业发版（仍存在 `UUM-164737` 动画曲线丢失问题）；利用 6.7 LTS 在 7.0 GA 前清理完 Domain Reload、BiRP 与 `UNITY_64`/`DEVELOPMENT_BUILD`[^4]。 |

### **9.1 从 Unity 6000.6.12f1 迁移至 6000.7.1f1+ 的 10 步实战流程**

1. **在打开 6.7 编辑器前预审商业 SDK 与包依赖：** 若项目使用 Unity IAP 4，切入 6.7 前**必须先完成向 IAP 5.4+（或 `5.6.2`）的迁移**，以防构建瞬间中断[^7]。同时清理 `com.unity.inputsystem` 与 `com.unity.charactercontroller` 的独立版本引用，规划用 `com.unity.external-dependency-manager@2.2.0` 替换 Google EDM4U，并核对 FMOD 版本（若为 `2.03.16`，提前备好移除 `ExitingPlayMode` 条件与 `[NoAutoStaticsCleanup]` 补丁）[^3][^54]。
2. **使用 `6000.7.1f1` 在迁移分支打开项目并立即提交两项新基础设施文件：** 切勿跳过 `6000.7.1f1`，以免遭遇 `UUM-164419` 程序集损坏[^4]。打开后立刻复核并提交 `ProjectSettings/PackageManager.policy`{: .filepath} 与 `NetcodeConfig`（若启用 NGO 3.x）；若发现编辑器内存异常暴涨，立即关闭 *Deep Scene and Prefab Indexing*[^5][^33]。
3. **清零 Entities、Hierarchy、动画、uGUI 与音频的全部硬编译错误：** 将所有 Managed Components 改为结构体 + `UnityObjectRef`/`GetCompanion`，将 `SubScene` 换为 `SubSceneReference`，放弃 ECB `MultiPlayback`，用 `RequestSceneLoaded.ImportEntity` 替换 `PostLoadCommandBuffer`；更新 `HierarchyExtensions` 方法与已移除的 `Unity.Hierarchy` API；改用父级 `PlayableBehaviour` 替代 Playables Delay；清理 25+ 个旧 uGUI/TMP 与音频 API，同时**重新编译全部调用 Scriptable Audio Pipeline 的音频 DLL** 以避免 `MissingMethodException`[^5][^3]。
4. **迁移至 Unity Netcode 7.x 并校验系统更新顺序：** 将 `World` 类型改为 `NetcodeWorld`，运行 Script Updater 将 `NetCode` 替换为 `Netcode`，并重点排查未声明 `UpdateBefore`/`UpdateAfter` 的预测系统，防止因系统全名哈希变动引发隐蔽的顺序错乱[^6]。
5. **复核 Collections 内存安全检查与 UI Toolkit Theme Priority：** 排查过去依赖 `UNITY_DOTS_DEBUG` 开启 `Native*`/`Unsafe*` 安全检查的 QA/Development 配置，改切为 Managed Code Variants 中的 Checked/Debug 变体[^3]。查阅 `Logs/`{: .filepath} 目录中的 TSS 报告，修复被覆盖 `:hover`/`:active` 状态的 UI Toolkit 选择器（或临时开启 *Legacy theme priority*）[^5]。
6. **重配图形管线、超分辨率与光照：** 将 `PlayerSettings.gpuSkinning` 迁至 `PlayerSettings.meshDeformation`；若在 URP 启用 *Fast Build*（Dynamic Branching），须在最低端目标设备上重测 GPU 帧耗时；检查 Addressables 的 *Optimize Mesh Data* 设置以规避 `UUM-167223`；仅在关闭 Static Batching、将 `Default Mesh Buffer Target` 设为 `Raw` 并完成 `D3D12` 显存压力测试后再开启 Surface Cache GI[^5][^4][^28]。
7. **更新 Windows、Android 与 Apple 的打包脚本：** 在 Windows 端，确认安装程序/DRM/补丁程序已随包携带 `vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll`（若关闭 `copyVCRuntime`，则配置 Steam Common Redistributables），并核查无插件覆盖旧版 DLL[^5]。在 Android 端，确认 Java 插件未访问 `com.unity3d.player` 下的 package-private 类，移除对 `libmain.so` 的依赖，并升级至 Gradle `9.3.1` / AGP `9.1.1`[^5][^41]。在 Apple 端，升级至 Xcode `26+`，校验 iOS `16.0+` 最低阈值，若启用 Swift Xcode Project Type 则同步调整 `MainApp/Info.plist`{: .filepath} 路径[^44]。
8. **敲定 DevOps CI/CD 配置并切换至 UBA V2 API：** 完成所有 Unity DevOps Build Automation 调用从 V1 到 V2 API 的迁移；若公司政策禁止上报诊断数据，创建并提交 *Diagnostic Data Collection = Disabled* 的 Build Profile 并附带 `-activeBuildProfile` 参数；评估将 Linux 构建节点迁移至搭载 `unity/editor-base` 镜像的 Ubuntu 24.04/26.04，并在等待 Unity 修复 Accelerator V2 `-batchmode` 问题（`UUM-165903`）期间保留 `Library/DataStore`{: .filepath} 本地缓存兜底方案[^8][^5][^4]。
9. **运行 Project Auditor 扫描与实机回归测量：** 使用 Project Auditor 6.7（Rules `2.0.0+`）扫描全项目，提前消化 CoreCLR 与 URP 迁移警告；对比测量单脚本编译时间、退出 Play Mode 耗时、Steam Deck 帧率（直接验证 `UUM-164418`）以及真机内存占用[^3][^52]。
10. **设定发布门禁（Release Gate）：** 仅当自动化构建通过连续 24 小时稳定性测试且未出现资源导入器卡死、未发现 Content Directory 场景内存泄漏，并且项目相关的阻断性缺陷（如 `UUM-165903`、`UUM-167223`）已在 `6000.7.2f1+` 上确认修复或拥有稳定规避方案后，才允许将 6.7 分支合入主生产分支[^4]。

---

## **参考文献**

[^1]: Unity 6.7 LTS Launch Blog - [https://unity.com/blog/unity-6.7-lts-is-now-available](https://unity.com/blog/unity-6.7-lts-is-now-available)
[^2]: Unity Release Lifecycle (endoflife.date) - [https://endoflife.date/unity](https://endoflife.date/unity)
[^3]: Unity 6000.7.0f1 Release Notes - [https://unity.com/releases/editor/whats-new/6000.7.0f1](https://unity.com/releases/editor/whats-new/6000.7.0f1)
[^4]: Unity 6000.7.1f1 Release Notes - [https://unity.com/releases/editor/whats-new/6000.7.1f1](https://unity.com/releases/editor/whats-new/6000.7.1f1)
[^5]: Upgrade to Unity 6.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/upgrade-guides/upgrade-guide-unity67](https://docs.unity.com/en-us/engine/6000.7/manual/upgrade-guides/upgrade-guide-unity67)
[^6]: Unity Netcode Announcements - [https://discussions.unity.com/t/unity-netcode-announcements/1736319](https://discussions.unity.com/t/unity-netcode-announcements/1736319)
[^7]: Migrate to IAP 5.4+ ahead of Unity 6.7 LTS - [https://discussions.unity.com/t/reminder-migrate-to-iap-5-4-ahead-of-unity-6-7-lts-and-store-changes/1743321](https://discussions.unity.com/t/reminder-migrate-to-iap-5-4-ahead-of-unity-6-7-lts-and-store-changes/1743321)
[^8]: Unity DevOps Build Automation 2026 Deprecation - [https://discussions.unity.com/t/unity-devops-build-automation-2026-dependency-deprecation-cycle/1724029](https://discussions.unity.com/t/unity-devops-build-automation-2026-dependency-deprecation-cycle/1724029)
[^9]: Upscaling foundation has no XR support - [https://discussions.unity.com/t/upscaling-foundation-has-no-xr-support-and-unity-does-not-want-to-add-it/1743143](https://discussions.unity.com/t/upscaling-foundation-has-no-xr-support-and-unity-does-not-want-to-add-it/1743143)
[^10]: Unity 7000.0.0b1 Release Notes - [https://unity.com/vn/releases/editor/beta/7000.0.0b1](https://unity.com/vn/releases/editor/beta/7000.0.0b1)
[^11]: Unity 7000.0.0b2 Release Notes - [https://unity.com/releases/editor/beta/7000.0.0b2](https://unity.com/releases/editor/beta/7000.0.0b2)
[^12]: Input System 6.7 Manual - [https://docs.unity3d.com/Packages/com.unity.inputsystem@6.7/](https://docs.unity3d.com/Packages/com.unity.inputsystem@6.7/)
[^13]: Unity Input System Version Notes - [https://skills-hub.ai/skills/gamedev-agent-skills-unity-input-system](https://skills-hub.ai/skills/gamedev-agent-skills-unity-input-system)
[^14]: New in Unity 6.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/whats-new/unity67](https://docs.unity.com/en-us/engine/6000.7/manual/whats-new/unity67)
[^15]: GhostObjects Released (Unity Netcode 7.2.0) - [https://discussions.unity.com/t/prediction-in-gameobject-netcode-ghostobjects-released/1741239](https://discussions.unity.com/t/prediction-in-gameobject-netcode-ghostobjects-released/1741239)
[^16]: Unity Core Standards: 6.6, 6.7 and Unity 7 - [https://discussions.unity.com/t/unity-core-standards-what-s-new-in-6-6-and-6-7-and-looking-ahead-to-unity-7/1740002](https://discussions.unity.com/t/unity-core-standards-what-s-new-in-6-6-and-6-7-and-looking-ahead-to-unity-7/1740002)
[^17]: Package security settings - 6000.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/upm-signature-lp/upm-pkg-sec-settings](https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/upm-signature-lp/upm-pkg-sec-settings)
[^18]: CoreCLR, Scripting, and .NET Update, Oct 2026 - [https://discussions.unity.com/t/coreclr-scripting-and-net-update-october-2026/1738338](https://discussions.unity.com/t/coreclr-scripting-and-net-update-october-2026/1738338)
[^19]: Configure a build for debugging and profiling (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/building-and-publishing/managed-code-variants](https://docs.unity.com/en-us/engine/6000.7/manual/building-and-publishing/managed-code-variants)
[^20]: Dictionary serialization (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/programming-environment/code-reload-serialization/script-serialization/dictionaries](https://docs.unity.com/en-us/engine/6000.7/manual/programming-environment/code-reload-serialization/script-serialization/dictionaries)
[^21]: Introduction to changing resolution scale (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/cameras/resolution-scale/introduction](https://docs.unity.com/en-us/engine/6000.7/manual/cameras/resolution-scale/introduction)
[^22]: Render Pipelines strategy for 2026 - [https://discussions.unity.com/t/render-pipelines-strategy-for-2026/1710004](https://discussions.unity.com/t/render-pipelines-strategy-for-2026/1710004)
[^23]: Graphics updates with Unity 6.7 Beta - [https://discussions.unity.com/t/graphics-updates-with-the-unity-6-7-beta-release-we-want-to-hear-your-feedback/1737140](https://discussions.unity.com/t/graphics-updates-with-the-unity-6-7-beta-release-we-want-to-hear-your-feedback/1737140)
[^24]: Graphics updates with Unity 7 Beta - [https://discussions.unity.com/t/graphics-updates-with-the-unity-7-beta-preview-release-feedback-request/1743136](https://discussions.unity.com/t/graphics-updates-with-the-unity-7-beta-preview-release-feedback-request/1743136)
[^25]: Compile shaders with DXC (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/materials-and-shaders/shaders/shader-troubleshooting/shader-reducing/shader-dxc-compiler](https://docs.unity.com/en-us/engine/6000.7/manual/materials-and-shaders/shaders/shader-troubleshooting/shader-reducing/shader-dxc-compiler)
[^26]: Unity 6.7 LTS is now available - [https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329](https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329)
[^27]: Upscaling Improvements: A new framework - [https://discussions.unity.com/t/upscaling-improvements-a-new-framework-and-more-upscalers-than-ever/1743195](https://discussions.unity.com/t/upscaling-improvements-a-new-framework-and-more-upscalers-than-ever/1743195)
[^28]: Real-time GI with Surface Cache (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/surface-cache-gi-introduction](https://docs.unity.com/en-us/engine/6000.7/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/surface-cache-gi-introduction)
[^29]: SurfaceCacheGIRendererFeature VRAM Crash Report - [https://discussions.unity.com/t/crash-surfacecachegirendererfeature-materialpool-textureslotallocator-grows-vram-without-bound-72-gb-on-a-24-gb-card-d3d12-device-removed/1743684](https://discussions.unity.com/t/crash-surfacecachegirendererfeature-materialpool-textureslotallocator-grows-vram-without-bound-72-gb-on-a-24-gb-card-d3d12-device-removed/1743684)
[^30]: Unity Compute Light Baker (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/configure/unity-compute-light-baker](https://docs.unity.com/en-us/engine/6000.7/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/configure/unity-compute-light-baker)
[^31]: DenoiserType.Optix Scripting API (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/script-reference/unityengine/lightingsettings/denoisertype/optix](https://docs.unity.com/en-us/engine/6000.7/script-reference/unityengine/lightingsettings/denoisertype/optix)
[^32]: New in Unity 6.5 (6000.7 docs) - [https://docs.unity.com/en-us/engine/6000.7/manual/whats-new/unity65](https://docs.unity.com/en-us/engine/6000.7/manual/whats-new/unity65)
[^33]: r/Unity3D Unity 6.7 Launch Thread - [https://www.reddit.com/r/Unity3D/comments/1ygu9wq/unity_67_is_now_available/](https://www.reddit.com/r/Unity3D/comments/1ygu9wq/unity_67_is_now_available/)
[^34]: Upgrade the Entities package (6.7.0) - [https://docs.unity3d.com/Packages/com.unity.entities@6.7//manual/upgrade-guide.html](https://docs.unity3d.com/Packages/com.unity.entities@6.7//manual/upgrade-guide.html)
[^35]: Netcode for GameObjects 3.0.0 Announcement - [https://discussions.unity.com/t/netcode-for-gameobjects-3-0-0-is-now-available/1736792](https://discussions.unity.com/t/netcode-for-gameobjects-3-0-0-is-now-available/1736792)
[^36]: Collections 6.7.0 Changelog - [https://docs.unity3d.com/Packages/com.unity.collections@6.7/changelog/CHANGELOG.html](https://docs.unity3d.com/Packages/com.unity.collections@6.7/changelog/CHANGELOG.html)
[^37]: State of UI Toolkit in Unity 6.7 - [https://discussions.unity.com/t/state-of-ui-toolkit-in-unity-6-7/1736756](https://discussions.unity.com/t/state-of-ui-toolkit-in-unity-6-7/1736756)
[^38]: uGUI in Unity 6.7 LTS - [https://discussions.unity.com/t/ugui-in-unity-6-7-lts/1743699](https://discussions.unity.com/t/ugui-in-unity-6-7-lts/1743699)
[^39]: Planned breaking changes in Unity 6.7 - [https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-7/1723293](https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-7/1723293)
[^40]: System requirements for Unity 6.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/get-started/install-and-upgrade/getting-started-installing-unity/system-requirements](https://docs.unity.com/en-us/engine/6000.7/manual/get-started/install-and-upgrade/getting-started-installing-unity/system-requirements)
[^41]: Unity and Gradle version compatibility (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/android/introducing/gradle-overview/version-compatibility](https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/android/introducing/gradle-overview/version-compatibility)
[^42]: Android supported dependency versions (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/android/getting-started/sdksetup/supported-dependency-versions](https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/android/getting-started/sdksetup/supported-dependency-versions)
[^43]: Android requirements and compatibility (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/android/introducing/requirements-and-compatibility](https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/android/introducing/requirements-and-compatibility)
[^44]: Swift Xcode project type is production ready in 6.7 LTS - [https://discussions.unity.com/t/apple-swift-xcode-project-type-is-production-ready-in-6-7-lts/1743710](https://discussions.unity.com/t/apple-swift-xcode-project-type-is-production-ready-in-6-7-lts/1743710)
[^45]: OpenXR Parity with Oculus XR Plugin - [https://discussions.unity.com/t/openxr-parity-with-oculus-xr-plugin/1617008](https://discussions.unity.com/t/openxr-parity-with-oculus-xr-plugin/1617008)
[^46]: Optimize for untethered XR devices in URP (6000.7) - [https://docs.unity.com/ko-kr/engine/6000.7/manual/xr/graphics/untethered-device-optimization](https://docs.unity.com/ko-kr/engine/6000.7/manual/xr/graphics/untethered-device-optimization)
[^47]: Progressive asset loading (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/webgl/building-distribution/web-optimization/progressive-asset-loading](https://docs.unity.com/en-us/engine/6000.7/manual/platform-specific/webgl/building-distribution/web-optimization/progressive-asset-loading)
[^48]: Unity IAP Releases Tag - [https://discussions.unity.com/tag/unity-in-app-purchases/159414](https://discussions.unity.com/tag/unity-in-app-purchases/159414)
[^49]: Introducing Unity External Dependency Manager (EDM) - [https://discussions.unity.com/t/introducing-external-dependency-manager-edm-unitys-official-package-for-mobile-native-dependencies/1737255](https://discussions.unity.com/t/introducing-external-dependency-manager-edm-unitys-official-package-for-mobile-native-dependencies/1737255)
[^50]: Default project directories (6000.7) - [https://docs.unity.com/en-us/engine/6000.7/manual/get-started/project-configuration/default-directories](https://docs.unity.com/en-us/engine/6000.7/manual/get-started/project-configuration/default-directories)
[^51]: Unity Issue Tracker UUM-166034 - [https://issuetracker.unity.com/issues/28746/rendering-debugger-volume-panel-lists-volumes-for-a-camera-that-are-not-in-its-range-after-switching-from-another-camera](https://issuetracker.unity.com/issues/28746/rendering-debugger-volume-panel-lists-volumes-for-a-camera-that-are-not-in-its-range-after-switching-from-another-camera)
[^52]: UUM-164418 Issue Tracking - [https://unityreleases.com/issues/UUM-164418](https://unityreleases.com/issues/UUM-164418)
[^53]: Unity 6.7 LTS Announcement - Page 2 - [https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329?page=2](https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329?page=2)
[^54]: FMOD Forums: Support for Unity 6.6/6.7 - [https://qa.fmod.com/t/support-for-unity-6-6/24494](https://qa.fmod.com/t/support-for-unity-6-6/24494)
[^55]: Odin Inspector Patch Notes - [https://odininspector.com/patch-notes](https://odininspector.com/patch-notes)
[^56]: XR Interaction Toolkit 6000.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/packages-all/pack-safe/com-unity-xr-interaction-toolkit](https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/packages-all/pack-safe/com-unity-xr-interaction-toolkit)
[^57]: Cinemachine 6000.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/packages-all/pack-core/com-unity-cinemachine](https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/packages-all/pack-core/com-unity-cinemachine)
[^58]: Behavior 6000.7 - [https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/packages-all/pack-safe/com-unity-behavior](https://docs.unity.com/en-us/engine/6000.7/manual/packages-list/packages-all/pack-safe/com-unity-behavior)
[^59]: 6000.7 BatchRendererGroup CPU Benchmark Discussion - [https://discussions.unity.com/t/backport-request-6000-7s-cheaper-batchrenderergroup-indirect-draw-commands-hybridrendererfillvisibilitybuffer/1743868](https://discussions.unity.com/t/backport-request-6000-7s-cheaper-batchrenderergroup-indirect-draw-commands-hybridrendererfillvisibilitybuffer/1743868)

### 延伸阅读

- 从 Unity 6.5 迁移至 6.6 报告 (Long Gil Studio) - [https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-zh-cn/](https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-zh-cn/)
