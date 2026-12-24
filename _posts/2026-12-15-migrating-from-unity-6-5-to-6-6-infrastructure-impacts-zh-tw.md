---
title: "深度技術分析報告：從 Unity 6.5 遷移至 6.6 的平台升級流程與基礎設施影響"
date: 2026-12-15 16:00:00 +0700
categories: [Game Development, Unity]
tags: [unity, unity6, migration, burst, mimalloc, serialization, urp, webgpu, ecs, devops]
description: "深度解析從 Unity 6.5 升級至 6.6（6000.6.12f1）的完整流程：核心套件整合、Managed Code Variant、mimalloc、原生 Dictionary 序列化、DXC、FetchSceneDepth、Content Directories、WebGPU 與邁向 6.7 LTS 的演進路線。"
lang: zh-TW
translation_id: unity-6-5-to-6-6-migration-infrastructure-impacts
---

從 Unity 6.5（6000.5）升級至 Unity 6.6（6000.6，已於 2026 年 8 月 31 日–9 月 1 日正式發佈，並於 2026 年 12 月 3 日鎖定最終修補版本 6000.6.12f1）的平台遷移過程，不再像 6.5 版本從 `InstanceID` 轉向 `EntityId` 那樣在記憶體識別層面造成大面積原始碼斷裂，但卻深刻重構了**編譯基礎設施、資產分發架構、行動裝置硬體標準以及核心封裝模型**[^1]。Unity 6.6 的核心變更包括：將 Burst 編譯器及多個戰略級套件併入引擎核心；透過棄用 `UNITY_64` 與 `DEVELOPMENT_BUILD` 將託管程式碼變體（Managed Code Variant）與原生二進位檔案解耦；將預設原生記憶體配置器切換為 `mimalloc`；新增 `Dictionary<TKey, TValue>` 的原生序列化支援；移除 Dynamic Batching 及 `UxmlFactory`/`UxmlTraits`；將 Android 最低圖形標準提升至 OpenGL ES 3.1；並將 WebGPU 與 Content Directories 推進至生產就緒狀態[^2]。

然而，以當前評估時間點（2026 年 12 月 13 日）而言，所有向 Unity 6.6 遷移的規劃都必須遵循一項**至關重要的支援生命週期戰略建議**：Unity 6.6 本質上是一個短期支援版本（*Supported Update release*），僅在 Unity 6.7 LTS 發佈前維持穩定性與安全性修補支援[^2]。隨著 Unity 6.7 LTS（6000.7.0f1）於 12 月 4 日正式公佈並於 2026 年 12 月 9 日發佈建置版本，6000.6 分支已終止安全性支援且不再接收新修補程式[^4]。鑑於 Unity 官方文件明確要求專案必須嚴格按照發佈順序執行逐級升級指南（6.5 → 6.6 → 6.7 LTS）[^11]，技術團隊應當將最終修補版本 **6000.6.12f1** 視為必經的過渡中繼站，用以清理程式碼庫並規範基礎設施，隨後再待 6.7 LTS 初期修補趨於穩定後推進升級，而不應將商業專案長期滯留在已終止支援週期的 6.6 分支上[^4]。

本報告系統梳理了全部破壞性變更（*breaking changes*）、從過時警告演變為 Unity 6.7 LTS 及 Unity 7.0 編譯錯誤的升級路徑、附帶明確出處與測試邊界的實測效能量化數據，以及貫穿 6000.6.0f1–6000.6.12f1 修補序列記錄的技術回歸（*regressions*）清單，旨在為主程式設計師及 DevOps 團隊提供一套風險受控的嚴謹遷移流程。

## **1. 戰略背景、支援生命週期與核心套件重構**

Unity 6.6 扮演著最後一個技術橋樑的角色，銜接起基於 Mono 虛擬機的最後一個長期支援版本 Unity 6.7 LTS（6000.7），同時為 CoreCLR 時代奠定運作基礎[^2]。在對照 2026 年上半年發佈的升級文件時，有一個極易引發混淆的細節：Unity 多份官方公告曾將移除 Mono 並切換至 CoreCLR 編輯器的版本稱為 **Unity 6.8**[^1]。而實際上，Unity 已正式將該里程碑命名為 **Unity 7.0**（自 2026 年 10 月 5 日開啟 Public Alpha，於 11 月 26 日發佈的 Alpha 22 起在 CoreCLR 編輯器上支援 .NET 10 與 C# 14，並於 2026 年 12 月 1 日的 Alpha 23 整合 MSBuild）[^10]。因此，6.6 升級指南中所有標註為「Unity 6.8」的截止期限均應直接對應至 Unity 7.0 里程碑[^5]。

![Unity 6.3 LTS、6.5、6.6、6.7 LTS 分支支援生命週期及邁向 Unity 7.0 的破壞性 API 升級矩陣](/assets/img/posts/2026-12-15/unity-6-6-lifecycle-breaking-changes-matrix-en.png){: .shadow .rounded-10 }
_圖 1：截至 2026 年 12 月 13 日的 Unity 各分支支援生命週期，以及從 Unity 6.5 到 Unity 7.0 的 API 破壞性升級矩陣。_

在專案結構層面，Unity 6.6 深入推進**將戰略級套件整合進引擎核心的策略（*Core Consolidation*）**，使編輯器內部子系統得以直接相依於 Burst 及 ECS 生態系[^19]。原計畫於 6.6 落地的幾項變更——包含將 Input System 轉為與編輯器版本同步的核心套件（Unity 已澄清核心套件仍允許嵌入及自訂原始碼，並非封閉模組）、移除內建 AR 模組（`ARCoreEnabled`、`ARCoreUpdate`）以及自動產生 `NetcodeConfig` 單例——均已延後至 Unity 6.7 LTS[^15]。至於已在 Unity 6.6 中直接落地的架構調整，則對深度客製化或維運 CI 快取系統的專案帶來了多處直接斷點：

| 基礎設施元件 | Unity 6.6 中的架構變更 | 建置斷裂風險與強制修復措施 |
| :---- | :---- | :---- |
| `com.unity.burst` | 從獨立 UPM 套件轉為引擎核心整合的核心模組[^7]。 | `manifest.json` 中的標準參照會自動重新導向，但**本地/嵌入式副本（*embedded/local Burst*）會導致專案損壞**；升級前必須刪除自訂副本[^7]。據 Unity 論壇社群使用者估算，不再重複存放 `libllvm` 函式庫後，每個專案可節省約 500 MB 磁碟空間[^20]。 |
| `com.unity.cinemachine` | 升級為版本號與編輯器同步的 6.6.0 核心套件（預設使用 Cinemachine 3）[^5]。 | 仍在使用 **Cinemachine 2 的專案將被自動升級至 Cinemachine 3**，引發 API 與資料格式破壞[^5]。Cinemachine 2 僅支援至 6.3 LTS（無 6.5+ 修補程式）；如需暫留舊版，必須修改 `manifest.json` 手動指向 Cinemachine 2 的本地副本[^5]。 |
| `com.unity.render-pipelines.core` | 移除對 `com.unity.modules.terrain` 模組的隱含相依性[^5]。 | 透過 SRP Core、URP 或 HDRP 間接使用 Terrain 的專案在升級後會遺失 Terrain 模組；必須在 *Package Manager > Built-in* 中手動重新安裝 `com.unity.modules.terrain`（新建專案仍預設包含）[^5]。 |
| Animation Rigging、Timeline、Performance Testing API、ECS | 轉為隨編輯器封裝且版本號統一同步為 6.6.0 的核心套件[^5]。 | 無法脫離編輯器生命週期單獨升級套件版本；相依於 `com.unity.test-framework.performance` 的專案會自動切換至編輯器內附版本[^5]。 |
| `Library/Artifacts` 目錄 | 重新命名為 `Library/DataStore`（附帶 `Library/TempArtifacts` 作為緩衝區，並新增 `Library/BuildHistory` 與 `Library/BuildInstructions`）[^6]。 | 過去對應或清理 `Library/Artifacts` 的 CI/CD 快取腳本（GitHub Actions、Jenkins、GitLab CI）必須更新為 `Library/DataStore`，避免資產匯入快取失效。 |
| YAML 文字檔格式 | 關閉自動換行（*word wrapping*）並移除 **Reduce Version Control Noise** 選項[^5]。 | `serializeInlineMappingsOnOneLine` 的 setter 變為空操作（*no-op*），getter 恆常傳回 `true`[^5]。在儲存舊資產時會在版本控制中產生大量干擾差異（*diff*）；建議在升級後立即使用 `AssetDatabase.ForceReserializeAssets()` 執行一次獨立提交[^5]。 |

## **2. 重構 C# 編譯體系、Managed Code Variants 與 mimalloc 記憶體突破**

如果說 Unity 6.5 透過靜態清理屬性為 CoreCLR 的編輯器生命週期奠定了基礎[^1]，那麼 Unity 6.6 則直擊編譯層與原生記憶體管理層的兩大沉痾：C# 前置處理符號的語意重疊，以及傳統 C++ 記憶體配置器中的多執行緒鎖競爭（*lock contention*）[^23]。

### **2.1 將託管程式碼與原生二進位檔案解耦：棄用 UNITY_64、DEVELOPMENT_BUILD 與 Managed Code Variant 矩陣**

在 Unity 現代建置架構中，C# 程式碼僅會被編譯**一次**以產生託管組件（*managed assemblies*），隨後在多個不同的原生二進位檔案（*native binaries*）間共用——例如單次 Android 建置會從同一份 C# 編譯產物中同時封裝 32 位元 ARMv7 與 64 位元 ARM64 架構[^23]。因此，編譯期符號 `UNITY_64` 在多架構建置中已完全失去意義（事實上，`UNITY_64` 在 Android、iOS、UWP、QNX 或 Embedded Linux 上從未被定義過）[^23]。同理，`DEVELOPMENT_BUILD` 同時承載了三個相互衝突的職責：開啟高開銷安全檢查、開啟輕量級 Profiler 採樣，以及試圖在編譯期猜測原生二進位檔案（`UnityPlayer.dll`、`libunity.so`）是否為開發版本——而當除錯工程師將開發版原生二進位檔案替換進商業封包時，這項假設極易被打破[^23]。

自 Unity 6.6（6000.6.0a5–6.0a6）起，Unity 正式將 `UNITY_64` 與 `DEVELOPMENT_BUILD` 標記為過時，同時部署了 Roslyn 靜態分析器，在所有 `#if` 指令或 `[Conditional(...)]` 屬性處發出 **UAC0008**（針對 `UNITY_64`）與 **UAC0009**（針對 `DEVELOPMENT_BUILD`）警告[^5]。在 Unity 6.6 中，這兩個舊符號仍由系統產生以維持相容，除非專案開啟了將警告視為錯誤（*Warnings as Errors*）的編譯選項導致建置立即中斷[^5]。針對 Unity 7.0（曾標註為 Unity 6.8）的淘汰節點，需注意 Unity 計畫中的一項重要調整：儘管 6.6 升級文件最初預計將使用這兩個符號變為硬性編譯錯誤[^5]，但 2026 年 10 月更新的 Unity 7.0 官方破壞性變更公告已確認，這兩個符號將**徹底停止產生**，但仍會繼續觸發編譯器警告而非直接報錯，以免遷移舊程式碼時出現靜默失效[^18]。

取代舊機制的是 **Managed Code Variant** 設定（位於 *Project Settings > Player > Other Settings > Managed Code Variant*，亦可透過程式碼 `PlayerSettings.SetManagedCodeVariant` 控制），其包含 4 個逐級包含（*inclusive*）的層級，實現了將 C# 診斷組態與 *Development Build* 核取方塊（後者仍負責控制選用開發版或發佈版 C++ 二進位檔案）徹底分離[^23]。

![Managed Code Variant 四層級矩陣（Debug、Checked、Instrumented、Release）及受其控制的 Unity 內部診斷子系統](/assets/img/posts/2026-12-15/unity-6-6-managed-code-variant-matrix-en.png){: .shadow .rounded-10 }
_圖 2：Managed Code Variant 4 個層級、對應定義的 C# 前置處理符號以及在預設 Release 變體中被裁剪的診斷子系統對比。_

這項設計最容易令人措手不及的次生影響在於**對 Unity 內建套件的靜默行為改變**。即便專案自身原始碼完全未使用 `#if DEVELOPMENT_BUILD`，若 *Development Build* 保留預設的 Release 變體，建置產物也將不再包含 SRP 除錯覆蓋層、Rendering Debugger 執行期資源、Render Graph Viewer、Render Graph 合法性驗證器、不相容物件洋紅著色通道（*magenta incompatible objects pass*）、Frame Debugger 支援、Volume 面板、`ScriptableRenderPass.profilingSampler` 效能採樣點、Unity Physics 完整性檢查、Entities Journaling 資料、Adaptive Performance 日誌、AR Foundation 警告以及 PolySpatial 驗證器[^5]。反之，非開發狀態的 *Release* 建置如今會自動剔除過去隨附的除錯顯示著色器變體（*debug-display shader variants*），進而削減著色器變體數量並縮減建置大小[^5]。

為精確重構程式碼並確保跨越多個引擎版本的向後相容性，開發者需依序遵循以下四項規則[^5]：

1. **使用執行期檢查 `IntPtr.Size` 取代 `UNITY_64`：** 由於原生二進位檔案的指標位寬在 C# 編譯階段尚未確定，應將所有 `#if UNITY_64` 程式碼區塊替換為執行期條件 `if (IntPtr.Size == 8)`（64 位元）或 `if (IntPtr.Size == 4)`（32 位元），或改寫為與指標位寬無關的程式碼[^5]。
2. **依語意目的拆分 `DEVELOPMENT_BUILD`：** 將安全檢查、驗證與斷言（*assertions*）遷移至 `#if UNITY_ENABLE_CHECKS`（在 Debug/Checked 層級開啟；由於編輯器預設定義了該符號，可刪去多餘的 `UNITY_EDITOR ||` 分支）。將 Profiler 埋點、除錯物件命名及診斷日誌程式碼遷移至 `#if UNITY_INCLUDE_INSTRUMENTATION` 或 `[Conditional("UNITY_INCLUDE_INSTRUMENTATION")]` 屬性（在 Debug/Checked/Instrumented 層級開啟）[^5]。
3. **使用 `Debug.isDebugBuild` 而非前置處理旗標保護敏感邏輯：** 商業發佈版本（*non-development Player*）仍可能使用 Checked 變體編譯以收集現網診斷資訊。因此，任何絕不能洩漏至商業二進位封包中的敏感邏輯（例如可能暴露驗證權杖的日誌）必須使用執行期分支 `Debug.isDebugBuild`，而不能依賴 `#if UNITY_ENABLE_CHECKS`[^5]。
4. **更新建置管線 API 並支援多版本相容：** 在自訂 SRP 處理器中，將已過時的 `CoreBuildData.developmentBuild` 屬性（現恆傳回 `false`）替換為 `CoreBuildData.useDiagnosticChecks`[^5]；將 `BuildOptions.ForceEnableAssertions` 替換為 `PlayerSettings.SetManagedCodeVariant(target, ManagedCodeVariant.Checked)`[^23]。對於同時面向 Unity 6.5 及以下和 6.6+ 的共用套件，使用 `#if UNITY_6000_6_OR_NEWER` 包裹條件編譯指令[^5]。

### **2.2 預設 Fast Enter Play Mode、CoreCLR 路線圖現實與 AutoStaticsCleanup 的權衡**

自 Unity 6.6 起，所有新建專案均預設啟用 **Fast Enter Play Mode（FEPM）**，即採用 *Reload Scene Only / Do not reload Domain* 組態[^2]。從 6.5 升級至 6.6 的專案仍保留原有組態以避免狀態突變引發故障[^25]，但技術團隊應充分利用 6.6–6.7 LTS 階段清除對網域重載（*Domain Reload*）的相依性，因為該機制將在 Unity 7.0 基於 CoreCLR 的 `AssemblyLoadContext`（ALC）模型下被永久移除[^2]。

Unity 工程團隊特別澄清了一項關鍵技術事實：**Unity 6.6 不支援 C# 14 或 .NET 10**，因為 Unity 6.6 與 Unity 6.7 LTS 依然運作於 Mono 虛擬機之上，遵循 .NET Standard 2.1 與 C# 9 的 API 表面規範（部分純編譯器層面的 C# 10 特性可透過專案組態或 `asmdef` 手動開啟）[^15]。儘管 Unity 6.6 內建的 Project Auditor 新增了自動靜態變數清理分析器（*auto statics cleanup analyzer*）[^6]，社群技術討論仍指出了 `[AutoStaticsCleanup]` 的實際侷限性：自動重設所有靜態變數可能導致程式碼載入耗時退化至接近舊版 Domain Reload 的水準，破壞刻意跨工作階段保留的靜態快取結構，並迫使系統在每次進入/離開 Play Mode 時重新計算快取[^27]。更穩健的做法仍是減少全域靜態狀態，並圍繞物件生命週期明確組織初始化與清理邏輯，而非過度依賴自動掃描抹除機制[^28]。

### **2.3 預設原生記憶體配置器 mimalloc 與基礎設施效能突破**

繼在 Unity 6.5 中作為預設關閉的實驗性選項測試後，微軟開源記憶體配置器 **mimalloc** 在 Unity 6.6 中正式成為全平台（iOS 除外，iOS 直接使用作業系統原生配置器）的**預設主原生記憶體配置器（*Main Allocator*）**[^24]。這項變更對遊戲邏輯程式碼完全透明（無需修改 C# 程式碼），且僅作用於原生/非託管記憶體層（*native & unmanaged memory*，如紋理、網格、`NativeArray`、Job System 及引擎內部資源），不會改變 C# 託管垃圾回收器[^24]。

帶來大幅效能躍升的架構根源在於舊版 `DynamicHeapAllocator` 的瓶頸：儘管小記憶體區塊（≤64 位元組）經由無鎖的 Bucket Allocator 配置，且主執行緒擁有獨立的 Dynamic Heap（TLSF），但所有輔助執行緒（Job Workers、算繪執行緒、非同步載入執行緒）都必須爭搶**同一個由互斥鎖（*lock*）保護的 Dynamic Heap**[^24]。隨著現代遊戲廣泛擴展多執行緒平行處理，鎖競爭導致的作業系統層級執行緒暫停與喚醒開銷甚至超過了記憶體配置本身的時間[^24]。`mimalloc` 透過**依執行緒隔離的獨立堆積（*per-thread heap*）結合無鎖快路徑（*lock-free fast path*）**徹底消除了這一瓶頸[^24]。

![mimalloc 與 DynamicHeapAllocator 在單執行緒、12 執行緒及跨執行緒 8 項基準測試中的原生記憶體配置延遲對比圖表](/assets/img/posts/2026-12-15/unity-6-6-mimalloc-performance-benchmarks-en.png){: .shadow .rounded-10 }
_圖 3：預設 `mimalloc` 與 `DynamicHeapAllocator` 在 8 項基準情境下的原生記憶體配置延遲對比，以及 DXC 建置耗時縮短與 Content Directories 容量縮減數據。_

對於上述量化數據的證據邊界需要建立客觀預期：Unity 尚未公佈面向行動裝置的完整獨立基準測試報告，而上述詳盡的定量數據源自社群在 Windows Standalone Release 建置上執行的合成微基準測試（*synthetic microbenchmark*，版本 `6000.6.0f1`，Intel i7-8750H 6 核 12 執行緒，Mono + Burst，高頻呼叫基於 `Allocator.Persistent` 的 `UnsafeUtility.Malloc`/`Free`）[^24]。由於這是一項高強度隔離測試且尚未在實體 Android 硬體上完成交叉驗證[^24]，實際完整遊戲中的幀率提升幅度將與專案多執行緒原生記憶體配置的密集程度成正比。值得肯定的是，在 Unity 調校後的 `mimalloc` 組態下，實體記憶體佔用（RSS）被實測與以往持平或更低[^24]。在升級後進行記憶體稽核時需注意兩項技術細節：Profiler API 報告的 `allocated` 與 `reserved` 指標僅反映內部記帳狀態，並不等同於實體 RAM[^24]；工程師可透過啟動參數 `-log-memory-performance-stats` 在編輯器/播放器關閉時輸出詳細報告，或在 *Project Settings > Memory Settings > Main Allocator > Mimalloc*（儲存於 `ProjectSettings/MemorySettings.asset`{: .filepath}）中暫時關閉 `mimalloc` 以進行回歸對比[^24]。

與 `mimalloc` 並行，Unity 6.6 的 C++ 基礎設施層還引入了兩項極具實用價值的維運升級：支援向 `ProjectName/Logs/Editor.jsonl`{: .filepath} 輸出 JSON Lines 結構化日誌的**多執行緒 C++ 日誌框架（*C++ logging framework*）**（可在 *Preferences > Enable logging framework & Enable JSON logging* 中開啟）[^6]，以及顯著縮減 WebGL Player 執行期體積並降低 Android 與 iOS 建置大小的**二進位程式碼體積最佳化（*Code build size optimization*）**[^6]。

## **3. 序列化體系大改造：原生 Dictionary 序列化、Roslyn 分析器與棄用 com.unity.serialization**

Unity 6.6 的序列化（*serialization*）系統迎來了期待多年的里程碑：原生支援 `System.Collections.Generic.Dictionary<TKey, TValue>`，並配套提供在 IDE 內即時執行嚴格資料驗證的靜態分析器[^2]。儘管新體系大幅減少了樣板程式碼，但也引入了嚴苛的結構約束、Prefab 覆寫索引偏移風險，以及與部分舊版自訂字典類別的實際衝突預警。

### **3.1 原生 Dictionary 序列化架構與 UAC1000–UAC1022 規則體系**

不同於標準資料類型在宣告為 `public` 時即自動序列化，**Unity 6.6 中的字典序列化採用嚴格的選擇加入機制（*strictly opt-in*）**[^35]。欄位的宣告類型必須精確為 `Dictionary<TKey, TValue>`，位於 `MonoBehaviour`、`ScriptableObject` 或帶有 `[Serializable]` 的巢狀類別/結構中，且**即使宣告為 `public` 也必須明確標註 `[SerializeField]`**[^35]。若 `public` 字典欄位遺漏 `[SerializeField]`，Unity 在儲存場景或進入 Play Mode 時將完全忽略該資料，同時分析器會拋出 `UAC1015` 警告[^35]。

全新的序列化規則分析器（*Serialization Rules Analyzer*）在編譯期完整涵蓋了 **UAC1000–UAC1022** 診斷代碼範圍[^34]。技術團隊應在 6.6 分支內徹底清零此類警告，因為 **Unity 7.0 會將不一致的序列化組態警告直接升級為硬性編譯錯誤**[^18]：

| 診斷代碼 | 核心檢查規則 | 嚴重層級 / 技術說明與修復方案 |
| :---- | :---- | :---- |
| `UAC1000`–`UAC1002` | `[SerializeReference]` 類型、`public` 欄位或繼承鏈中間類別缺失 `[Serializable]`[^34]。 | **Warning。** `[Serializable]` 不可自動繼承；需在繼承階層的所有類別中明確加入，或在組件層級使用 `[MakeSerializable]`[^34]。 |
| `UAC1003` / `UAC1004` | 將 `[SerializeReference]` 標註在結構（**Error**）或基元類型/列舉（**Warning**）上[^34]。 | `struct` 始終採用內嵌（*inline*）序列化；標註 `[SerializeReference]` 會引發執行期錯誤[^34]。 |
| `UAC1005`–`UAC1008` | 序列化類別中存在直接或間接的自參照迴圈[^34]。 | 透過集合結構（`List<T>`、陣列）打破迴圈，或重構參照關聯模型[^34]。 |
| `UAC1009`–`UAC1011`、`UAC1017`、`UAC1018` | 不受支援的集合（`List<Dictionary<...>>`、鋸齒陣列：`UAC1009`）、不可序列化類型上的 `[SerializeField]`（`UAC1010`）、超過 32 位元的列舉（`UAC1011`）、元組（`UAC1017`，**Warning**），或與 `FormerlySerializedAs` 重名（`UAC1018`）[^34]。 | 如需放入 `List`/陣列，需將 `Dictionary` 包裹在 `[Serializable]` 類別/結構中；更換為合法的可序列化類型或消除重名[^34]。 |
| `UAC1012`、`UAC1016` | `Dictionary` 的鍵/值為介面或抽象類別（透過 PPtr 儲存的 `UnityEngine.Object` 子類別除外：`UAC1012`）或不可序列化類型（`UAC1016`）[^34]。 | **Error**（若同一欄位已觸發 `UAC1012`，則抑制 `UAC1016`）。改用帶有 `[Serializable]` 的具體類型[^34]。 |
| `UAC1013` | `Dictionary` 的鍵類型實作了 `IEnumerable`（或作為鍵的結構中包含 `IEnumerable` 欄位）[^34]。 | **Error。** 唯一例外是 `string`[^35]。可變集合會在物件反序列化還原時破壞雜湊值[^34]。 |
| `UAC1014`、`UAC1015` | 在 `Dictionary` 上標註 `[SerializeReference]`（`UAC1014`），或 `public` `Dictionary` 欄位缺少 `[SerializeField]`（`UAC1015`，**Warning**）[^34]。 | 改用純 `[SerializeField]`；若有意不儲存 `public` 欄位，則標註 `[NonSerialized]`[^35]。 |
| `UAC1019`、`UAC1020` | 作為鍵/值的結構包含 `[SerializeReference]`（`UAC1019`），或作為**鍵**的類別包含 `[SerializeReference]`（`UAC1020`）[^34]。 | 需注意細微差異：包含 `[SerializeReference]` 的類別禁止作為**鍵**，但**允許作為值（`TValue`）**[^35]。 |
| `UAC1021`、`UAC1022` | `[DictionaryDisplayForType]` 屬性指向了錯誤的目標類型或放置於錯誤的組件[^34]。 | 必須精確瞄準 `Dictionary<TKey, TValue>`，且放置於定義鍵或值類型的同一組件內[^34]。 |

在效能與工具擴充層面：所有用作字典鍵的自訂類別或結構均必須覆寫 `Equals` 與 `GetHashCode`（否則類別將按參照比較導致重載後查詢失效，而結構則會退化為反射進而引發嚴重效能下降）；作為鍵的結構還應額外實作 `IEquatable<T>` 以避免裝箱配置（*boxing allocations*）[^35]。新版雙欄 Inspector 介面支援透過 `[DictionaryDisplay(keyLabel, valueLabel, keyColumnFraction)]` 進行客製化，但目前仍存在四項操作限制：不支援多物件同時編輯（*multi-object editing*）、缺乏內建搜尋/篩選列、排序顯示的遞迴深度上限為 8 層，且在 Inspector 中的排序完全不會改變底層儲存順序[^35]。當資料中存在重複鍵或空鍵（`null`）時，執行期僅載入重複鍵的第一筆記錄並捨棄所有空鍵項目，同時向 Console 輸出警告；編輯器工具可透過 `SerializedProperty.GetDictionaryIgnoredEntries()`（傳回 `duplicateEntryIndices`、`nullKeyEntryIndices`）擷取被忽略的索引[^35]。

### **3.2 維運陷阱：Prefab 覆寫索引偏移與 MemoryStream 損壞故障**

在 Unity 6.6 中部署原生字典時，有兩項必須納入控管流程的實戰風險：

第一項是**Prefab 覆寫索引偏移陷阱（*Prefab override index shifting*）**。Unity 依照**序列化的陣列儲存索引**記錄字典在 Prefab 執行個體（*Prefab instance*）上的變更，機制與 `List<T>` 相同[^35]。然而，Inspector 預設依按鍵排序後的順序展示各列。當企劃人員在根 Prefab 中增刪鍵時，底層儲存索引會發生靜默位移，導致子 Prefab 上的覆寫資料可能錯誤地套用到其他鍵上[^35]。在進行 Prefab 排查與除錯時，工程師需右鍵點擊欄標題並啟用 **Show Serialized Order (Global)** 以檢視真實的底層儲存順序[^35]。

第二項是**與部分遺留 SerializableDictionary 類別發生衝突的風險**。儘管 Unity 官方升級文件聲明舊版自訂字典方案（繼承 `Dictionary` 或搭配雙清單實作 `ISerializationCallbackReceiver`）仍可與新系統並行運作[^5]，但已有開發者在將專案從 6.5.4f1 升級至 6.6.0f1 後回報了一起實地故障：編輯器隨機崩潰並彈出 `"The file 'MemoryStream' is corrupted! Remove it and launch unity again!"` 提示，且 `Editor.log` 中未留下任何堆疊軌跡[^37]。在該案例中，刪除 `Library/`{: .filepath} 或執行 `ForceReserializeAssets()` 等常規手段均告無效，直至作者將全部舊版 `SerializableDictionary` 類別遷移為原生 `[SerializeField] Dictionary<TKey, TValue>` 後故障才徹底消失[^37]。雖然這只是特定專案回報的個案，尚未確認為所有第三方字典套件的普遍缺陷，但大量使用自訂字典的團隊仍應在升級分支上儘早驗證編輯器的穩定性。

從舊版字典類別向原生字典遷移資料時，切勿在複製資料前刪除舊欄位（否則將遺失全部已序列化資料）[^5]。必須以不同名稱並行宣告新欄位（切勿複用由 `ISerializationCallbackReceiver` 自動填入的執行期欄位），然後依**嚴格的相依順序**執行一次性的編輯器遷移腳本[^38]：

1. 首先遷移所有 **ScriptableObject** 資產（因其不從其他資產繼承資料）[^38]。
2. 依照繼承譜系順序遷移 **Prefab**（先根 Prefab 與巢狀 Prefab，再處理 Prefab Variant），僅對實際存有獨立修改值的元件記錄變更，並呼叫 `PrefabUtility.RecordPrefabInstancePropertyModifications` 以保留合法的執行個體覆寫[^38]。
3. 最後遷移 **Scene**，核驗所有物件的資料完整性無誤後，再移除舊欄位與 `ISerializationCallbackReceiver` 介面[^38]。

### **3.3 棄用 com.unity.serialization 套件及替代方案**

隨著 `com.unity.entities` 徹底剝離對 `com.unity.serialization` 的相依性，該套件在 Unity 6.6 中被正式標記為過時（*deprecated*）[^7]。仍在使用 `com.unity.serialization` 解析 JSON 或進行自訂二進位檔案讀寫（例如按偏移量讀取存檔而無需將整份檔案載入 RAM）的專案，可採取短期緩衝方案，將該套件直接嵌入專案本地目錄以避免編譯立即中斷[^7]。從長遠來看，Unity 建議遷移至 `System.Text.Json`、Odin Serializer 或 MemoryPack，而技術社群也推薦採用 GenJson（基於 UTF-8/UTF-16 Span 的零 GC 配置解碼）或結合 `FileStream` / `AsyncReadManager`（自 6.5 起已整合 DirectStorage）來滿足分段二進位檔案讀取需求[^7]。

## **4. 圖形管線重構、DXC 著色器編譯器與光照烘焙架構演進**

Unity 6.6 的圖形板塊（URP/HDRP 17.6）持續推進管線精簡路線，向以 URP 為核心的統一算繪架構靠攏[^39]。Built-in Render Pipeline（已在 6.5 棄用）將繼續維持至 6.7 LTS 生命週期結束（標準支援至 2028 年底，Enterprise/Industry 延至 2029 年底），隨後在 Unity 7.0 中被徹底移除；HDRP 則處於以穩定性及 Nintendo Switch 2 支援為重點的維護模式[^18]。

### **4.1 徹底移除 Dynamic Batching 與清理 DebugState 體系**

在 6.5 版本被標記為過時後，基於 CPU 的動態網格合批技術（**Dynamic Batching**）已在 Unity 6.6 中被**徹底移除**[^5]。所有仍相依於 Dynamic Batching 的專案必須將減少繪製呼叫（*draw calls*）的策略重構為 **SRP Batcher**、**GPU Resident Drawer（GRD）**、`BatchRendererGroup`（BRG）或 **GPU Instancing**[^42]。在 URP 6.6 中啟用 GPU Resident Drawer 時需嚴格滿足前提條件：採用 Forward+ 或 Deferred+ 算繪路徑且支援 Compute Shaders（不支援 OpenGL ES，將回退至標準路徑）、關閉 Static Batching 以避免網格鎖定、將 `BatchRendererGroup Variants` 設為 *Keep All*，並避免使用 `MaterialPropertyBlock`（會導致靜默合批打斷）[^42]。作為補償，Unity 6.6 顯著增強了圖形可觀測性，包括**將 GPU Resident Drawer 遙測資料直接整合進 Rendering Profiler**、**在 Frame Debugger 的 Constant Buffer 中即時顯示欄位名稱與執行期數值**，以及在 Project Auditor 中新增 **URP Settings Analyzer**[^2]。但需特別留意初始版本 6000.6.0f1 中的一項嚴重回歸缺陷：開啟 GPU Resident Drawer 進行增量場景載入（*additive scene loading*）時，編輯器與建置產物均會 100% 崩潰；社群使用者已確認該缺陷**自 6000.6.2f1 起獲得修復**[^47]。

在圖形原始碼層，`com.unity.render-pipelines.core` 中遺留的 **Rendering Debugger** 狀態儲存系統（6.5 遷移至 UI Toolkit 期間曾並行保留）現已標註 `[Obsolete(..., true)]`，引發**硬性編譯錯誤**[^5]。`DebugState`、`DebugState<T>`、`DebugStateBool`、`DebugStateInt`、`DebugStateFloat`、`DebugStateColor`、`DebugStateVector`、自訂繪製器 `DebugUIDrawer` 以及 `DebugStateAttribute` 和 `LegacyStyles` 均已無法編譯[^5]。擁有自訂 DebugUI 面板的團隊必須將狀態遷移至實作了 `IDebugDisplaySettingsData` 與 `ISerializedDebugDisplaySettings` 的 `[Serializable]` 類別（透過 `DebugDisplaySerializer.GetOrCreate()` 存取），並在 `DebugUI.Widget` 子類別中直接覆寫 `protected override VisualElement Create()` 以使用 UI Toolkit 繪製介面[^5]。

### **4.2 DirectX 12 編譯器（DXC）、Shader 常數與快取前置處理器**

Unity 6.6 正式允許在 Windows DirectX 12 平台上將 **DirectX Shader Compiler（DXC）** 用於生產環境的著色器編譯（Vulkan 與 Metal 的 DXC 支援仍處於實驗階段）[^48]。DXC 解鎖了 **Shader Model 6** 特性，包括原生 16 位元資料類型（*native 16-bit*）與波前操作（*wave operations*），編譯速度顯著快於舊版 FXC，產生的著色器檔案更精簡，且與 **Microsoft PIX**、**RenderDoc** 等現代 GPU 除錯工具相容性更佳[^2]。全域組態位於 *Build Profiles > Graphics Settings > Shader Build Settings > Shader Compiler Backend Selection*（Direct3D12 → DirectX 12 Compiler (DXC)），亦可透過 `#pragma use_dxc` 與 `#pragma never_use_dxc` 在單一 HLSL Pass 中覆寫[^48]。社群開發者（`stonstad`）在真實專案 *Survival Kids* 上結合 6.6 新版著色器建置系統與動態分支轉換（*dynamic branching conversion*）進行實測，記錄到全新建置（clean build）耗時從 **1 小時 46 分鐘驟降至 32 分鐘**（縮短 69.8%）[^2]。

然而，啟用 DXC 會帶來三項必須嚴格控管的基礎設施影響。首先，**DXC 不相容 DirectX 11**：若 Graphics API 清單中同時包含 DX11 與 DX12，Unity 將被迫**並行編譯兩套完整的著色器**（一套 FXC 供 DX11，一套 DXC 供 DX12），大幅拉長建置時間並膨脹發佈封包；因此僅應在純 DX12 組態下全域啟用 DXC[^6]。其次，多個開發團隊回饋將 DXC 編譯器選項置於各個 *Build Profile* 內而非全域專案設定，容易在專案級圖形設定（如 HDR Display Output）變更時因 Profile 覆寫未自動同步而產生組態偏移[^47]。最後，儘管 Unity 內建著色器已適配 DXC，所有自訂 HLSL 著色器仍需逐項排查以下語法約束與靜默數學行為差異[^48]：

| HLSL 檢查項 | FXC（舊版）行為 | DXC（6.6）強制要求或行為偏差 |
| :---- | :---- | :---- |
| 覆寫 Constant Buffer 變數 | 有時允許直接修改 `cbuffer` 中的變數。 | 禁止修改；必須先將 `cbuffer` 值複製至區域變數後再作修改[^48]。 |
| 舊版語意（*Semantics*） | 接受 `COLOR`、`POSITION`、`VFACE`（`float`）。 | 必須改用 `SV_Target`、`SV_Position`、`SV_IsFrontFace`（`boolean`）[^48]。 |
| 向量隱含截斷 | 允許 `float a = uv.xy`。 | 編譯報錯；必須明確指定分量 `uv.x` 或 `uv.y`[^48]。 |
| `Texture2DMS` 與 UAV | 允許省略採樣數的 `Texture2DMS<float4>`；`RWBuffer` 可省略暫存器綁定。 | 必須宣告採樣數（`Texture2DMS<float4, 4>`）並指定與 `Graphics.SetRandomWriteTarget` 匹配的暫存器 `: register(uN)`[^48]。 |
| 函式資源參數 | 允許在函式參數清單中傳遞 `StructuredBuffer`。 | 必須在函式外部的全域作用域中宣告 `StructuredBuffer`[^48]。 |
| `atan2(0, 0)` 函式偏差 | 傳回 `NaN`。 | 傳回 π / 2（可能靜默改變依賴 `isnan` 檢測的著色器效果）[^48]。 |
| `round(0.5)` 函式偏差 | 對常數傳回 `1.0`，對變數傳回 `0.0`。 | 統一傳回 `0.0`（遵循現代銀行家捨入至偶數標準）[^48]。 |

除 DXC 外，Unity 6.6 在 *Graphics Settings* 與 *Build Profiles* 中新增了 **Shader Constant Defines**，允許依平台注入不同的前置處理常數（包裹在 `#ifndef ... #define ... #endif` 中），進而避免產生冗餘著色器變體[^50]。與此同時，**Surface Shader** 程式碼產生器正式切換為具備快取的前置處理器（*caching preprocessor*），要求團隊複查遺留著色器中的複雜巨集定義[^5]。在美術工具層面，VFX Graph 現已支援直接從輸出區塊產生相容的 Shader Graph，並從 Subgraph 存取提升屬性/關鍵字（*promoted properties/keywords*）；Shader Graph 新增前置處理指令及 Subgraph 過時標記；Built-in Particle System 則新增 5 個節點及支援 Mesh Particles GPU Instancing 的 URP 粒子著色器樣板[^2]。

### **4.3 URP 晶片上深度緩衝讀取（FetchSceneDepth）**

承接 6.5 版本的 *On-Tile Post Processing* 技術[^1]，URP 6.6 新增了透過 **input attachment** 機制直接從 GPU 晶片上記憶體（*on-chip tile memory*）讀取當前像素深度值的能力，無需再將深度緩衝匯出至主記憶體中的中間紋理後再行回採[^2]。在 Android 裝置及 XR 頭顯廣泛採用的分塊延遲算繪（*Tile-Based Deferred Rendering — TBDR*）架構 GPU 上，該機制顯著降低了深度霧效（*on-tile fog*）或深度煙霧等效果的記憶體頻寬消耗[^52]。

![傳統主記憶體 Depth Texture 採樣流程與 URP 6.6 晶片上記憶體 FetchSceneDepth 機制對比示意圖](/assets/img/posts/2026-12-15/urp-6-6-fetch-scene-depth-input-attachment-en.png){: .shadow .rounded-10 }
_圖 4：URP 6.6 在 DX12 與 Vulkan 下傳統經由主記憶體採樣 Depth Texture 與直接從晶片上記憶體（`On-Chip Tile Memory`）執行 `FetchSceneDepth` 的流程對比。_

這項特性的技術落地伴隨著四項嚴格約束：（1）僅限 **URP** 管線，且獨佔支援 **DirectX 12 與 Vulkan**（不支援 Metal；可透過 `SystemInfo.supportsDepthAttachmentAsInputAttachment` 在執行期動態檢測）；（2）需在 *Render Objects Renderer Feature* 中組態，於 *After Rendering Opaques* 及之後的算繪事件中勾選 *Depth* 與 *Set As Input Attachment*——需注意該旗標會覆寫 *Write Depth*、*Depth Test* 並忽略全部 *Stencil* 設定；（3）HLSL 程式碼中必須引入 `DeclareDepthTexture.hlsl`，宣告 `#pragma multi_compile _ _DEPTH_AS_INPUT_ATTACHMENT _DEPTH_AS_INPUT_ATTACHMENT_MSAA`（由 URP 在執行期自動啟用關鍵字），並呼叫 `FetchSceneDepth(fragCoord)` 或 `FetchSceneDepth(fragCoord, sampleIndex)`；以及（4）**Unity 不會自動產生回退分支**來改採常規深度紋理，因此著色器作者必須自行撰寫 `#else` 回退邏輯（或改用 Shader Graph 中的 *Fetch Scene Depth* 節點）[^52]。

### **4.4 棄用 Progressive CPU Lightmapper、向 Unity Compute Light Baker 遷移及延後項目**

烘焙全域光照（*Baked GI*）系統步入底層替換週期，**Progressive CPU Lightmapper** 在 Unity 6.6 中被正式標記為過時，並將在 Unity 7.0 中徹底移除[^5]。核心原因在於該後端相依於已停止維護的第三方函式庫，且缺乏對 Apple Silicon 與 Windows ARM 的原生支援（在未安裝 Rosetta 2 的 Apple Silicon Mac 上，Progressive CPU 根本無法運作）[^18]。

作為戰略替代方案，Unity 6.6 以選擇加入（*opt-in*）形式引入了 **Unity Compute Light Baker**（位於 *Project Settings > Graphics > Light Baker > Default Light Baker*），基於 SRP Core、Compute Shaders 與 **Unified Ray Tracing API** 建置[^2]。該後端負責產生 Lightmaps、Light Probes 及 Adaptive Probe Volume（APV）資料，在 GPU 支援時自動呼叫硬體光線追蹤（Lighting 視窗中的 *Hardware Ray Tracing*），在其他硬體上則回退至計算著色器模擬[^55]。新架構為大型場景帶來三大優勢：預設開啟的**直接在地形高度場（heightfield）上執行光線步進**機制（`GITerrainRayMarching`，避免稠密三角化網格，大幅削減大地形烘焙的記憶體佔用與耗時）、支援在 LOD Group 上選擇 **Global Illumination LOD** 層級，以及結合俄羅斯輪盤賭光線終止策略的隨機反鋸齒（*stochastic antialiasing*）[^55]。

在 6.6 中全面切換至 Unity Compute Light Baker 之前，圖形團隊應提前預判四項核心架構限制。第一，新後端僅支援 **URP 與 HDRP**，完全不支援 Built-in Render Pipeline（BiRP 專案被迫繼續使用要求 OpenCL 1.2 及 ≥2 GB VRAM 的 Progressive GPU Lightmapper，儘管該後端同樣處於長期棄用規劃中）[^18]。第二，Unity Compute Light Baker 移除了獨立的 *Environment Samples* 選項，將環境與自發光表面（*emissive*）採樣統一併入 **Direct Sample Count**，這就要求燈光師提高直接採樣數以抑制雜訊，並因二進位輸出與 Progressive CPU 不同而重新更新全部基準對照圖（*golden image tests*）[^18]。第三，該後端暫不支援互動式光照貼圖預覽（*interactive lightmap preview* 會自動回退至 OpenCL GPU Lightmapper），且尚未支援在多顯示卡系統中指定特定 GPU 執行烘焙[^55]。第四，當運作在無硬體光線追蹤核心的模擬模式（*compute-emulated mode*）下時，當前烘焙速度仍慢於 Progressive GPU Lightmapper[^55]。

技術團隊還需準確區分**兩項原計畫於 6.6 發佈但已被 Unity 延期的圖形特性**：移除 **OptiX Denoiser** 並將 OpenImage Denoiser 轉為引擎模組（取消 `com.unity.rendering.denoising` 套件）已推遲至 **Unity 7.0**[^15]；而 **Unified Upscaling Framework**（透過 `IUpscaler` 統一編排 DLSS 4.5、FSR 3/4、MetalFX、STP 優先權清單）也已正式延後至 **Unity 6.7 LTS**（儘管社群使用者發現在 6.6 中部分原始碼已隱藏在巨集定義開關之後；值得注意的是，XR 社群回報 QA 已確認 6.7 LTS 初始版本的超解析度框架尚不支援 XR，若倉促切換將對 PCVR 專案造成嚴重回歸問題）[^58]。

## **5. 資產生態系重構：Content Directories、網格 Read/Write 強制約束與套件安全規範**

Unity 6.6 圍繞三大支柱對本地資產封裝、載入與建置分析流程實施了大刀闊斧的改造：**Content Directories**、**Build Analysis** 視窗，以及符合 *Unity Core Standards* 的**套件數位簽章**。

### **5.1 Content Directories：全面取代本地 AssetBundles**

**Content Directories** 系統的誕生旨在攻克本地 AssetBundles 的經典痛點：工作室無需在專案初期僵化地預設 Bundle 分組結構，也不再需要維護內部的資產去重工具[^2]。資產透過 **Root Assets** 宣告，由引擎自動去重（*automatic de-duplication*），並透過 `Loadable` API 以精簡粒度隨選載入與卸載單一資產[^6]。建置流程經由 `BuildPipeline.BuildContentDirectory` 觸發，並透過全新的 *Content Directory* Schema 及統一的 *Default Build Script* 直接整合進 **Addressables**——現有 Addressables 專案無需改動執行期程式碼，僅需右鍵執行 **Convert Schema(s) to content directories** 即可轉換本地分組，同時繼續保留 AssetBundles 用於遠端內容分發（*remote content*）[^2]。在社群成員（`stonstad`）分享的 Unity 6.6 實測案例中，遷移至 Content Directories 後，未壓縮資產總量從 **12 GB 銳減至 8 GB（-33.3%）**[^61]。

為避免套用 Content Directories 時出現執行期崩潰或建置時間激增，系統工程師必須嚴格遵守以下四項實施準則：

1. **嚴格的註冊與註銷生命週期：** 在執行期，每個內容目錄必須透過 `ContentLoadManager.RegisterContentDirectory(localPath)` 註冊一次（要求**支援同步檔案存取**）以取得 `ContentDirectoryHandle`[^62]。檢索順序採用**後進先出堆疊（LIFO）**模型——最後註冊的目錄將被最先查詢[^62]。卸載時必須嚴格遵循以下順序：對所有已載入資產呼叫 `Loadable.Release` → 卸載全部關聯場景（`SceneManager.UnloadSceneAsync`）→ 呼叫 `ContentLoadManager.UnregisterContentDirectory(handle)`（若仍有任何檔案處於開啟狀態，Unity 將報錯）[^62]。
2. **規避 StreamingAssets 重複匯入與程式碼裁剪（*Code Stripping*）陷阱：** 切勿將 `BuildContentDirectory` 的輸出路徑直接指向 `Assets/StreamingAssets`{: .filepath}，否則編輯器會立即對所有建置產物執行重新匯入（*re-import*）[^62]。應輸出至 `Assets/`{: .filepath} 之外的目錄（例如 `Builds/ContentDirectories`{: .filepath}），在 `BuildPlayerProcessor.PrepareForBuild` 階段透過 `BuildPlayerContext.AddAdditionalPathToStreamingAssets` 掛載至建置封包，同時透過 `BuildHistory` 與 `buildPlayerContext.AddPreviousBuildReportDirectory` 傳入上一次的內容建置報告目錄，以防 Unity Linker 誤刪必需的 C# 類型[^62]。
3. **TypeTrees 約束：** 若使用 `BuildContentOptions.DisableWriteTypeTree` 關閉 TypeTrees 以縮減體積，必須同時附加 `BuildContentOptions.SerializeUnityVersion` 旗標（缺少該旗標不僅會導致建置失敗，還會使每次小版本升級都更改所有檔案的雜湊）；Addressables 的 TypeTree Extract 剝離模式不支援 Content Directories；且在缺少 TypeTrees 時，Play Mode 下呼叫 `RegisterContentDirectory` 會拋出 `InvalidOperationException`[^63]。
4. **WebGL 虛擬檔案系統預載機制：** 由於瀏覽器僅能透過 HTTP 非同步提供 StreamingAssets，無法滿足 `RegisterContentDirectory` 的同步檔案存取要求，Web 建置必須在 `PrepareForBuild` 階段產生 `.manifest` 檔案並存放於 `Library/PlayerDataCache/WebGLPreloadedStreamingAssets`{: .filepath}，以便預載進 Emscripten 虛擬檔案系統（`/vfs_streamingassets`），同時注意清理舊版 manifest 檔案以避免封裝冗餘資料[^62]。

### **5.2 網格 Read/Write 硬性約束、Build Analysis 視窗與套件數位簽章**

Unity 6.6 中極易被忽略但會**直接導致建置失敗的變更**，是收緊了 3D 網格（*Mesh*）的 **Read/Write** 旗標驗證[^6]。在早期版本中，當網格被 **Particle System Shape** 模組、**Terrain Detail Mesh** 或 **Mesh Collider** 元件參照時，Unity 會在封裝期間自動為其開啟 CPU 可讀旗標——但這會拖慢建置速度[^33]。自 Unity 6.6 起，該自動兜底機制已被移除：所有未在資產匯入設定中明確勾選 Read/Write（據 URP 6000.6.2f1 現網回饋，Mesh Collider/Decal 還涉及 *Collision Mesh Generation*）的網格不僅會在 Inspector 顯示警告，還會**導致建置流程徹底失敗**[^6]。與此同時，實驗性 API `AssetDatabaseExperimental.OnDemandMode` 與 `ActiveOnDemandMode` 以及部分舊版 Scriptable Build Pipeline 內部 API 也已被移除[^15]。

為助力稽核日益複雜的封裝管線，Unity 6.6 基於 `Library/BuildHistory`{: .filepath} 歷史倉庫推出了 **Build Analysis** 視窗（*Window > Analysis > Build Analysis*）[^2]。每一次 Player 或 Content Directory 建置——包括失敗、被取消或中途崩潰的建置（`BuildResult.Pending`）——都會產生獨立的報告目錄，且支援從多台 CI 建置機彙整至統一目錄進行集中分析（儲存上限透過 `BuildHistory.BuildHistoryLimit` 控制）[^65]。新視窗提供快取複用率（*Cache Reused %*）、各建置階段耗時拆解、每個 Root Asset 的直接體積與拉取體積（pulled-in size）對比表、資產相依鏈以及不同 Content Directories 建置間的直接對比；同時開放了 `BuildHistory` API 與 `IPostprocessBuildWithContext` 回呼供 CI 自動化整合[^2]。

在軟體供應鏈安全（*Unity Core Standards*）方面，Unity 6.6 將**套件數位簽章**擴展至 `.unitypackage` 檔案及 UPM `.tgz` 匯出流程（支援圖形介面及 UPM CLI），將軟體套件與經過驗證的組織身分綁定[^2]。在內部或 Asset Store 分發資產的工作室需注意三項實務細節：解包未簽章的 `.unitypackage` 時會彈出中斷工作流的警告對話方塊；Unity 工程師（`erick_unity`）已確認 6.6 存在導致**匯出及簽章大於 2 GB 的 `.unitypackage` 失敗**的原始碼缺陷；此外，專案級主動套件攔截/允許原則（*Package Security Settings*）將於 Unity 6.7 LTS 起生效，因此逐步向帶數位簽章的 UPM 格式遷移已刻不容緩[^47]。另外，在 Windows 平台上，針對 Texture、Mesh 及 DOTS/Entities 資料的 **DirectStorage** 繼續在配備 NVMe 固態硬碟的 Windows 11 環境中發揮最佳效能（據 Unity 官方公佈與社群使用者實測回饋，自 6.5 起透過 `AsyncReadManager` 透明運作可降低高達 40% 的讀取延遲；需注意 Unity 並未使用 DirectStorage 的 GPU 解壓縮功能）[^2]。

## **6. ECS/DOTS 架構演進、統一 Hierarchy 視窗與網路基礎設施**

Unity 6.6 持續推進 *ECS for All* 願景，全面完成了 8 位元組 `EntityId` 識別遷移並附帶編輯器虛擬記憶體與中繼資料分頁最佳化，將實體管理介面整合進預設 Hierarchy 視窗，並啟動對 Entities 內部託管元件模式的清理[^19]。

### **6.1 棄用 Entities 6.6 託管元件與確定性驗證工具**

所有託管元件（*Managed Components*）相關 API 均已在 Unity 6.6 中標記為過時，且**將在 Unity 6.7 LTS 立即升級為硬性編譯錯誤**，倒逼 DOTS 專案必須及時完成重構[^19]。具體而言，所有類別形式元件（`class IComponentData`）及 `EntityManager.AddComponentObject`/`GetComponentObject`/`SetComponentObject` 存取方法都必須重構為非託管 `struct IComponentData`，並藉助 `UnityObjectRef<T>`（底層儲存 8 位元組 `EntityId` 並支援隱含指派）來持有對 `UnityEngine.Object` 的參照[^19]。對於既非 `UnityEngine.Object` 又不具備 *blittable* 特性的託管資料，開發者需採用 `ScriptableObjectHost` 烘焙模式（將託管值烘焙到中間 `ScriptableObject` 上再持有其 `UnityObjectRef`）[^19]；而繼承自 `UnityEngine.Component` 的 Companion Component 已於 6000.6.0b4 起提供直接替代方法 **`GetCompanion`** 來取代 `GetComponentObject`[^26]。同理，所有託管 `ISharedComponentData` 也必須轉為非託管結構並移除 API 呼叫中的 `Managed` 後綴；靜態分析器在偵測到共用結構中存在託管欄位時會拋出 **`EA0017`** 警告（可透過 `UNITY_DISABLE_MANAGED_SHARED_COMPONENT_WARNINGS` 暫時隱藏）[^19]。

除託管元件外，`com.unity.entities` 6.6 還落地了一系列底層最佳化：`PostLoadCommandBuffer` 已被棄用並遷移至 `SceneSystem.LoadParameters.ImportEntity`（將於 6.7 LTS 報錯，屆時升級指南亦指明了 `RequestSceneLoaded.ImportEntity`）[^19]；`EntityCommandBuffer` 的多次重播模式（*multi-playback*）已被棄用（將於 6.7 LTS 報錯，同時 ECB 建立實體操作現已直接傳回立即可用的 `Entity`）[^19]；舊版 **Entity Store V1** 被徹底移除[^19]；`Child` 緩衝區的內部容量（*internal capacity*）從 8 降至 0，`LinkedEntityGroup` 從 1 降至 0，以最佳化記憶體區塊（chunk）利用率；`EnabledMask.GetOptionalEnabledRef*()` 重新命名為 `GetEnabledRef*Optional()`；並新增 `ComponentLookup.EntityExists` / `BufferLookup.EntityExists`，用於在 Job 內部精確區分「實體不存在」與「元件不存在」[^75]。

在診斷與驗證工具方面，Entities 6.6 新增了三項實用工具：**`EntitySceneImporterDeterminismChecker.Check(path)`** 會自動對 SubScene 執行兩次匯入並比對輸出雜湊，進而捕獲導致修補包膨脹的非確定性 Baker（例如走訪 `HashSet`/`Dictionary` 或儲存隨工作階段變化的 `EntityId`）[^19]；**`IDebugOnAdded` 與 `IDebugOnRemoved`** 介面提供了可由 Burst 編譯的靜態回呼（`static void OnAdded(Entity entity, in T component)`），同時支援 `EntityManager` 與 ECB 重播並在 Release 建置中自動剔除，用以取代將在 Unity 7.0 移除的 `EntitiesJournaling`[^6]；此外還有 Memory Profiler 中清晰分類的記憶體標籤（`Entities`、`Collections`、`Entities Graphics`），以及 Systems 視窗中直覺展示 `UpdateBefore`/`UpdateAfter` 相依關係的 *Scheduling* 欄[^19]。

### **6.2 預設 Hierarchy 視窗與 Unity.Hierarchy 命名空間中的 49 項編譯錯誤**

**新一代 Hierarchy 視窗**（6.5 中曾為可選項）在 Unity 6.6 中正式成為**預設檢視**，支援在同一視窗內高效管理 GameObject、World、Runtime Entities、SubScene（支援 `t:LocalTransform` 元件篩選語法）及 UI Toolkit 元素，在大型場景下具備更佳效能以及橫向捲動與自訂欄位能力[^2]。獨立的 *Window > Entities > Hierarchy* 視窗已被棄用（並將在 Unity 7.0 徹底移除）[^6]。

伴隨這項標準化進程，**`Unity.Hierarchy` 命名空間下的 49 個 API**（6.0 至 6.5 期間處於警告狀態）依計畫在 Unity 6.6 中升級為**硬性編譯錯誤**，並將於 6.7 LTS 徹底刪除[^15]。自訂 Hierarchy 擴充工具必須對照以下核心對應表完成升級（同時提前清理將在 6.7 LTS 報錯的 `HierarchyExtensions` 與 `HierarchyWindow.InitializingView`）[^15]：

| 受影響的類別 / 結構 | Unity 6.6 編譯報錯的 API | 強制替代 API |
| :---- | :---- | :---- |
| `Hierarchy` | `RegisterNodeTypeHandler()`、`UnregisterNodeTypeHandler()` | `GetOrCreateNodeTypeHandler()`（移除 `Unregister`，已無作用）[^15]。 |
| `Hierarchy` | `GetAllNodeTypeHandlersBase*()`（3 個多載） | `EnumerateNodeTypeHandlersBase()`[^15]。 |
| `Hierarchy`、`HierarchyCommandList` | `SortChildren(in HierarchyNode, bool)` | `SortChildren(node)` 或 `SortChildrenRecursive(node)`[^15]。 |
| `HierarchyNodeTypeHandlerBase` | 帶 `Hierarchy` 參數的建構函式、`Dispose()`、`ChangesPending()`、`IntegrateChanges()` | 無參數建構函式、移除 `IDisposable`、直接向 `CommandList` 推入指令[^15]。 |
| `HierarchyFlattenedNodeChildren`、`HierarchyViewNodesEnumerable` | 整個舊版結構類型 | `HierarchyFlattenedChildrenEnumerable` 與 `HierarchyViewModelNodesEnumerable`[^15]。 |
| `HierarchyViewModel` | 所有拆分的 `*AllFlags` / `*AnyFlags` 變體（`HasAllFlags`、`HasAnyFlags`、`GetNodesWithAllFlags`、`EnumerateNodesWithoutAnyFlags`、`GetIndicesWith*`...）以及接收 `bool` 參數的 `Set`/`Clear`/`ToggleFlags` | 合併為統一方法群組（`HasFlags`、`HasFlagsCount`、`DoesNotHaveFlags`、`GetNodesWithFlags`、`GetIndicesWithFlags`、`EnumerateNodesWithFlags`...）並明確拆分為 `*Recursive`[^15]。 |

在 6.6 分支的現網穩定性方面，社群回報了 **IN-153033** 缺陷，表現為部分透過程式碼動態建立的 GameObject 在新版 Hierarchy 視窗中顯示不一致（暫時緩解措施：在設定中重新開啟 *Use Legacy Hierarchy*）[^69]；6000.6.0f1 版本存在 Advanced Search 中 `t:` 與 `t=` 篩選器失效的問題[^47]；以及每幀觸發 GC 配置的缺陷 **IN-153031**（在 `SimulationSystemGroup` → `SortSystems` → `GenerateMasterUpdateList` 處每幀產生 112 B 配置）[^69]。此外，FMOD、Amplify 及舊版 XR Interaction Toolkit 等多款熱門 Asset Store 外掛在從舊分支跨版本升級至 6.6 時，也因 TreeView API 變動及 `int` → `EntityId` 參數變化出現了編譯錯誤[^69]。

### **6.3 網路基礎設施互通（Unity Transport 6.6.0 與 Netcode for Entities 6.6.0）**

在網路傳輸層，**`com.unity.transport` 6.6.0** 新增了橋接類別 **`NetworkTransportInterface`**（位於 `Unity.Networking.Transport.NetcodeInterop` 命名空間），允許將任何為 *Netcode for GameObjects*（NGO）撰寫的 `NetworkTransport` 包裝進 Unity Transport 的 `NetworkDriver` 中——藉此即可透過 `INetworkStreamDriverConstructor` 將 Steam、Epic、WebRTC 等第三方傳輸層接入 *Netcode for Entities*[^78]。同時，`INetworkInterface` 不再要求 `unmanaged` 約束，致使 `WrapToUnmanaged` 方法成為過時介面[^78]。不過，網路架構師必須權衡效能代價：`NetworkTransport` 完全基於託管資料類型運作在主執行緒（*main thread*）上（適合處理複雜的連線交握流程），而對於高併發系統（超過 10 名玩家），能夠藉助 Job System 與 Burst 實現多執行緒處理的純 `INetworkInterface` 仍是首選方案[^79]。

針對 **`com.unity.netcode` 6.6.0**（Netcode for Entities），除了在 *Single World* 模式下為 Ghost Prefab 新增插值平滑（*interpolation smoothing*）特性外[^80]，團隊還需排查四項可能導致邏輯斷裂的行為變更：伺服器端 Ghost 產生記錄從 `BeginFrame` ECB 遷移至全新的 `PresentationGroup` ECB；`GhostAuthoringComponent` 的內容上移至基底類別；`GhostDistanceImportance` 縮放函式不再自動將 `baseImportance` 乘以 1000（改由 `GhostSendSystem` 自動套用 `GhostSystemConstants.ImportanceScalingMultiplier`）；以及記錄 Tick 的輸入系統須從 `NetworkTime.ServerTick` 遷移至 `InputTargetTick`，同時 `HostMigrationUtility` 更名為 `HostMigrationData`[^81]。值得注意的是，早期版本 6000.6.0f1–6000.6.2f1 在 `NetworkStreamReceiveSystem.cs`{: .filepath} 第 449 行存在嚴重回歸缺陷 **IN-150522**（錯誤呼叫 `networkStreamDriver.Disconnect` 而非 `driverStore.Disconnect`，導致僅斷開 Driver 0 且不向用戶端傳送斷線訊息）；該問題**已在 6000.6.3f1 中修復**[^82]。

## **7. UI Toolkit 介面基礎設施、2D 生態系、Graph Toolkit 與音訊**

Unity 6.6 徹底終結了自 Unity 6.0 延續至今的 UI Toolkit 遺留介面 API 過渡期，同時為 UI 與 2D 圖形均補齊了深度效能剖析工具。

在 **UI Toolkit** 中，兩項舊機制被**徹底刪除並立即引發編譯錯誤**：基於 **`UxmlFactory` 與 `UxmlTraits`** 的整套繼承式作者工作流已被移除——所有自訂控制項必須遷移至基於 Unity 序列化器的 `[UxmlElement]` 與 `[UxmlAttribute]` 屬性模型[^5]；同時 **`DefaultEventSystem.LegacyInputProcessor`** 也被移除，致使所有 `UIToolkitInputConfiguration.SetRuntimeInputBackend` 呼叫直接報錯（只需徹底刪除該呼叫，因其已無實際作用且無需替代方案）[^5]。在能力擴充方面，UI Toolkit 6.6 帶來了兩項重要的基礎設施級特性。首先是面向 **UI 網格與 UI Shader Graph 的自訂頂點資料（*Custom Vertex Data*）**，允許透過 `PanelSettings.extraVertexChannels`（執行期）或 `IPanel.extraVertexChannels`（編輯器）開啟擴充頂點通道（`ExtraVertexChannels`：`TexCoord1`–`TexCoord3`、`Normal`、`Tangent`），GPU 記憶體開銷為**每啟用一個通道每頂點增加 16 位元組**[^83]。開發者既可透過 `MeshGenerationContext.AllocateTempMesh(...)` 配置暫存網格，也可將由 Burst Jobs 產生的零拷貝 `NativeSlice<T>` 緩衝區直接傳入 `UIMesh` 並呼叫 `DrawMesh(ref UIMesh, Texture)` 進行繪製——需注意任何輔助通道的長度若與 `UIMesh.vertices` 不一致都將導致整條繪製指令被捨棄；而在 UI Shader Graph 中，Normal/Tangent/Bitangent Vector 節點必須設定為 **Object** 空間且僅在 **Vertex** 階段運作（經由 *Custom Interpolator* 傳入 Fragment 階段），其中 UV4–UV5 保留供內部使用[^83]。其次是全新的 **UI Toolkit Profiler 模組**，將介面幀耗時拆解為 7 張階段圖表（Pick All、Bindings、Update Style、Update Layout、Update Animation、Prepare Render、Render Panels），提供逐面板統計詳情（Events、Hierarchy Changes、Panel Changes），並明確標註**算繪合批打斷原因（*batch breaking reasons*）**[^33]。

在 **2D 生態系**中，URP 為 2D Lights 新增了 *Rendering Layer Masks* 支援，自動剔除未使用的 2D 光照著色器變體；允許使用 GPU Skinning 的 Sprite 透過 Shadow Caster 2D 投射 2D 陰影；新增貼合輪廓邊界的 **Delaunay subdivision** 網格劃分演算法；預設鎖定源自來源檔案的 Sprite 資料編輯；並新增三個專用 Profiler 模組（**2D Animation**、**Tilemap**、**2D Graphics**）[^2]。在編輯器擴充層面，Unity 6.6 允許透過 `ISupportsEditorTools`、`EditorToolContext` 與 `EditorTool` 將 Editor Tools 嵌入任意自訂 `EditorWindow`[^6]，在工具列新增 50 筆歷史選取記錄，並在匯入器層級支援 **Native Plug-ins 的 Define Constraints**[^6]。

對於基於 **Graph Toolkit** 開發內部工具的團隊，需特別警惕一項**靜默破壞性變更**：無類型連接埠（透過 `context.AddInputPort("name").Build()` 或 `AddOutputPort` 建立）上的 `port.DataType` 屬性過去傳回 `null`，如今改為傳回 **`typeof(Untyped)`**——所有未更新的 `port.DataType == null` 判斷分支都將產生邏輯錯誤[^33]。Graph Toolkit 同時新增了 `Graph.IsConnectionAllowed()`、`IPortBuilder.WithCapacity`、使用 USS 自訂節點外觀（`NodeAttribute.stylesheet`）、`GraphLogger` 以及 `INodeOption.TrySetValue`[^33]。至於 **Behavior**（行為樹 AI）套件，Unity 已正式將其轉為**僅穩定性維護模式（*maintenance mode*）**並縮減了社群支援團隊規模[^85]；特別針對 Behavior 1.0.16 版本，論壇使用者回報了行為圖在編輯器內運作正常但自 `6.6.0b6` 起在建置產物中完全失效的問題，因此在最終拍板升級前必須在實機建置上完成充分驗證[^86]。

在**音訊**方面，Unity 6.6 新增了對 2 階（9 聲道）與 3 階（16 聲道）Ambisonic 空間音訊的匯入支援，但仍需配合第三方或自研解碼外掛（*Ambisonic decoder plug-in*）使用[^6]。值得關注的是，社群在最終修補 **6000.6.12f1**（6000.2.15f1 同樣存在）上提交的一份效能實測報告指出：播放結束後的閒置 `AudioSource` 元件——尤其是路由至 `AudioMixerGroup` 時——仍會在 `AudioManager.Update` 中維持累計 CPU 開銷，在 500 個音源的測試情境下高達約 **4 ms**（未經過 Mixer 時約為 0.3 ms）[^88]。呼叫 `Stop()` 或將 `clip = null` 均無法消除該開銷；經作者驗證行之有效的方案是在 **`isPlaying == false` 時立即停用 `AudioSource` 元件**（可將 CPU 開銷從 4 ms 降至 0.1 ms 以下）[^88]。

## **8. 跨平台基礎設施影響、封裝工具鏈與 DevOps CI/CD**

向 Unity 6.6 的升級在發佈目標平台（*Target Platforms*）層帶來了最為劇烈的變革，其中尤為突出的是抬高 Android 圖形硬體門檻、啟動 Intel Mac 退場路線圖，以及面向商業環境解鎖 WebGPU。

### **8.1 Android 平台：OpenGL ES 3.1 硬性標準、原生崩潰約束與工具鏈**

Unity 6.6 對 Android 平台實施了三項直接的破壞性變更。首先，**徹底移除 OpenGL ES 3.0 支援**，將最低圖形標準提升至 **OpenGL ES 3.1**：自動產生的應用程式資訊清單檔案將強制寫入 `<uses-feature android:glEsVersion="0x00030001" />`，且 Player 不再初始化 ES 3.0 上下文[^5]。僅支援 ES 3.0 且缺乏 Vulkan 支援的裝置（據 Unity 分析數據約佔玩家總數的 0.4%，主要集中在舊款 Adreno 300 GPU）將被 Google Play 過濾且無法執行應用程式[^5]。`PlayerSettings.openGLRequireES31` 屬性被標記為過時（getter 恆傳回 `true`，setter 變為空操作，若開啟 *warnings-as-errors* 將觸發編譯報錯），必須將其移除[^5]。隨之而來的還有一項隱蔽的效能陷阱：原先的 *Require ES 3.1* 選項被替換為 **Use OpenGL ES 3.0 shaders**（對未曾開啟 *Require ES 3.1* 的升級專案預設啟用）；若關閉該旗標以從 `SHADER_API_GLES30` 切換至 `SHADER_API_GLES31` 關鍵字，**`MAX_VISIBLE_LIGHTS` 上限將從 16 翻倍至 32**，極有可能在中低階裝置上引發幀率驟降[^5]。

其次，**Legacy 與 Round 圖示支援被移除**——Android 現僅接受 **Adaptive Android icons**（需前往 *Player > Android > Icon* 檢查並清理舊圖示資產以消除警告）[^5]。第三，命令列參數 **`-androidChainedSignalHandlerBehavior`** 的 legacy 選項被徹底移除：原生程式碼崩潰（JNI 邊界處的 SIGSEGV）不再透過 `setjmp`/`longjmp` 包裝為 Java Exception，傳入舊參數會在 Logcat 中記錄錯誤並自動回退至預設行為[^5]。儘管這會破壞依賴 `try`/`catch` 捕獲原生崩潰的舊版 Java 程式碼，但卻根治了多執行緒崩潰訊號被攔截的問題，保障了 Google Play Console、Firebase Crashlytics、Bugsnag 與 Unity Cloud Diagnostics 的正常回報[^5]。與此同時，Android 6.6 為 Release 建置新增了 **Profileable Shell** 選項（允許藉助 Android 10 / API 29 起的 shell 工具及 Android 11 / API 30 起的系統服務進行貼近真實環境的剖析；上架商店前應關閉）、支援控制器震動（*gamepad rumble*），並在偵測到第三方外掛 `.so` 函式庫仍採用 4 KB 對齊而非 Android 15+ 要求的 **16 KB 頁面大小（page size）**標準時於建置期間發出警告[^6]。

| Android 工具鏈元件 | Unity 6.6（6000.6）標準支援版本 | 相容性與維運注意事項 |
| :---- | :---- | :---- |
| 最低 / 目標 Android 作業系統版本 | 最低 **Android 8.0（API 26）**；支援目標 **API 35 與 36**[^54] | Google Play 要求新上架或更新版本自 2026 年 8 月 31 日起至少面向 API 36（最遲可寬限至 2026 年 11 月 1 日）[^9]。 |
| Gradle 與 Android Gradle Plugin（AGP） | **Gradle 9.1.0** 與 **AGP 9.0.0**[^91] | 沿用自 6.5；AGP 9.0.0 經驗證最高支援至 compile SDK 36.1[^91]。 |
| Android NDK 與 OpenJDK | **NDK r27c（27.2.12479018）** 與 **OpenJDK 17**[^54] | 在整個 Unity 6000.0+ 系列中保持一致[^93]。 |
| SDK Build / CLI / Platform Tools | Build Tools **36.0.0**；CLI Tools **16.0**（6.6.0–6.6.7）→ **21.0**（6.6.8+）；Platform Tools **36.0.0**（6.6.0–6.6.3）→ **37.0.1**（6.6.4+）[^93] | **6000.6.0f1 安裝 API 37 缺陷：** 自動下載 API 37 時會產生重複目錄 `platforms\android-37.0-2`{: .filepath} 導致 `:unityLibrary:compileReleaseJavaWithJavac` 任務失敗；修復方式為同時刪除 `android-37.0` 與 `android-37.0-2` 後，改用 `sdkmanager.bat "platforms;android-37.0"` 重新安裝[^91]。 |

在行動 SDK 生態層面，2026 年下半年還同步發生了兩項重大基礎設施變遷：Google 於 **2026 年 9 月 26 日正式棄用 EDM4U，並於 2026 年 10 月 26 日封存凍結程式碼庫**——各工作室應逐步透過 UPM 遷移至 Unity 官方自研的 **External Dependency Manager（EDM 2.1.0）**（保持 XML 組態檔相容，支援 Gradle/CocoaPods/Swift Package Manager，移除 Pre-Gradle 解析並棄用 `VersionHandler`）[^94]；同時 **Unity IAP 4 已於 2026 年 6 月 8 日停止支援**，而 Unity 6.7 LTS 已將預設 manifest 切換至 **IAP 5**（最低要求 iOS 15+，Amazon App Store 轉為自訂商店流程，且不再內建傳統的 Windows Store/UWP 流程）[^96]。

### **8.2 Apple 生態系、Web 平台（WebGPU/Wasm64）、XR 與伺服器/DevOps 基礎設施**

在 **Apple 生態系**中，Unity 6.6 正式**棄用對 Intel 晶片 Mac（`x86_64`）的支援**，涵蓋全部三大元件：macOS 版 Unity 編輯器、macOS Standalone Player（含 Universal 選項）以及 iOS/tvOS `x86_64` 與 Universal 模擬器[^54]。Apple Silicon（M1 及以上）支援完全不受影響，但仍在運作 Intel Mac 節點的 CI/CD 管線必須規劃硬體更替，因為 Intel 架構將在 **Unity 7.0 中被徹底移除**[^18]。針對 iOS/iPadOS/tvOS（Unity 側最低要求 OS 15+、Xcode 16+——需注意 Apple App Store 已自 2026 年 4 月 28 日起強制要求 **Xcode 26+**），Unity 6.6 為屬於 **Swift Xcode Project Type** 的原生外掛新增了專用 Public API 模組（6.5–6.6 處於實驗狀態，將於 6.7 LTS 達到生產就緒；使用 Swift 撰寫的外掛需透過 `@_cdecl` 匯出 C 連結符號，且嵌入 Swift 執行期會略微增加 iOS 應用程式體積）[^6]。

在 **Web 平台**上，Unity 6.6 將 **WebGPU 從實驗階段正式推進至生產就緒支援狀態**[^6]。WebGL 2 仍是預設 API，但專案可將 WebGPU 置於 Graphics API 清單首位（保留 WebGL 2 作為底部回退方案），搭配 **WebGPU Device Filter asset** 精細控制允許啟用 WebGPU 的瀏覽器/硬體範圍，以及 **WebGPU Compatibility Mode** 為舊硬體提供自動降級支援（運作於 OpenGL ES 3.1 / D3D11）而不至於直接跌回 WebGL 2[^104]。藉助 Compute Shaders，WebGPU 直接在瀏覽器端解鎖了 GPU Resident Drawer、GPU Occlusion Culling、VFX Graph、STP 超解析度、APV 與 Compute Skinning 等特性[^104]。不過，Web 圖形工程師必須圍繞 WebGPU 的硬性限制重新設計程式碼：**不支援同步 GPU 回讀**（`Texture2D.GetPixels`、`ComputeBuffer.GetData`、`CaptureScreenshot` 均無法使用，必須改用 `AsyncGPUReadback`）；不支援 Async Compute、Dynamic Resolution、Cubemap Arrays、`RWBuffer`（改用 `RWStructuredBuffer`）、Wave Intrinsics、QuadShuffle、`Int64` 及 `Native16Bit`；對 barrier 指令施加了嚴格的執行緒一致性分析（*strict uniformity analysis*）；片段著色器輸出通道數必須大於或等於 `RenderTexture` 的通道數；單一著色器最多同時綁定 16 張紋理（對 Terrain 影響顯著）；且僅支援非定向烘焙 GI[^106]。

與 WebGPU 同步，Web 6.6 還推出了兩項重大升級：**WebAssembly64（Memory64）** 將堆積記憶體上限從 **4 GB 擴展至 16 GB**（自動啟用 WebAssembly 2023；由於會增加程式碼體積與執行期開銷，僅建議在應用程式確實超過 4 GB 時開啟；注意 `Wasm32` 目前僅支援原生 C/C++ 執行緒，尚不支援 C# 多執行緒）[^108]；以及 **Progressive Asset Loading**，支援優先同步載入首場景資產並在背景非同步載入後續場景（必須啟用 *Compression Format* 壓縮格式以避免多輸出檔案總體積膨脹，且須使用 `SceneManager.LoadSceneAsync` 取代 `LoadScene`）[^111]。

在 **XR** 板塊，**Adaptive Performance** 模組現已支援運作 OpenXR runtime 的裝置，而 **Meta Quest** 建置組態會自動套用新的著色器最佳化，例如光照迴圈自動展開（當 URP 設定 `Per Object Limit = 1` 時的 *Light loop unroll*）以及相機投影查詢最佳化[^33]。**Meta Quest 上存在一個隱蔽的圖形陷阱**：投影查詢最佳化預設假設相機始終使用透視投影（*perspective*）；若 Quest 專案中存在**正交相機（*orthographic*）**，則必須在 *Project Settings > Graphics > Shader Build Settings > Keyword Declaration Overrides* 中手動開啟 **`_META_QUEST_ORTHO_PROJ`** 關鍵字，否則將導致算繪異常[^112]。同時，團隊應儘快完成從 OculusXR（已在 6.5 棄用）向 **Unity OpenXR: Meta** 的遷移，因為 OculusXR 將在 Unity 6.7 LTS 中被徹底移除[^113]。

最後，針對 **Linux、嵌入式系統與 DevOps CI/CD**：QNX 平台新增了 IL2CPP 選項與擴充的視窗管理 API[^6]。在 **Desktop Linux** 上，Unity 6.6 官方僅支援 **Ubuntu 22.04 與 Ubuntu 24.04**（x64；Wayland 在 22.04 上支援 AMD，在 24.04 上亦支援 ≥550 驅動程式的 Nvidia 顯示卡）[^54]。在更新的 **Ubuntu 26.04** 上執行 6000.6.0f1 編輯器會立即以結束代碼 127 崩潰退出，原因是新系統已移除兩項舊版動態函式庫 ABI：`libxml2.so.2`（26.04 使用 `libxml2.so.16`）與 `libicu*.so.67` 套件（26.04 使用 ICU 78）——無需改動系統環境的局部修復方案是將四個 `.so` 檔案（`libxml2.so.2`、`libicuuc.so.67`、`libicudata.so.67`、`libicui18n.so.67`）複製至 `Editor/Data/Tools/`{: .filepath}，並透過 `patchelf --set-rpath '$ORIGIN'` 設定內部 RPATH[^115]。至於 **Unity DevOps Build Automation** 管線，務必留意**約 2026 年 12 月 21 日徹底下線 V1 API 端點**的時間節點（緊隨 2026 年 10 月移除非主機版 Windows 11 22H2、macOS Sonoma Silicon 及 Xcode 15.4–16.1 之後）——所有呼叫 V1 API 的自動化腳本必須緊急遷移至 **V2 API**[^101]。

## **9. 修補風險矩陣、版本選型建議與實戰遷移路線圖**

6000.6 系列的現網部署回饋顯示，早期修補與末期修補的穩定性存在極為懸殊的分化。精準選定中繼修補版本，可協助團隊完全繞開 2026 年 9–12 月修補週期內已被修復的嚴重回歸缺陷。

### **9.1 貫穿 6000.6.0f1–6000.6.12f1 修補序列的回歸稽核**

| 版本 / 節點 | 已記錄的缺陷編號 / 回歸故障 | 現網狀態與實際處置方案 |
| :---- | :---- | :---- |
| 6000.6.0f1 | 開啟 **GPU Resident Drawer** 進行增量場景載入（*additive scene loading*）時 100% 崩潰[^47]。 | **已於 6000.6.2f1 修復**；切勿使用 6.6.0f1–6.6.1f1[^47]。 |
| 6000.6.0f1 | **IN-150522**：`NetworkStreamReceiveSystem.cs`{: .filepath} 缺陷導致僅斷開 Driver 0，致使 Netcode for Entities 遺失斷線訊息[^82]。 | **已於 6000.6.3f1 修復**[^82]。 |
| 6000.6.0f1 | 單一專案回報的 `"The file 'MemoryStream' is corrupted!"` 崩潰，由舊版 `SerializableDictionary` 類別衝突引發[^37]。 | 儘早測試；如重現，將自訂字典遷移至原生 `[SerializeField] Dictionary<TKey, TValue>`[^37]。 |
| 6000.6.0f1 | **IN-152935**（Input System 每幀 GC）、**IN-153031**（`SimulationSystemGroup` 每幀 112 B 配置）、**IN-153033**（新版 Hierarchy 隱藏動態產生 GameObject）、Advanced Search `t:`/`t=` 篩選故障，以及 Android IL2CPP `--unsafe` CLI 參數報錯[^47]。 | 升級至最終修補版；若在高頻動態建立物件的專案中觸發 IN-153033，可暫時開啟 *Use Legacy Hierarchy*[^69]。 |
| 6000.6.6f1 | **IN-157894**：`GUIView.RepaintAll.PlayerLoopController` 存在嚴重回歸，導致編輯器 CPU 飆升與大量 GC 配置[^47]。 | 徹底跳過 6000.6.6f1，直接升級至 **6000.6.12f1**。 |
| 6000.6.12f1（最終版，2026/12/03） | 修復多項致命缺陷：Adreno GLES 崩潰（`UUM-147815`）、Android 17 摺疊螢幕旋轉異常（`UUM-152861`）、DX12 SRP Batcher Constant Buffer 釋放崩潰（`UUM-159253`）、Burst 連結器/網域重載缺陷（`UUM-161029`、`UUM-161724`、`UUM-162261`）及 Library 檔案損壞崩潰（`UUM-160491`）[^3]。 | **6.6 分支唯一推薦採用的目標版本。** 仍需重點驗證閒置 `AudioSource` 停用策略（規避 `AudioManager.Update` 消耗約 4 ms CPU 的風險）以及 FMOD、Amplify、Behavior 1.0.16 等外掛的相容性[^69]。 |

### **9.2 截至 2026 年 12 月的版本架構決策框架**

基於截至 2026 年 12 月 13 日的支援生命週期現況，分支選型策略應依三類專案背景加以區分。對於**目前運作在 Unity 6.5 上的專案**（該分支已於 2026 年 8 月 31 日終止支援），應立即制定**受控兩步走**升級規劃：先穩步鎖定在 **6000.6.12f1** 以徹底消化 6.6 的全部變更，隨後待 6000.7.0f1 的早期問題——例如腳本編譯耗時突增回饋、Project Auditor 強制要求連線 Unity Cloud、uGUI 缺陷以及 Upscaling Framework 暫不支援 XR——透過 2027 年初的修補程式修復後，再繼續推進至 **Unity 6.7 LTS（6000.7.x）**（同時提前為 6.7 LTS 在 Windows 平台切換動態連結 C 執行期 `vcruntime140.dll` 做好準備）[^4]。

對於**在 Unity 6.3 LTS 上穩定營運的商業專案**，無需急於經由 6.6 中轉，因為 6000.3.30f1 分支的標準支援將持續至 2027 年 12 月（Enterprise/Industry 版本延至 2028 年 12 月）[^4]；團隊可等待 6.7 LTS 經歷數個穩定修補後再分階段實施遷移。反之，對於**計畫自 2027 年及以後上線的新建專案**，應直接基於 **Unity 6.7 LTS**（Mono 的最後一個 LTS 分支及通往 Unity 7.0 的標準橋樑）立項，而非長期停留在已結束支援的 6000.6 分支[^4]。至於 **Unity 7.0 Alpha（7000.0.0a23）**，僅應在獨立的 CI 測試分支上用於評估 CoreCLR、C# 14 與 MSBuild 相容性，嚴禁投入生產環境[^9]。

### **9.3 從 Unity 6.5 遷移至 6000.6.12f1 的實戰操作流程**

為最大程度降低對產線研發的干擾，技術團隊應在獨立的遷移分支（*migration branch*）上嚴格依照以下 10 步標準化順序執行升級：

1. **在啟動 6.6 編輯器前備份並清理衝突套件相依性：** 刪除 `Packages/`{: .filepath} 目錄下所有本地/嵌入式（*embedded*）的 `com.unity.burst` 副本[^7]；檢查 Cinemachine 版本（若仍在使用 Cinemachine 2 且尚未準備好將資料遷移至 Cinemachine 3，提前在 `manifest.json`{: .filepath} 中鎖定 Cinemachine 2 的本地路徑）[^5]；提前將第三方套件（FMOD、Amplify、廣告/統計 SDK）升級至相容 Unity 6.6 的版本，並規劃從 Google EDM4U 遷移至 Unity EDM 2.1.0[^69]。
2. **使用 6000.6.12f1 開啟專案並控管檔案系統變更：** 允許執行 API Updater（若以 CI 批次模式執行，傳入 `-accept-apiupdate` 並設定 `UNITY_APIUPDATER_LOG_THRESHOLD=Info`）[^118]；若專案在 URP/HDRP 中使用了 Terrain，檢查並重新安裝 `com.unity.modules.terrain`[^5]；在修改任何功能程式碼前，先執行一次乾淨的獨立提交並執行 `AssetDatabase.ForceReserializeAssets()`，以規範化不帶自動換行的 YAML 格式[^5]。
3. **徹底清零全部硬性編譯錯誤（*Compile Errors*）：** 將 `UxmlFactory`/`UxmlTraits` 遷移至 `[UxmlElement]`/`[UxmlAttribute]`，並刪除全部 `UIToolkitInputConfiguration.SetRuntimeInputBackend` 呼叫[^5]；將 Rendering Debugger 面板從 `DebugState`/`DebugUIDrawer` 重構為 `ISerializedDebugDisplaySettings` 與 `DebugUI.Widget.Create()`[^5]；更新 `Unity.Hierarchy` 命名空間下的全部 49 個編譯報錯 API[^15]；刪除 `AssetDatabaseExperimental.OnDemandMode` 與 `PlayerSettings.openGLRequireES31` 呼叫[^5]。
4. **組態 Managed Code Variant 並處理 `UAC0008`/`UAC0009` 警告：** 透過 `PlayerSettings.SetManagedCodeVariant` 將開發/QA 組態設為 **Checked**（以恢復 Render Graph Viewer、Frame Debugger 與 Physics 檢查），商業發佈組態則保持 **Release**[^5]；將 `UNITY_64` 替換為 `IntPtr.Size`，將 `DEVELOPMENT_BUILD` 拆分為 `UNITY_ENABLE_CHECKS` / `UNITY_INCLUDE_INSTRUMENTATION` / `Debug.isDebugBuild`，並將 `CoreBuildData.developmentBuild` 替換為 `CoreBuildData.useDiagnosticChecks`[^5]。
5. **稽核序列化規則（`UAC1000`–`UAC1022`）並排查遺留字典：** 排查並修復全部新增 Roslyn 警告，防止升級 Unity 7.0 時觸發硬性編譯錯誤[^18]；若舊版 `SerializableDictionary` 出現不穩定或 `MemoryStream` 崩潰，依「ScriptableObjects → 依譜系順序的 Prefabs → Scenes」的順序遷移至原生 `[SerializeField] Dictionary<TKey, TValue>`[^37]。
6. **驗證網格資產、圖形管線與著色器路徑：** 為 Particle System Shape、Terrain Detail Mesh 及 Mesh Collider 使用的所有網格明確開啟 Read/Write（必要時開啟 *Collision Mesh Generation*）以防止建置失敗[^6]；使用 SRP Batcher / GPU Resident Drawer 取代以往依賴 Dynamic Batching 的物件[^5]；核查 Android 的 *Use OpenGL ES 3.0 shaders* 選項，防範 `MAX_VISIBLE_LIGHTS`（16 → 32）引發的 GPU 效能回歸[^5]；在排查完 HLSL 語法及 `atan2(0,0)` / `round(0.5)` 數值偏差後，僅在純 DX12 的 Build Profile 上啟用 DXC[^48]；若 Quest 專案使用正交相機，啟用 `_META_QUEST_ORTHO_PROJ`[^112]。
7. **規範 ECS/DOTS 與 Graph Toolkit 工具（面向 6.7 LTS 提前就緒）：** 著手將 Managed Components 遷移至 `UnityObjectRef`/`GetCompanion`，將 `PostLoadCommandBuffer` 遷移至 `ImportEntity`，並移除 ECB multi-playback（因該組 API 將在 6.7 LTS 直接報錯）[^19]；使用 `EntitySceneImporterDeterminismChecker.Check()` 驗證 SubScene 的確定性[^19]；將 Graph Toolkit 中所有 `port.DataType == null` 檢查更新為 `typeof(Untyped)`[^33]。
8. **最佳化內容分發與光照管線：** 試點將本地 Addressables 分組遷移至 **Content Directories**（建置輸出至 `Assets/`{: .filepath} 外部目錄，經由 `BuildPlayerProcessor.PrepareForBuild` 掛載並傳入 `BuildHistory` 報告以防程式碼誤裁剪）[^2]；評估從 Progressive CPU Lightmapper 切換至 **Unity Compute Light Baker**（調整 *Direct Sample Count* 並更新測試基準圖）[^18]。
9. **更新 DevOps CI/CD 管線與建置機環境：** 將 CI 快取路徑從 `Library/Artifacts`{: .filepath} 切換至 **`Library/DataStore`**{: .filepath}[^6]；整合每次建置後對 `Library/BuildHistory`{: .filepath} 目錄的蒐集與分析[^65]；移除已過時的 `-androidChainedSignalHandlerBehavior` legacy 參數以及 Android Legacy/Round 圖示[^5]；在約 2026 年 12 月 21 日截止前將所有 Unity Build Automation API 呼叫從 V1 遷移至 **V2 API**[^101]；將 Linux 建置機維持在 Ubuntu 22.04/24.04（若被迫運作 Ubuntu 26.04 則套用 `patchelf` 修補），並規劃替換 Intel macOS 建置節點[^54]。
10. **在實機裝置上完成效能回歸基準驗證：** 配合 `-log-memory-performance-stats` 執行多執行緒壓測以對比 `mimalloc` 表現並監控真實 RSS[^24]；在 Android Release 產物上利用 *Profileable Shell* 進行貼近實機的效能剖析（提交 Google Play 前切記關閉）[^89]；核查 `AudioManager.Update` 的 CPU 佔用，確保閒置 `AudioSource` 不會維持高背景負載[^88]；並在 *Build Analysis* 中留存對比基線報告，為後續邁向 Unity 6.7 LTS 做好充分準備[^2]。

---

## **參考文獻**

[^1]: Quy Trình Chuyển Đổi Nền Tảng Từ Unity 6.4 Lên 6.5 Và Các Tác Động Cơ Sở Hạ Tầng (Long Gil Studio) - [https://devlog.longgilstudio.com/posts/migrating-from-unity-6-4-to-6-5-instanceid-to-entityid-and-infrastructure-impacts-zh-tw/](https://devlog.longgilstudio.com/posts/migrating-from-unity-6-4-to-6-5-instanceid-to-entityid-and-infrastructure-impacts-zh-tw/)
[^2]: Unity 6.6 is now available - Unity Editor Product Updates - [https://discussions.unity.com/t/unity-6-6-is-now-available/1735357](https://discussions.unity.com/t/unity-6-6-is-now-available/1735357)
[^3]: Unity 6000.6.12f1 - [https://unity.com/releases/editor/whats-new/6000.6.12f1](https://unity.com/releases/editor/whats-new/6000.6.12f1)
[^4]: Unity | endoflife.date - [https://endoflife.date/unity](https://endoflife.date/unity)
[^5]: [https://docs.unity3d.com/Manual/UpgradeGuideUnity66.html](https://docs.unity3d.com/Manual/UpgradeGuideUnity66.html)
[^6]: New in Unity 6.6 • What's new in Unity • 6000.6 • Unity Editor - [https://docs.unity3d.com/6000.6/Documentation/Manual/WhatsNewUnity66.html](https://docs.unity3d.com/6000.6/Documentation/Manual/WhatsNewUnity66.html)
[^7]: CoreCLR, Scripting, and Serialization Update - June 2026 - C# & .NET - [https://discussions.unity.com/t/coreclr-scripting-and-serialization-update-june-2026/1723299](https://discussions.unity.com/t/coreclr-scripting-and-serialization-update-june-2026/1723299)
[^9]: Unity 6.0 LTS Support Has Ended: Which Unity Version to Ship On - [https://lightning-studio.org/blog/unity-6-0-lts-end-of-support-upgrade-path/](https://lightning-studio.org/blog/unity-6-0-lts-end-of-support-upgrade-path/)
[^10]: Compare versions - Unity Releases - [https://unityreleases.com/compare](https://unityreleases.com/compare)
[^11]: Upgrade Unity • Unity 6.6 User Manual • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/upgrade-guides](https://docs.unity.com/en-us/engine/6000.6/manual/upgrade-guides)
[^15]: Planned breaking changes in Unity 6.6 - Device, Driver, & APIs - [https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-6/1715134](https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-6/1715134)
[^18]: Planned breaking changes in Unity 7.0 - Unity Editor Product Updates - [https://discussions.unity.com/t/planned-breaking-changes-in-unity-7-0/1740094](https://discussions.unity.com/t/planned-breaking-changes-in-unity-7-0/1740094)
[^19]: ECS Development Status for Unity 6.6 - Entity Component System - [https://discussions.unity.com/t/ecs-development-status-for-unity-6-6/1724480](https://discussions.unity.com/t/ecs-development-status-for-unity-6-6/1724480)
[^20]: The Future of Burst in Unity 6.6+ - [https://discussions.unity.com/t/the-future-of-burst-in-unity-6-6/1712615](https://discussions.unity.com/t/the-future-of-burst-in-unity-6-6/1712615)
[^23]: UNITY_64 and DEVELOPMENT_BUILD deprecation and Managed - [https://discussions.unity.com/t/unity-64-and-development-build-deprecation-and-managed-code-variants/1721546](https://discussions.unity.com/t/unity-64-and-development-build-deprecation-and-managed-code-variants/1721546)
[^24]: [https://xabcnews.com/reads/bcb5107b-0670-49fa-b75a-8da9641d6677?lang=en](https://xabcnews.com/reads/bcb5107b-0670-49fa-b75a-8da9641d6677?lang=en)
[^25]: Unity 6.7 LTS is now available - Page 2 - Unity Editor Product Updates - [https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329?page=2](https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329?page=2)
[^26]: ECS Development Status for Unity 6.6 - Page 3 - Entity Component - [https://discussions.unity.com/t/ecs-development-status-for-unity-6-6/1724480?page=3](https://discussions.unity.com/t/ecs-development-status-for-unity-6-6/1724480?page=3)
[^27]: Unity 6.7 LTS is now available - #38 by jivalenzuela - [https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329/38](https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329/38)
[^28]: [https://discussions.unity.com/t/manual-static-cleanup-is-a-nightmare-and-autostaticscleanup-is-no-solution/1732415/8](https://discussions.unity.com/t/manual-static-cleanup-is-a-nightmare-and-autostaticscleanup-is-no-solution/1732415/8)
[^33]: New in Unity 6.6 • What's new in Unity • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/whats-new/unity66](https://docs.unity.com/en-us/engine/6000.6/manual/whats-new/unity66)
[^34]: Serialization rules analyzer reference - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/programming-environment/code-reload-serialization/script-serialization/analyzer](https://docs.unity.com/en-us/engine/6000.6/manual/programming-environment/code-reload-serialization/script-serialization/analyzer)
[^35]: Dictionary serialization • Script serialization • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/programming-environment/code-reload-serialization/script-serialization/dictionaries](https://docs.unity.com/en-us/engine/6000.6/manual/programming-environment/code-reload-serialization/script-serialization/dictionaries)
[^37]: [https://discussions.unity.com/t/memorystream-is-corrupted-error-after-updating-to-unity-6-6/1735671](https://discussions.unity.com/t/memorystream-is-corrupted-error-after-updating-to-unity-6-6/1735671)
[^38]: Migrate a custom dictionary solution to built-in dictionary serialization - [https://docs.unity.com/en-us/engine/6000.6/manual/programming-environment/code-reload-serialization/script-serialization/dictionaries-migrate](https://docs.unity.com/en-us/engine/6000.6/manual/programming-environment/code-reload-serialization/script-serialization/dictionaries-migrate)
[^39]: Namespace UnityEditor.Rendering.Universal | 17.6.0 - [https://docs.unity3d.com/Packages/com.unity.render-pipelines.universal@17.6/api/UnityEditor.Rendering.Universal.html](https://docs.unity3d.com/Packages/com.unity.render-pipelines.universal@17.6/api/UnityEditor.Rendering.Universal.html)
[^42]: Choose a method for optimizing draw calls - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/analysis/graphics-performance-profiling/reduce-draw-calls/optimizing-draw-calls-choose-method](https://docs.unity.com/en-us/engine/6000.6/manual/analysis/graphics-performance-profiling/reduce-draw-calls/optimizing-draw-calls-choose-method)
[^47]: Unity 6.6 is now available - Page 3 - Unity Editor Product Updates - [https://discussions.unity.com/t/unity-6-6-is-now-available/1735357?page=3](https://discussions.unity.com/t/unity-6-6-is-now-available/1735357?page=3)
[^48]: [https://docs.unity3d.com/6000.6/Documentation//Manual/shader-dxc-compiler.html](https://docs.unity3d.com/6000.6/Documentation//Manual/shader-dxc-compiler.html)
[^50]: Reducing shader variants • 6000.6 - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/materials-and-shaders/shaders/shader-troubleshooting/shader-reducing/shader-variants/shader-variant-stripping](https://docs.unity.com/en-us/engine/6000.6/manual/materials-and-shaders/shaders/shader-troubleshooting/shader-reducing/shader-variants/shader-variant-stripping)
[^52]: Get the current depth buffer from GPU memory in URP - [https://docs.unity.com/en-us/engine/6000.6/manual/analysis/graphics-performance-profiling/in-urp/framebuffer-fetch/read-depth-input-attachment](https://docs.unity.com/en-us/engine/6000.6/manual/analysis/graphics-performance-profiling/in-urp/framebuffer-fetch/read-depth-input-attachment)
[^54]: System requirements for Unity 6.6 • Install Unity • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/get-started/install-and-upgrade/getting-started-installing-unity/system-requirements](https://docs.unity.com/en-us/engine/6000.6/manual/get-started/install-and-upgrade/getting-started-installing-unity/system-requirements)
[^55]: Unity Compute Light Baker • Configuring lightmaps and baking - [https://docs.unity.com/en-us/engine/6000.6/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/configure/unity-compute-light-baker](https://docs.unity.com/en-us/engine/6000.6/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/configure/unity-compute-light-baker)
[^58]: When is DLSS going to be native in URP? - Unity Discussions - [https://discussions.unity.com/t/when-is-dlss-going-to-be-native-in-urp/1721131](https://discussions.unity.com/t/when-is-dlss-going-to-be-native-in-urp/1721131)
[^61]: Content Directories Upgrade Behavior (Unity 6.6) - [https://discussions.unity.com/t/content-directories-upgrade-behavior-unity-6-6/1735398](https://discussions.unity.com/t/content-directories-upgrade-behavior-unity-6-6/1735398)
[^62]: [https://docs.unity3d.com/6000.6/Documentation/Manual/content-directories-load.html](https://docs.unity3d.com/6000.6/Documentation/Manual/content-directories-load.html)
[^63]: TypeTrees in content builds - Unity 6.6 User Manual - [https://docs.unity3d.com/6000.6/Documentation/Manual/assets-typetrees.html](https://docs.unity3d.com/6000.6/Documentation/Manual/assets-typetrees.html)
[^65]: Build history • Analyze builds • 6000.6 - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/building-and-publishing/build-analyze-builds/build-history](https://docs.unity.com/en-us/engine/6000.6/manual/building-and-publishing/build-analyze-builds/build-history)
[^69]: [https://discussions.unity.com/t/unity-6-6-is-now-available/1735357?page=2](https://discussions.unity.com/t/unity-6-6-is-now-available/1735357?page=2)
[^75]: Changelog | Entities | 6.6.0 - [https://docs.unity3d.com/Packages/com.unity.entities@6.6//changelog/CHANGELOG.html?ampDeviceId=fbc9de41-2d83-4a0b-8d19-f6415d88f3ed&SessionId=1796515200886&Timestamp=1796601600901](https://docs.unity3d.com/Packages/com.unity.entities@6.6//changelog/CHANGELOG.html?ampDeviceId=fbc9de41-2d83-4a0b-8d19-f6415d88f3ed&SessionId=1796515200886&Timestamp=1796601600901)
[^78]: [https://docs.unity3d.com/Packages/com.unity.transport@6.6/changelog/CHANGELOG.html](https://docs.unity3d.com/Packages/com.unity.transport@6.6/changelog/CHANGELOG.html)
[^79]: [https://docs.unity3d.com/Packages/com.unity.transport@6.6/manual/ngo-transports.html](https://docs.unity3d.com/Packages/com.unity.transport@6.6/manual/ngo-transports.html)
[^80]: Unity 6000.6.0b6 - [https://unity.com/releases/editor/beta/6000.6.0b6](https://unity.com/releases/editor/beta/6000.6.0b6)
[^81]: 2026-02-26 | Netcode for Entities | 6.6.0 - [https://docs.unity3d.com/Packages/com.unity.netcode@6.6/changelog/CHANGELOG.html](https://docs.unity3d.com/Packages/com.unity.netcode@6.6/changelog/CHANGELOG.html)
[^82]: NetworkStreamReceiveSystem drivers disconnection bug in 6000.6 - [https://discussions.unity.com/t/networkstreamreceivesystem-drivers-disconnection-bug-in-6000-6/1735943](https://discussions.unity.com/t/networkstreamreceivesystem-drivers-disconnection-bug-in-6000-6/1735943)
[^83]: [https://docs.unity3d.com/6000.6/Documentation/Manual/ui-systems/custom-vertex-data.html](https://docs.unity3d.com/6000.6/Documentation/Manual/ui-systems/custom-vertex-data.html)
[^85]: [https://discussions.unity.com/t/update-on-behavior-package-support-and-team-presence/1718517](https://discussions.unity.com/t/update-on-behavior-package-support-and-team-presence/1718517)
[^86]: Behavior Package 1.0.16 Released! - Unity Discussions - [https://discussions.unity.com/t/behavior-package-1-0-16-released/1721488](https://discussions.unity.com/t/behavior-package-1-0-16-released/1721488)
[^88]: [https://discussions.unity.com/t/audiosources-retain-high-cpu-overhead-after-playback-finishes/1743758](https://discussions.unity.com/t/audiosources-retain-high-cpu-overhead-after-playback-finishes/1743758)
[^89]: Android build settings reference - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/android/building-and-delivering/build-settings](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/android/building-and-delivering/build-settings)
[^91]: [https://discussions.unity.com/t/unity-6-6-android-sdk-37-installed-in-inconsistent-location-causing-gradle-build-failure/1736692](https://discussions.unity.com/t/unity-6-6-android-sdk-37-installed-in-inconsistent-location-causing-gradle-build-failure/1736692)
[^93]: [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/android/getting-started/sdksetup/supported-dependency-versions](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/android/getting-started/sdksetup/supported-dependency-versions)
[^94]: Introducing External Dependency Manager (EDM) - Unity Discussions - [https://discussions.unity.com/t/introducing-external-dependency-manager-edm-unitys-official-package-for-mobile-native-dependencies/1737255](https://discussions.unity.com/t/introducing-external-dependency-manager-edm-unitys-official-package-for-mobile-native-dependencies/1737255)
[^96]: Unity IAP 4: End of Support Announcement - In-App Purchases - [https://discussions.unity.com/t/unity-iap-4-end-of-support-announcement/1722241](https://discussions.unity.com/t/unity-iap-4-end-of-support-announcement/1722241)
[^101]: Unity DevOps Build Automation — 2026 Dependency Deprecation - [https://discussions.unity.com/t/unity-devops-build-automation-2026-dependency-deprecation-cycle/1724029](https://discussions.unity.com/t/unity-devops-build-automation-2026-dependency-deprecation-cycle/1724029)
[^104]: WebGPU out of experimental in Unity 6.6 - Web - [https://discussions.unity.com/t/webgpu-out-of-experimental-in-unity-6-6/1734694](https://discussions.unity.com/t/webgpu-out-of-experimental-in-unity-6-6/1734694)
[^106]: Limitations of the WebGPU graphics API - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/develop/graphics/web-gpu/limitations](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/develop/graphics/web-gpu/limitations)
[^108]: WebAssembly64 • Web development • 6000.6 - Unity Documentation - [https://docs.unity3d.com/6000.6/Documentation/Manual/wasm-64bit-support.html](https://docs.unity3d.com/6000.6/Documentation/Manual/wasm-64bit-support.html)
[^111]: Reduce Web startup time with progressive asset loading - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/building-distribution/web-optimization/progressive-asset-loading](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/building-distribution/web-optimization/progressive-asset-loading)
[^112]: Configure shader optimizations for Meta Quest - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/xr/configuring-project-for/meta-quest-develop/graphics-optimization](https://docs.unity.com/en-us/engine/6000.6/manual/xr/configuring-project-for/meta-quest-develop/graphics-optimization)
[^113]: XR packages • Overview • 6000.6 - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/xr/support/support-packages](https://docs.unity.com/en-us/engine/6000.6/manual/xr/support/support-packages)
[^115]: Linux Editor 6000.6.0f1 fails to launch (exit 127) - Unity Discussions - [https://discussions.unity.com/t/linux-editor-6000-6-0f1-fails-to-launch-exit-127-missing-libxml2-so-2-on-ubuntu-26-04/1736325](https://discussions.unity.com/t/linux-editor-6000-6-0f1-fails-to-launch-exit-127-missing-libxml2-so-2-on-ubuntu-26-04/1736325)
[^118]: API updater • Upgrade Unity • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/upgrade-guides/apiupdater](https://docs.unity.com/en-us/engine/6000.6/manual/upgrade-guides/apiupdater)

### 延伸閱讀

- Unity 6.6 is now available : r/Unity3D - Reddit - [https://www.reddit.com/r/Unity3D/comments/1w4gise/unity_66_is_now_available/](https://www.reddit.com/r/Unity3D/comments/1w4gise/unity_66_is_now_available/)
- [https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329](https://discussions.unity.com/t/unity-6-7-lts-is-now-available/1743329)
- Upgrade Unity • Unity 6.7 User Manual • 6000.7 - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.7/manual/upgrade-guides](https://docs.unity.com/en-us/engine/6000.7/manual/upgrade-guides)
- CoreCLR, Scripting, and ECS Status Update - March 2026 - C# & .NET - [https://discussions.unity.com/t/coreclr-scripting-and-ecs-status-update-march-2026/1711852](https://discussions.unity.com/t/coreclr-scripting-and-ecs-status-update-march-2026/1711852)
- CoreCLR, Scripting, and .NET Update, October 2026 - C# & .NET - [https://discussions.unity.com/t/coreclr-scripting-and-net-update-october-2026/1738338](https://discussions.unity.com/t/coreclr-scripting-and-net-update-october-2026/1738338)
- Unity 7.0 Alpha is now available - Issue Tracker - Unity Discussions - [https://discussions.unity.com/t/unity-7-0-alpha-is-now-available/1738310](https://discussions.unity.com/t/unity-7-0-alpha-is-now-available/1738310)
- Planned breaking changes in Unity 6.7 - Page 3 - Unity Discussions - [https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-7/1723293?page=3](https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-7/1723293?page=3)
- Default project directories • Project configuration • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/get-started/project-configuration/default-directories](https://docs.unity.com/en-us/engine/6000.6/manual/get-started/project-configuration/default-directories)
- Mimalloc allocator example - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/analysis/performance-memory/native-memory/allocator-examples/mimalloc](https://docs.unity.com/en-us/engine/6000.6/manual/analysis/performance-memory/native-memory/allocator-examples/mimalloc)
- New in Unity 6.5 • What's new in Unity • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/whats-new/unity65](https://docs.unity.com/en-us/engine/6000.6/manual/whats-new/unity65)
- Customizing native memory allocators - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/analysis/performance-memory/native-memory/memory-allocator-customization](https://docs.unity.com/en-us/engine/6000.6/manual/analysis/performance-memory/native-memory/memory-allocator-customization)
- Log files reference • Project configuration • 6000.6 • Unity Editor - [https://docs.unity.com/en-us/engine/6000.6/manual/get-started/project-configuration/log-files](https://docs.unity.com/en-us/engine/6000.6/manual/get-started/project-configuration/log-files)
- Serialization rules analyzer reference - Unity Documentation - [https://docs.unity3d.com/6000.6/Documentation/Manual/script-serialization-analyzer.html](https://docs.unity3d.com/6000.6/Documentation/Manual/script-serialization-analyzer.html)
- Upgrade guides | High Definition Render Pipeline | 17.6.0 - [https://docs.unity3d.com/Packages/com.unity.render-pipelines.high-definition@17.6/manual/upgrade-guides.html](https://docs.unity3d.com/Packages/com.unity.render-pipelines.high-definition@17.6/manual/upgrade-guides.html)
- Render Pipelines strategy for 2026 - Unity Discussions - [https://discussions.unity.com/t/render-pipelines-strategy-for-2026/1710004](https://discussions.unity.com/t/render-pipelines-strategy-for-2026/1710004)
- Unity Game Optimization: Profiling, Rendering & Memory Tips - [https://www.innovecsgames.com/blog/unity-game-optimization/](https://www.innovecsgames.com/blog/unity-game-optimization/)
- Enable the GPU Resident Drawer in URP - Unity 6.6 User Manual - [https://docs.unity3d.com/6000.1/Documentation/Manual/urp/gpu-resident-drawer.html](https://docs.unity3d.com/6000.1/Documentation/Manual/urp/gpu-resident-drawer.html)
- Unity 6 URP GPU Resident Drawer for High-Entity Multiplayer IO - [https://news.bigfatgames.com/unity-6-urp-gpu-resident-drawer-fish-net-high-entity-io](https://news.bigfatgames.com/unity-6-urp-gpu-resident-drawer-fish-net-high-entity-io)
- Unity 6000.6.0b4 - [https://unity.com/vn/releases/editor/beta/6000.6.0b4](https://unity.com/vn/releases/editor/beta/6000.6.0b4)
- Unity 6.6: The Final Unity 6 Release Explained - Academy Class - [https://academyclass.com/blog/unity-6-6-new-features-explained/](https://academyclass.com/blog/unity-6-6-new-features-explained/)
- Graphics project settings reference - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/unity-editor/editor-settings-reference/comp-manager-group/class-graphics-settings](https://docs.unity.com/en-us/engine/6000.6/manual/unity-editor/editor-settings-reference/comp-manager-group/class-graphics-settings)
- Render Objects Renderer Feature reference for URP - [https://docs.unity.com/en-us/engine/6000.6/manual/render-pipelines/universal-render-pipeline/customizing-urp/urp-renderer-feature/renderer-feature-render-objects](https://docs.unity.com/en-us/engine/6000.6/manual/render-pipelines/universal-render-pipeline/customizing-urp/urp-renderer-feature/renderer-feature-render-objects)
- Choose a light baking backend - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/configure/progressive-lightmapper](https://docs.unity.com/en-us/engine/6000.6/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/configure/progressive-lightmapper)
- Preview baked lighting • Baking lightmaps before runtime • 6000.6 - [https://docs.unity.com/en-us/engine/6000.6/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/preview](https://docs.unity.com/en-us/engine/6000.6/manual/lighting-overview/direct-and-indirect-lighting/lightmapping/baking-before-runtime/preview)
- A new framework, and more upscalers than ever - Unity Discussions - [https://discussions.unity.com/t/upscaling-improvements-a-new-framework-and-more-upscalers-than-ever/1743195](https://discussions.unity.com/t/upscaling-improvements-a-new-framework-and-more-upscalers-than-ever/1743195)
- Upscaling foundation has no XR support (and Unity does not want to - [https://discussions.unity.com/t/upscaling-foundation-has-no-xr-support-and-unity-does-not-want-to-add-it/1743143](https://discussions.unity.com/t/upscaling-foundation-has-no-xr-support-and-unity-does-not-want-to-add-it/1743143)
- Build Analysis window reference - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/building-and-publishing/build-analyze-builds/build-analysis-window-reference](https://docs.unity.com/en-us/engine/6000.6/manual/building-and-publishing/build-analyze-builds/build-analysis-window-reference)
- Access the build history through scripts - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/building-and-publishing/build-analyze-builds/build-history-scripts](https://docs.unity.com/en-us/engine/6000.6/manual/building-and-publishing/build-analyze-builds/build-history-scripts)
- Package development workflow - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/packages-list/cus-pkg-lp/cus-pkg-development/custom-packages](https://docs.unity.com/en-us/engine/6000.6/manual/packages-list/cus-pkg-lp/cus-pkg-development/custom-packages)
- [https://discussions.unity.com/t/unity-core-standards-what-s-new-in-6-6-and-6-7-and-looking-ahead-to-unity-7/1740002](https://discussions.unity.com/t/unity-core-standards-what-s-new-in-6-6-and-6-7-and-looking-ahead-to-unity-7/1740002)
- Optimize performance using DirectStorage on Windows - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/windows/develop/directstorage](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/windows/develop/directstorage)
- Unity announces DirectStorage support in Unity 6.4 Beta, enabling - [https://discussions.unity.com/t/unity-announces-directstorage-support-in-unity-6-4-beta-enabling-accelerated-asset-loading-on-windows/1703061](https://discussions.unity.com/t/unity-announces-directstorage-support-in-unity-6-4-beta-enabling-accelerated-asset-loading-on-windows/1703061)
- Unity announces DirectStorage support in Unity 6.4 Beta, enabling - [https://discussions.unity.com/t/unity-announces-directstorage-support-in-unity-6-4-beta-enabling-accelerated-asset-loading-on-windows/1703061?page=4](https://discussions.unity.com/t/unity-announces-directstorage-support-in-unity-6-4-beta-enabling-accelerated-asset-loading-on-windows/1703061?page=4)
- Unity 6.5 is now available - Unity Editor Product Updates - [https://discussions.unity.com/t/unity-6-5-is-now-available/1723176](https://discussions.unity.com/t/unity-6-5-is-now-available/1723176)
- [https://docs.unity.com/en-us/engine/6000.7/manual/upgrade-guides/upgrade-guide-unity67](https://docs.unity.com/en-us/engine/6000.7/manual/upgrade-guides/upgrade-guide-unity67)
- Unity 6.5 is now available - #92 by Neonage - Unity Discussions - [https://discussions.unity.com/t/unity-6-5-is-now-available/1723176/92](https://discussions.unity.com/t/unity-6-5-is-now-available/1723176/92)
- No overload matches delegate error when migrating Sequences - [https://discussions.unity.com/t/no-overload-matches-delegate-error-when-migrating-sequences-package/1742329](https://discussions.unity.com/t/no-overload-matches-delegate-error-when-migrating-sequences-package/1742329)
- [https://docs.unity3d.com/6000.6/Documentation/Manual/ui-systems/profiler-module-reference.html](https://docs.unity3d.com/6000.6/Documentation/Manual/ui-systems/profiler-module-reference.html)
- Behavior Package 1.0.16 Released! - #15 by macicka12 - [https://discussions.unity.com/t/behavior-package-1-0-16-released/1721488/15?ampDeviceId=3f2fa233-444b-4e87-a5c4-0277499c4be4&SessionId=1789776000138&Timestamp=1789862400151](https://discussions.unity.com/t/behavior-package-1-0-16-released/1721488/15?ampDeviceId=3f2fa233-444b-4e87-a5c4-0277499c4be4&SessionId=1789776000138&Timestamp=1789862400151)
- Android requirements and compatibility - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/android/introducing/requirements-and-compatibility](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/android/introducing/requirements-and-compatibility)
- Upgrade to Unity 6.5 - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/upgrade-guides/upgrade-guide-unity65](https://docs.unity.com/en-us/engine/6000.6/manual/upgrade-guides/upgrade-guide-unity65)
- Introducing External Dependency Manager (EDM): Unity's official - [https://discussions.unity.com/t/introducing-external-dependency-manager-edm-unitys-official-package-for-mobile-native-dependencies/1737255/9](https://discussions.unity.com/t/introducing-external-dependency-manager-edm-unitys-official-package-for-mobile-native-dependencies/1737255/9)
- Unity to Deprecate Intel-based Mac Support Starting with Unity 6.6 - [https://discussions.unity.com/t/unity-to-deprecate-intel-based-mac-support-starting-with-unity-6-6/1721740](https://discussions.unity.com/t/unity-to-deprecate-intel-based-mac-support-starting-with-unity-6-6/1721740)
- Introduction to the Swift Xcode project type for iOS and tvOS - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/iphone/ios-developing/ios-swift-xcode-project-type/ios-introducing-swift](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/iphone/ios-developing/ios-swift-xcode-project-type/ios-introducing-swift)
- Create a native plug-in for iOS - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/iphone/ios-developing/plugins-for-ios/ios-native-plugin-create](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/iphone/ios-developing/plugins-for-ios/ios-native-plugin-create)
- Source and binary forms of native iOS plug-ins - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/iphone/ios-developing/plugins-for-ios/ios-native-plugin-source-and-binary](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/iphone/ios-developing/plugins-for-ios/ios-native-plugin-source-and-binary)
- Topics tagged iOS - Unity Discussions - [https://discussions.unity.com/tag/ios/159362](https://discussions.unity.com/tag/ios/159362)
- Unity 6.6 released with production-ready WebGPU and faster Play - [https://www.livegameslab.com/news/unity-6-6-webgpu-production-ready/](https://www.livegameslab.com/news/unity-6-6-webgpu-production-ready/)
- News | Cinevva - [https://app.cinevva.com/news/](https://app.cinevva.com/news/)
- Early access to the new WebGPU backend - Page 10 - Web - [https://discussions.unity.com/t/early-access-to-the-new-webgpu-backend/933493?page=10](https://discussions.unity.com/t/early-access-to-the-new-webgpu-backend/933493?page=10)
- WebAssembly64 • Web development • 6000.6 - Unity Documentation - [https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/develop/wasm-64bit-support](https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/develop/wasm-64bit-support)
- WebGPU out of experimental in Unity 6.6 - Page 2 - Web - [https://discussions.unity.com/t/webgpu-out-of-experimental-in-unity-6-6/1734694?page=2](https://discussions.unity.com/t/webgpu-out-of-experimental-in-unity-6-6/1734694?page=2)
- Planned breaking changes in Unity 6.7 - XR - [https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-7/1723293](https://discussions.unity.com/t/planned-breaking-changes-in-unity-6-7/1723293)
- 6000.2 Can't Build With Unsafe IL2CPP via CLI - Unity Discussions - [https://discussions.unity.com/t/6000-2-cant-build-with-unsafe-il2cpp-via-cli/1686652?page=2](https://discussions.unity.com/t/6000-2-cant-build-with-unsafe-il2cpp-via-cli/1686652?page=2)
- Unity 7.0 Alpha is now available - Page 7 - Issue Tracker - [https://discussions.unity.com/t/unity-7-0-alpha-is-now-available/1738310?page=7](https://discussions.unity.com/t/unity-7-0-alpha-is-now-available/1738310?page=7)
