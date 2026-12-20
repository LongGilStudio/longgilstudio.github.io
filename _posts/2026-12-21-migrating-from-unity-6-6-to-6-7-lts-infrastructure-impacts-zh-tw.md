---
title: "從 Unity 6.6 升級至 Unity 6.7 LTS 的平台遷移與基礎設施影響深度分析"
date: 2026-12-21 02:30:00 +0700
categories: [Game Development, Unity]
tags: [unity, unity6, unity67-lts, migration, urp, ecs, netcode, ui-toolkit, iap, devops]
description: "深度解析從 Unity 6.6 升級至 Unity 6.7 LTS（6000.7.1f1）：核心套件整合、Package Security Policy、URP 17.7、Unified Upscaling、Surface Cache GI、ECS/Netcode 7.x、Windows 動態 CRT、IAP 5 與回歸稽核。"
lang: zh-TW
translation_id: unity-6-6-to-6-7-lts-migration-infrastructure-impacts
---

本文為更新至 2026 年 12 月 21 日的深度技術分析報告，承接從 Unity 6.5 升級至 6.6（`6000.6.12f1`）的遷移路線，進一步涵蓋基於 Mono 虛擬機的最後一個長期支援版本——Unity 6.7 LTS（`6000.7.0f1` 及修補版本 `6000.7.1f1`）。

| 指標 / 里程碑 | 狀態（2026 年 12 月 21 日） |
| :---- | :---- |
| `6000.7.1f1` | 最新修補版本（2026 年 12 月 17 日） |
| 2028 年 12 月 9 日 | 標準支援結束（Enterprise 至 2029 年） |
| `6000.6` EOL | 自 2026 年 12 月 9 日起終止安全性支援 |
| `7000.0.0b2` | Unity 7.0 已進入 Public Beta |

如果說從 Unity 6.5 遷移至 6.6 扮演了中繼站的角色，用於清理原生記憶體配置器、字典序列化與託管程式碼解耦層面的瓶頸，那麼從 **Unity 6.6（`6000.6.12f1`）邁向 Unity 6.7 LTS（`6000.7`）** 則是整個 Unity 6 世代在生態系全面轉向 Unity 7.0 CoreCLR 時代前的最終基礎設施收斂節點[^1][^2]。Unity 6.7 LTS 於 12 月 4 日公佈、12 月 9 日發佈正式版（GA）建置 `6000.7.0f1`，並於 2026 年 12 月 17 日收到首個修補程式 `6000.7.1f1`；它是最後一個在 Mono 虛擬機上運行編輯器的長期支援分支，Personal/Pro 方案的安全性修補支援持續至 2028 年 12 月 9 日，Enterprise/Industry 方案持續至 2029 年 12 月 9 日[^3][^4][^2]。

在技術層面，從 6.6 升級至 6.7 LTS 並不只止於將大量過時警告升級為硬編譯錯誤（例如 Entities 的 Managed Components 與多回放 ECB、徹底移除 40 餘個 `Unity.Hierarchy` API、移除 Playables Delay、清理 25+ 個舊版 uGUI/TMP API，以及鎖定 Android 上 `com.unity3d.player` Java 類別的內部存取權限）[^5][^3]。此版本同時帶來了深遠的基礎設施變革：Windows 端改為動態連結 Visual C++ 執行期（`vcruntime140.dll`），預設強制啟用 `PackageManager.policy` 套件安全原則，將 `com.unity.inputsystem` 納入鎖定版本核心套件但反向將 Netcode for Entities 拆出核心成為獨立的 **Unity Netcode 7.x** 套件，預設內建 **IAP 5**（會導致未遷移的 IAP 4 專案直接建置失敗），在 URP 17.7 上推出 **Unified Upscaling Framework** 與 **Surface Cache GI**，同時恰逢 Unity DevOps Build Automation V1 API 於 2026 年 12 月 21 日左右正式關閉[^5][^6][^7][^8]。

然而，截至 2026 年 12 月 21 日的實測稽核資料顯示，早期穩定性仍存在多項需嚴密控制的風險。儘管修補程式 `6000.7.1f1` 已及時修復了 API Updater 導致組件損壞（`UUM-164419`）與 Content Directory 場景記憶體洩漏（`UUM-161067`）問題，6.7 分支仍存在多個尚未修復的嚴重缺陷：Accelerator V2 在 CI `-batchmode` 模式下無法運作（`UUM-165903`）、Addressables 在啟用 Optimize Mesh Data 時誤刪網格頂點資料（`UUM-167223`）、Content Directory 關閉編輯器時不回報當機（`UUM-166252`）、單一腳本編譯耗時暴增與資產匯入器卡死回報，以及致命回歸——**Unified Upscaling Framework 不支援 XR**（`IN-162564`）[^4][^9]。因此，對於仍停留在 `6000.6.12f1`（已於 2026 年 12 月 9 日停止支援）的工作室，我們的戰略建議是：**立即基於 `6000.7.1f1` 啟動試點分支以完整處理破壞性變更，但等待 `6000.7.2f1+`（2027 年第一季）後再推進大規模生產遷移**；至於相依於超解析度（upscaling）的 PCVR/XR 專案，則應繼續錨定 Unity 6.3 LTS[^2][^9]。

## **1. 支援生命週期、核心套件整合與套件安全原則**

僅在 2026 年 12 月中旬的兩週內，Unity 的產品生命週期版圖便迎來了關鍵轉折。在 2026 年 12 月 13–15 日編製 6.5 升 6.6 報告時，Unity 7.0 仍處於 Public Alpha（`7000.0.0a23`）階段，Unity 6.7 LTS 也才剛發佈首個版本 `6000.7.0f1`。而截至 2026 年 12 月 21 日，**Unity 7.0 已正式步入 Public Beta 階段**，接連發佈了 `7000.0.0b1`（12 月 14 日）與 `7000.0.0b2`（12 月 17 日），目標於 2027 年初正式發佈，屆時將徹底移除 Mono 編輯器及桌面端/Android 端的 Mono Player，全面運作於純粹的 CoreCLR、.NET 10 與 C# 14 之上[^10][^11][^1]。與此同時，Unity 6.6（`6000.6.12f1`）已於 2026 年 12 月 9 日終止安全性支援生命週期，使 Unity 6.7 LTS 成為越過 6.3 LTS 節點的專案唯一可選的長期停靠港[^2]。

![對比 2024 年至 2030 年各 Unity 分支支援生命週期的甘特圖](/assets/img/posts/2026-12-21/unity-6-7-lts-support-lifecycle-gantt-en.png){: .shadow .rounded-10 }
_圖 1：Unity 6.7 LTS 將 Mono 支援生命週期延續至 2029 年底，而 6.6 分支的安全性支援已告終止。發佈里程碑與安全性支援承諾統計截至 2026 年 12 月 21 日[^2][^4][^11]。_

### **1.1 核心套件整合（Core Consolidation）與 Netcode 的反向拆分**

Unity 6.7 LTS 完成了先前從 6.6 延後的多項核心套件整合工作，同時對多人連線板塊進行了一次引人注目的反向架構調整。將專案從 6.6 升級至 6.7 時，團隊需立即更新 `Packages/manifest.json`{: .filepath} 中以下戰略套件群組的相依性管理方式：

| 套件 / 模組 | Unity 6.7 LTS 中的結構變更 | 基礎設施影響與修復措施 |
| :---- | :---- | :---- |
| `com.unity.inputsystem` | 轉為隨編輯器封裝的**鎖定版本核心套件（Core Package）**[^3][^12]。 | 無法脫離編輯器版本獨立升級 Input System（registry/GitHub 上的 `1.20.x` 分支僅繼續為 Unity ≤ 6.6 提供修復修補程式）。由範本建立的專案自帶該套件，但空專案（Empty）需在 Package Manager 中自行安裝[^12][^13]。 |
| `com.unity.collections` | 併入核心模組 `ManagedKernelModule`；UPM 套件僅保留為型別轉發器（*typeforwarders*）[^3]。 | `UNITY_DOTS_DEBUG` 符號**不再控制 Player 中針對 `Native*` 與 `Unsafe*` 的額外安全檢查**（僅仍作用於 Entities 中的多項檢查）；必須改用 Managed Code Variant 的 Checked 或 Debug 變體[^3]。 |
| `com.unity.charactercontroller` | 直接嵌入為與編輯器版本同步的核心套件[^3][^14]。 | 若專案先前參照了獨立套件，需從 `manifest.json`{: .filepath} 中移除舊的手動版本限制，隨 6.7 LTS 編輯器同步生命週期[^14]。 |
| Netcode for Entities（`com.unity.netcode`） | **從核心反向拆出**，自 `7.0.0` 起恢復為獨立套件（於 `7.2.0` 更名為 Unity Netcode）[^3][^6]。 | 與核心整合趨勢相反，團隊可脫離編輯器週期更快取得 Netcode 更新（目前已發佈 `7.2.0`/`7.3.0`），但必須承擔命名空間及 `NetcodeWorld` 的破壞性變更[^6][^15]。 |
| 新增與棄用套件 | 新增 `com.unity.external-dependency-manager@2.2.0`、`com.unity.pipeline@1.0.1` 及內建 Localization 與 Smart Strings 模組；棄用 `com.unity.analytics`、`com.unity.connect.share` 與 Oculus XR[^3]。 | 從 `com.unity.analytics` 遷移至 `com.unity.services.analytics`；使用 Web 建置設定檔中的 *Publish to Play* 取代 WebGL Publisher；從 3D URP 預設範本移除 Visual Scripting，加快編輯器啟動速度[^3]。 |

### **1.2 基於 Unity Core Standards 的套件安全設定（Package Security Settings）**

如果說 Unity 6.6 僅停留在允許為 `.unitypackage` 檔案與 UPM `.tgz` 套件進行數位簽章的階段，那麼 Unity 6.7 LTS 則正式透過 `ProjectSettings/PackageManager.policy`{: .filepath} 檔案（首次開啟專案時自動產生，且必須提交至版本控制系統）啟用了**專案級套件安全強制原則**[^5][^16]。系統依據三項標準評估每個套件：簽章狀態（有效、無效或缺失）、簽章組織以及安裝來源（Unity registry、scoped registry、Asset Store、本機 tarball 或依名稱安裝）[^17]。

*Edit > Project Settings > Package Manager* 中的預設層級對新專案與從舊版升級至 6.7 的專案均生效，設定為 **「Accept packages from Unity, Asset Store, or my organizations」**——直接攔截所有缺乏有效簽章或來自外部組織來源的新套件[^16][^17]。對於從 6.6 升級的專案，先前已安裝的套件不會被立即解除安裝，但在開啟編輯器時會標記警告；攔截原則僅適用於升級後新安裝的套件[^17]。另外兩個較寬鬆的選項分別是 *Accept all signed packages*（針對外部組織已簽章套件跳出「Install Anyway」警告，仍攔截未簽章套件）與 *Accept any package*（僅建議用於實驗測試）[^17]。為支撐企業基礎設施與 CI，Unity 6.7 新增了命令列參數 `-packageSecurityPolicy`、用於簽章 Git 來源套件的 `upmSign` 旗標、面向內部隔離網路的 *Closed Network* 選項（附帶 `6000.7.1f1` 修補程式，允許在封閉網路內匯出未簽章 UPM 套件），並完成了 Windows 編輯器中全部原始碼/分析器 DLL 的數位簽章，以避免被 Windows Smart App Control 攔截（`UUM-162390`、`UUM-163628`）[^3][^4]。

## **2. 執行期架構、C# 編譯、序列化與 Project Auditor**

Unity 6.7 LTS 為編輯器保留了 **Mono 虛擬機與 .NET Standard 2.1 / C# 9 API 表面**，以確保在研商業專案的穩定性，同時深層嵌入了邁向 Unity 7.0 的過渡基礎設施[^3][^18]。`6000.7.0f1` 將編輯器內附的 .NET SDK 升級至 **.NET 10**（移除舊版 `NetCoreRuntime`，將 Bug Reporter 升級至 `.NET 10.0.14`），在 Project Settings 中新增 **MSBuild script compilation pipeline** 選項，並開放面向 Windows、macOS 與 Linux 的實驗性 **CoreCLR Player** 建置（基於 **.NET 10.0.15** 執行期，已修補 `CVE-2026-50524`、`CVE-2026-50528`、`CVE-2026-57108`、`CVE-2026-62901` 四個安全性漏洞），以及基於 .NET 10 BCL 的實驗性 iOS IL2CPP 選項[^3]。一項微小但對自動化測試極其實用的改進是：編輯器與 Player 二進位檔案如今均會匯出名為 `UnityScriptingBackend`（值為 `IL2CPP`、`CoreCLR` 或 `Mono`）的 C 符號，方便 CI 腳本僅憑 `nm` 或 `dumpbin /exports` 即可精確驗證腳本後端[^14]。

在編譯生命週期管理層，**Fast Enter Play Mode（Reload Scene Only）** 現已擴展為預設套用於透過 `-createProject` 命令列、腳本程式碼建立或缺失 `EditorSettings.asset`{: .filepath} 的專案（從 6.6 升級的專案仍保留原有設定）[^3]。前置處理符號 `UNITY_64` 與 `DEVELOPMENT_BUILD` 在 6.7 LTS 中繼續維持棄用狀態，留出緩衝期供團隊徹底遷移至 **Managed Code Variants**（Debug、Checked、Instrumented、Release），隨後它們將在 **Unity 7.0 Beta 中被徹底停止定義**（`7000.0.0b1` 同時徹底移除了 `BuildOptions.ForceEnableAssertions`、`ScriptCompilationOptions.DevelopmentBuild`、`ContentBuildFlags.DevelopmentBuild`，並將 `CoreBuildData.developmentBuild` 升級為硬編譯錯誤）[^19][^10]。

### **2.1 放寬 Dictionary 序列化限制與升級 Unity Linker**

`Dictionary<TKey, TValue>` 的原生序列化系統（依然維持強制標註 `[SerializeField]` 以及禁止直接在字典欄位上掛載 `[SerializeReference]` 的機制）在 Unity 6.7 LTS 中迎來了一項頗有價值的架構升級：**解除了在結構鍵與值內部使用 `[SerializeReference]` 的限制**[^20][^3]。在 Unity 6.6 中，若作為鍵的結構或類別包含多型 `[SerializeReference]` 欄位，會觸發 `UAC1019`/`UAC1020` 錯誤；而在 Unity 6.7 中，類別/結構鍵以及結構值均允許直接或在繼承圖中巢狀包含 `[SerializeReference]`[^3]。字典 Inspector 亦為被跳過的重複鍵項目增加了 *Select First* / *Select All* 按鈕（`UUM-151199`）；通用序列化器則修復了多物件 `[SerializeReference]` 清單重新排序時的當機（`UUM-161455`）、深層巢狀參考鏈的堆疊溢位（`UUM-159032`），以及 `6000.7.1f1` 中結構↔類別切換時 `EditorJsonUtility.FromJsonOverwrite` 的當機問題[^3][^4]。在 Unity Linker（程式碼裁剪）方面，6.7 新增了對 `link.attributes.xml`{: .filepath} 與 `link.substitutions.xml`{: .filepath} 的自動掃描機制，遵循與 `link.xml`{: .filepath} 相同的慣例（`UUM-161610`）[^3]。

### **2.2 Project Auditor 6.7：CoreCLR 橋樑、URP 精靈與 API 變更**

Project Auditor 重新設計了首頁，成為 Unity 6.7 LTS 官方的遷移稽核中樞，新增了 **Migrate to CoreCLR** 檢視（在升向 Unity 7.0 前對相依於 Mono 的行為進行嚴重度分級）、**Migrate to URP** 精靈、線上套件版本資料庫（`UUM-162500`）、依 Issue ID 隱藏警告功能，以及 `List` 比較中的結構裝箱（boxing）偵測[^3][^1]。撰寫自訂稽核規則的團隊需更新兩處破壞性變更：`com.unity.project-auditor-rules` 套件最低需升級至 **2.0.0**（移除了手動啟停 Roslyn 的選項），並且列舉值 `IssueCategory.FirstCustomCategory` 已被刪除（遷移至 `IssueCategoryExtensions` 的靜態欄位）[^3]。修補程式 `6000.7.1f1` 還修復了開啟 MSBuild 並在 `csc.rsp`{: .filepath} 中組態 `-warnaserror+` 時 Project Auditor 將編譯器警告誤報為錯誤的問題（`UUM-163174`），同時新增了針對 `VisualEffectAssets` 的網格 Read/Write 旗標檢查（`UUM-161609`）[^4]。

## **3. 圖形管線重塑：URP/HDRP 17.7、Unified Upscaling Framework 與光照系統**

圍繞 URP 統一圖形管線的戰略在 Unity 6.7 LTS（URP/HDRP 17.7）迎來了 Unity 6 週期內最大的一次躍升。儘管 **Built-in Render Pipeline（BiRP）** 已自 6.5 起棄用，但 Unity 仍承諾在整個 Unity 6.7 LTS 生命週期內提供完整的維護與錯誤修復支援（徹底移除的時間點仍未鎖定，將視社群回饋而定）；而 **HDRP 17.7** 則維持穩定維護模式，並重點支援 Nintendo Switch 2[^21][^22]。為消除從 BiRP 遷移至 URP 時的光照落差，Unity 6.7 在 *Project Settings > Graphics > URP > Lighting* 中新增了全域設定 **Light Falloff Mode = Quadratic**，使即時與烘焙的點光源/聚光燈都能對應 BiRP 的光強衰減曲線，而無需重新布光整個場景[^14][^23]。

與此同時，6.7 升級文件正式將四項大型圖形功能（及靜態批次處理預設值）標記為過時：`PlayerSettings.gpuSkinning` 被棄用並由 `PlayerSettings.meshDeformation`（`MeshDeformation.CPU` 或 `MeshDeformation.GPUBatched`）取代；**Baked Occlusion Culling** 在新建專案中被隱藏（升級專案保留原有資料）；**Enlighten Realtime GI** 進入最後一個支援版本，並在 `DynamicGI`、`LightingSettings.realtimeGI` 與 `UpdateGIMaterials` 上觸發編譯器警告；**Surface Shaders** 正式標記為過時；此外，為相容 Surface Cache GI，所有新建 URP/HDRP 專案預設停用 **Static Batching**[^5][^3]。團隊還需明確區分屬於 **Unity 7.0 Beta**（不包含在 6.7 LTS 中）的功能，包含 URP 的 π 正規化光照修正、16/32 位元陰影貼圖深度切換、PCSS、Persistent Constant Buffer，以及徹底移除 Progressive CPU Lightmapper[^24]。

### **3.1 URP 17.7 功能突破、Shader Graph 與動態分支（Dynamic Branching）**

URP 17.7 憑藉六項核心升級大幅縮小了與 HDRP 的畫質差距：**Tile-Only Mode** 擴展至 Deferred 與 Deferred+ 路徑（含 XR），將完整的 G-buffer 與光照 Pass 保留在晶片上記憶體中；透過 Renderer Feature 與 Volume 覆寫整合 **Screen Space Reflections（SSR）**；**Ground Truth Ambient Occlusion（GTAO）** 成為新的預設環境光遮蔽演算法（組態遷移至 Volume 覆寫，具備運算著色器路徑與光柵化回退）；**AgX Tone Mapping**；**Fixed Exposure**，方便直接將 HDRP 中製作的光照搬入 URP 而不會被 HDR > 1 截斷；以及新專案預設的陰影 **Slope-Scale Depth Bias**[^14]。URP 同時引入自動跳過機制——當 Camera Culling Mask 與 Renderer Layer Mask 的交集為空時跳過陰影/預先算繪 Pass 以減輕 CPU 負載；在 Unity CLI 中新增 `unity command render_graph` 指令以實現 Render Graph 自動化稽核；並在 Android 與 Windows 的 Vulkan 後端上推出 **Unity Graphics Kernel（UGK）** 早期實驗版本[^14][^23]。

在著色器編譯層面，**DXC** 依然僅在 **Windows + DirectX 12** 上達到生產就緒標準（Vulkan 與 Metal 仍為實驗狀態，且同時開啟 DX11 + DX12 仍會觸發 FXC + DXC 雙重編譯）[^25]。對建置基礎設施效益最顯著的變更來自 URP 對 **Dynamic Branching** 的擴展（新增涵蓋光照貼圖、陰影與法線貼圖），搭配 Graphics Settings/Build Profiles 中的全域 **Fast Build** 開關，可自動將關鍵字轉換為動態分支，將乾淨建置（clean build）耗時削減 **30% 至 70%**（在 Unity 內部 URP 測試專案中，變體數從約 65,000 降至約 20,000，建置時間從 43 分鐘驟降至 18 分鐘，代價是存在需在目標裝置上重新量測的輕微 GPU 執行期開銷）[^14][^24]。Shader Graph 則在 Graph Inspector 中直接新增了 Override Stencil、Override Depth 與 Write Color，免去手寫 ShaderLab 的麻煩；**GPU Resident Drawer（GRD）** 分析體系也迎來四層工具套件：Profiler Rendering 模組、Frame Debugger 中的 `GRD Exclusion Cause` 屬性、Rendering Debugger 中的 *Batching Type* 著色檢視，以及 Rendering Statistics 中的即時統計項目[^14]。

![對比 Unity 在 6.7 LTS 上公佈的各項開銷削減百分比的橫向長條圖](/assets/img/posts/2026-12-21/unity-6-7-lts-build-memory-reductions-en.png){: .shadow .rounded-10 }
_圖 2：Dynamic Branching 與核心最佳化在 Unity 6.7 LTS 上削減了 28.5% 至 70% 的建置、封包大小與記憶體開銷。彙整自 Unity 官方為 6.7 LTS 公佈的內部基準測試資料：URP 著色器變體樣本（約 65,000 → 約 20,000）與建置耗時（43 分鐘 → 18 分鐘）取自內部測試專案；UI Toolkit 對比 Windows 編輯器上的 Unity 6.3；Web 資料為多款行動裝置的平均值（無 LTO 時影格時間 +5.25%，有 LTO 時 +6.19%）[^14][^26][^24]。_

### **3.2 Unified Upscaling Framework（IUpscaler）與致命的 XR 瓶頸**

Unity 6.7 LTS 最受期待的新功能之一是位於 SRP Core 中的 **Unified Upscaling Framework**，它透過統一的 `IUpscaler` 介面及 **Upscaler Priority List** 標準化了各類超解析度方案[^27]。專案無需再針對不同管線撰寫獨立整合程式碼，只需從 *Package Manager > Built-in* 安裝超解析度套件並排列優先順序（例如 DLSS 4.5 → FSR 3/4 → MetalFX → STP）；執行期引擎會自動選用首個與硬體相容的 upscaler，也允許玩家在設定畫面自行切換[^27][^21]。需注意官方文件存在一處細微不一致：解析度縮放參考表標註為 DLSS 4 Super Resolution，而 *What's New 6.7* 與發佈部落格寫的是 DLSS 4.5（Intel XeSS 雖在社群討論中被提及，但尚未列入官方支援表格）[^21][^14][^27]。

> **PCVR / XR 專案高危警告：** Unity 6.7 LTS 的 Unified Upscaling Framework **不支援 XR**。在 URP 6.7 的 XR 裝置上啟用超解析度會導致右眼無法算繪，且 Unity QA 團隊已以 *「by design」* 為由關閉了該缺陷報告（後續追蹤編號 `IN-162564`）[^9]。這項架構變更同時破壞了內建的 STP（在 6.3 URP 上運作穩定）以及 TND Upscaler 等第三方 Asset Store 超解析度外掛程式[^9]。此外，該新框架目前**尚不支援 Frame Generation**，**不會在建置時自動裁剪未使用的超解析度套件**（需手動解除安裝套件以縮減封包大小），且 STP 仍與 Dynamic Resolution 不相容[^27][^21]。
{: .prompt-danger }

### **3.3 Surface Cache GI、Unity Compute Light Baker 與降噪器狀態**

為逐步取代已棄用的 Enlighten Realtime GI，URP 6.7 LTS 推出了 **Surface Cache GI**——一種基於運算著色器的即時漫反射間接光照方案（在硬體支援時自動利用硬體光線追蹤）[^28]。部署 Surface Cache GI 需滿足四個強制條件：加入對應的 Renderer Feature 與 Volume 覆寫、**停用 Static Batching**，以及在 Graphics Settings 中將 `Default Mesh Buffer Target` 設為 `Raw`（允許運算著色器直接讀取 GPU 緩衝區，無需逐網格開啟 CPU Read/Write）[^28][^14]。然而，該技術視訊記憶體（VRAM）佔用巨大，會忽略 Alpha 裁剪（樹葉會像實心塊體一樣遮擋並反彈光線），不會出現在 Reflection Probes 中，且在 URP `17.7.0` 首發版本上已出現 `D3D12` VRAM 無限增長當機回報（在 24 GB 的 RTX 3090 顯示卡上飆升至 72 GB）[^28][^29]。與此同時，`6000.7.1f1` 已修復 Surface Cache GI 在單面幾何體下出現暗斑的問題（`UUM-163517`）[^4]。

在烘焙光照方面，**Unity Compute Light Baker** 仍維持選擇性啟用（opt-in，僅限 URP/HDRP）狀態，且存在三項已知限制：運算模擬模式下速度慢於 Progressive GPU、多卡環境下無法指定特定 GPU，以及缺乏互動式預覽[^30]。**Progressive CPU Lightmapper** 繼續保留過時標籤（將在 Unity 7.0 徹底移除），而全新的 **Runtime Light Probes API** 允許在執行期完全透過程式碼為程序化生成世界建立並註冊 `LightProbes`[^14][^23]。關於降噪器，儘管部分沿襲自 6.5 的舊文件曾寫明 OptiX 將在 6.7 移除，但核對 `6000.7` 官方 API 參考可確認 `LightingSettings.DenoiserType.Optix` **仍以過時（obsolete）狀態保留**，預計延至 Unity 7.0 才徹底撤下，建議團隊提前切換至 OpenImage Denoiser（OIDN）[^31][^32]。

## **4. ECS/DOTS 6.7、Unity.Hierarchy API 清理與 Unity Netcode 7.x 架構**

不同於從 6.5 升至 6.6 時僅對 DOTS 託管元件發出警告，Unity 6.7 LTS 是對 `com.unity.entities` 與 `Unity.Hierarchy` 中諸多舊版架構模式**徹底斷捨離**的節點，同時也見證了 Unity 連線生態系三年來最大規模的重組[^5][^6]。關於 6.7 發售日後社群與 Unity 員工的一項重要勘誤：發佈部落格草稿中曾出現的口號 *「ECS for All — 每個 GameObject 如今都是一個 Entity」* 已被**正式撤回**，因為該功能尚未準備好進入 6.7 LTS[^26][^33]。

### **4.1 Entities 6.7.0：Managed Components、ECB 與 PostLoad 升級為硬編譯錯誤**

所有在 6.6 中被標記為過時的 **Managed Components**（class `IComponentData`）讀寫 API，現已在 `com.unity.entities` `6.7.0` 中正式升級為**硬編譯錯誤**[^34]。編譯器與原始碼產生器將透過三個錯誤碼攔截建置：`CS0619`（呼叫 `EntityManager.GetComponentObject`、`GetSharedComponentManaged`、`Baker.AddComponentObject`、`SystemAPI.ManagedAPI`）、`CS8377`（向要求非託管型別的泛型 API 如 `SystemAPI.Query<T>` 傳入託管型別），以及 `SGJE0025`（`IJobEntity` 的 `Execute` 參數包含託管元件）[^34]。僅包含託管欄位的 `ISharedComponentData` 結構目前仍暫止於 `EA0017` 警告層級[^34]。所有指向 `UnityEngine.Object` 的參照必須改用 `UnityObjectRef<T>`，SubScene 實體切換為非託管元件 `SubSceneReference`（透過 `SubSceneReference.SubScene.Value` 讀取），伴生元件（Light、AudioSource）則在主執行緒改用 `EntityManager.GetCompanion<T>`[^5][^34]。

另有三項 Entities 變更同步轉為硬編譯錯誤：移除了 `EntityCommandBuffer` 的多次回放模式（`PlaybackPolicy.MultiPlayback`，每次回放須重新錄製 ECB）；`PostLoadCommandBuffer` 被 `SceneSystem.LoadParameters` 或 `RequestSceneLoaded.ImportEntity` 中的 `ImportEntity` 欄位取代；`SubScene.HierarchyColor` 被移除[^5][^34]。此外，由於 Entity 記憶體對齊調整為 8 位元組，Entities 序列化檔案格式升級了 `CurrentFileFormatVersion`，迫使專案在 6.7 中開啟後**重建全部 SubScene 快取**[^3]。工具鏈升級方面，6.7 在 Scene View 中新增 `id=` 篩選器與 `F` 鍵聚焦實體快速鍵；將 Memory Profiler 篩選語法改為 `t:`/`w:`/`entities>100`；允許透過 *Memory Settings* 或 CLI 組態 Archetype 與 Query Allocator 記憶體預算（預設每 World 16 MB）；同時棄用了 Write Groups（`[WriteGroup]`，改用標籤元件搭配 `WithNone<T>()`）及 `UnityEngine.Experimental.AI` 命名空間（遷移至 `Unity.AI.Navigation.LowLevel` 下的 `NavWorld` + `NavQueryBuffer`）[^14][^5]。

### **4.2 徹底移除 40+ 個 Unity.Hierarchy API 與下一輪編譯錯誤浪潮**

`Unity.Hierarchy` 命名空間嚴格執行了兩階段淘汰路線：所有在 Unity 6.6 中曾報編譯錯誤的 40 餘個 API——包含 `HierarchyWindow.InitializingView`（替換為 `BindView`/`UnbindView`）、`HierarchyViewModel` 的整個 `*AllFlags`/`*AnyFlags` 方法族與 `bool recurse` 多載、`RegisterNodeTypeHandler`/`UnregisterNodeTypeHandler`、`HierarchyNodeTypeHandlerBase` 接收 `Hierarchy` 的建構函式及 `Dispose`/`ChangesPending`/`IntegrateChanges`，以及 `HierarchyFlattenedNodeChildren` 與 `HierarchyViewNodesEnumerable`——現已**從原始碼中徹底刪除**（編譯器不再給出替代建議）[^5]。與此同時，6.6 中尚處於警告層級的 API 現已升級為**硬編譯錯誤**：`HierarchyExtensions.GetEntityId`/`GetEntityIds`/`GetNode`/`GetNodes`（遷至 `Hierarchy` 類別上的對應方法）、`Hierarchy.GetHashCode(node)` 與 `GetNodeHashCode`（改為覆寫 `GetUIDInfo`/`WriteUIDs`/`ReadUIDs`），以及 `HierarchySearchFilter.NumValue`（改為 `string` 型別的 `Value`）[^5]。作為補償，6.7 的 Hierarchy 視窗為損壞的預製件增加紅色圖示、為缺失首個腳本的 GameObject 增加灰暗圖示、在搜尋框內直接顯示結果計數，並新增 *Update Time Budget* 更新時間預算選項（預設 0.5 ms）[^14]。

![對比 Unity 6.6、Unity 6.7 LTS 與 Unity 7.0 Beta 三欄中 API 破壞程度升級的矩陣圖](/assets/img/posts/2026-12-21/unity-6-7-lts-breaking-api-escalation-matrix-en.png){: .shadow .rounded-10 }
_圖 3：API 破壞性升級路線將 6.6 中的大批警告在 Unity 6.7 LTS 推進為硬編譯錯誤。對比七組結構性破壞變更在 Unity 6.6、Unity 6.7 LTS 與 Unity 7.0 Beta 之間的嚴重程度[^5][^3][^10]。_

### **4.3 連線生態系重構：Unity Netcode 7.x（GhostObjects）、NGO 3.x 與 Transport 7.0**

一處極易引起版本號混淆的重大結構變動在於：自 `6000.7.0b1` 起，**Netcode for Entities** 脫離核心內建套件佇列，回歸獨立套件模式並直接從 **7.0.0** 起步，隨後在 `7.2.0`（2026 年 11 月 5 日；現已更新至 `7.3.0`）正式更名為 **Unity Netcode**[^6][^15]。升至 `7.0.0` 帶來三項需仔細排查的破壞性變更：所有操作 Netcode World 的 API 將參數/回傳型別由 `World` 改為 **`NetcodeWorld`**（需手動修改回傳型別及 `List<World>`）；大小寫規範化 `NetCode` → `Netcode`，並將 `NetworkTime`/`NetworkTimeSystem` 遷至 `Unity.Netcode.NetcodeTime`——**隱藏陷阱**在於 Entities 會在缺乏 `UpdateBefore`/`UpdateAfter` 時對系統全名取雜湊來決定執行順序，更改命名空間可能靜默打亂預測系統的更新次序；此外，`AutoConnectPort` 預設變為非零值，*Single-World Host Mode* 成為預設模式[^6][^5]。最大亮點在於 `7.2.0` 正式發佈了 **GhostObjects**（`GhostBehaviour`、`PredictionUpdate()`、`PredictionPhysicsUpdate()`），結合 6.7 物理核心對 `Rigidbody` 回滾的改進，將用戶端預測與延遲補償直接帶入了 GameObject 工作流程[^15]。

在 **Netcode for GameObjects（NGO）** 分支，`3.0.0`（自 `6000.7.0b3` 起預設內建於 manifest 中；僅支援 Unity 6.7+）建立起了對 **Netcode for Entities 7.0.0 的硬相依性**，並在開啟專案時自動產生 **`NetcodeConfig`** 組態檔（即便 NGO 3.0 尚未用到 N4E，也建議立即提交至 VCS），同時重新命名了組件與命名空間（`Unity.Netcode.Editor` → `Unity.Netcode.GameObjects.Editor`、`NetworkTime` → `Unity.Netcode.GameObjects.Timing`）[^35][^5]。NGO `3.2.0`（2026 年 11 月 5 日）正式解鎖了在同一 GameObject 上並行執行 NGO 與 Unity Netcode 的混合工作階段模式（hybrid sessions）[^15]。傳輸層方面，`com.unity.transport` 由 `6.7.0` 升級至 `7.0.0`，將 `DataStreamReader`/`DataStreamWriter` 遷入 `com.unity.collections`，並解除了 `DefaultDriverConstructor` 中 `INetworkInterface` 的非託管限制[^36][^6]。

## **5. UI Toolkit、uGUI/TMP、2D 生態系、動畫、Graph Toolkit 與音訊**

Unity 6.7 LTS 的 UI 領域見證了 UI Toolkit 與 uGUI 的同步成熟，但也伴隨直接影響介面樣式與舊版程式碼的破壞性變更。

在 **UI Toolkit** 中，最關鍵的破壞性變更位於 **Theme Priority** 規則：Theme Style Sheet（`.tss`）及其匯入的 USS 檔案中的所有選擇器，如今**無論 CSS 優先權（specificity）高低，始終覆寫 Unity 內建樣式**[^5]。例如，TSS 中一條設定按鈕顏色的規則會直接覆寫預設的 `:hover` 狀態，除非開發者明確定義 `:hover`；開啟專案時，Console 會列出受影響的選擇器並將詳細報告儲存至 `Logs/`{: .filepath} 目錄（處理期間可在 *Project Settings > UI Toolkit* 中暫時啟用 *Legacy theme priority*）[^5]。新功能方面，UI Toolkit 6.7 正式將以下能力推向生產就緒：直接在 Scene/Hierarchy 中編輯 UI、針對 `VisualElement` 的關鍵影格動畫（透過 Animator/Timeline 與 GameObject 共用 Animation Clip）、所有執行期面板預設啟用 **Advanced Text Generator（ATG）**（完整支援 Unicode、RTL/BiDi、ZWJ Emoji，文字產生 CPU 效能提升 10%–40%）、現代 CSS 屬性（`linear-gradient()`、`radial-gradient()`、`gap`、`z-index`、`box-shadow`）、不相依於 Addressables 的內建 **Localization & Smart Strings**、**Font Subsetting**、`PanelRenderer.trackScreenSpacePosition` 以及 `com.unity.ui.figma` 套件[^14][^37]。相較 Unity 6.3，UI Toolkit 6.7 的 USS 處理速度提升 **1.5×–2×**，託管/原生記憶體降低最高 **31%**，元素建立提速 **1.18×–2.3×**（於 Samsung Galaxy A14 IL2CPP 上測得），並修復了 OpenGL ES / WebGL 2.0 超出頂點 Uniform 上限時 UI 消失的缺陷[^14]。

在 **uGUI 與 TextMesh Pro** 方面，`6000.7.0f1` 移除了 25 餘個已棄用多年的舊 API——包含 `TouchInputModule`、`StandaloneInputModule.inputMode`、`TMP_Text.enableWordWrapping`、`TMP_Text.enableKerning`、`TMP_FontAsset.fontInfo`、`Graphic.OnPopulateMesh(Mesh)`、`BaseMeshEffect.ModifyMesh(Mesh)` 與 `Selectable.allSelectables`——並將 `TMP_FontUtilities`、`KerningPairKey` 以及 `EventSystem.SetUITookitEventSystemOverride` 升級為硬編譯錯誤[^3]。`CanvasScaler` 的預設參考解析度從 800×600 調整為 1920×1080[^3]。作為補償，uGUI 獲得了極實用的新元件：**Safe Area**（自動適配瀏海/挖孔螢幕）、**Raycast Receiver**（零繪製呼叫的隱形點擊區域，取代透明 Image）、`ContentSizeFitter` 上的 Max Width/Max Height 及 Clamped 模式、TMP 實驗性 ATG 支援（注意僅適用於 *dynamic font assets*）、零 GC 配置的 `TMP.SetText(ReadOnlySpan<char>)`，以及移動內容未變的世界空間畫布（World Space Canvas）時不再重建批次的最佳化[^14][^38]。

其餘支撐子系統中，技術團隊需要重點把控五項核心破壞與升級：

- **動畫（Playables Delay）：** 全部 Playables 延遲 API（自 2019.1 起棄用）——包含 `PlayableExtensions.SetDelay`、`GetDelay`、`IsDelayed`、`PlayableBehaviour.OnBehaviourDelay`、`FrameData.effectiveParentDelay` 與 `PlayState.Delayed`——現已**引發硬編譯錯誤**，必須改由父級 `PlayableBehaviour` 自行控制速度與延遲[^5]。
- **音訊（Scriptable Audio 與舊版 API）：** `ProcessorInstance.CreationParameters` 被棄用並轉向 `GeneratorInstance.CreationParameters` / `RootOutputInstance.CreationParameters`——重新編譯原始碼僅會產生警告，但**預先編譯的 `.dll`（包含 Asset Store 外掛程式）若不基於 6.7 重新編譯，將在執行期擲出 `MissingMethodException`**[^5]。同時，`AudioClip.isReadyToPlay`、回傳新陣列的 `AudioSource.GetOutputData(int, int)`、`AudioSettings.SetDSPBufferSize` 與 `roomRolloffFactor` 等舊音訊 API 升級為硬編譯錯誤[^5]。新能力方面，6.7 推出了在主執行緒之外非同步處理裝置連線的 **Enhanced Audio Foundation（EAF）**、原生 **7.1.4** 環繞聲輸出、Android 上 VideoPlayer 的 **Dolby Atmos（E-AC3-JOC）** 解碼，以及內建的 1–3 階 **Unity Quad+ Ambisonic Decoder**[^14]。
- **2D 與物理：** URP 2D 從 `Core2D.hlsl` 中移除了 `SetUpSpriteInstanceProperties()`，但新增了 `Light2D` 與 `Shadow2D` Shader Graph；`com.unity.2d.physics` 補充了 Physics 2D（Core）元件（`Physics Pose`、`Physics Area`、`Physics Constraint`）與獨立 Profiler 模組；**Entity Tiles** 脫離實驗狀態；3D `BoxCollider` 新增 *Fit to Self / Fit to Children* 按鈕[^3][^14]。
- **Graph Toolkit：** 新增 **State Machines** 圖型別、*Set Variable* 節點、多型連接埠（`WithDataTypes`），以及透過 `NodeView<T>`/`StateView<T>` 自訂節點介面，但悄然改變了 `DataTypeStyleMapper.Register(Type, null, Color)` 的行為（如今會隱藏圖示而非保留預設圖示；需使用 `Register(Type, Color)` 多載來保留圖示）[^14]。
- **Content Directories 與預製件：** Content Directories 切換為逐資產獨立的**單次建置（single-pass）**，將 Addressables 報告整合進 Build Analysis 統一視窗，新增支援增量建置的 `AssetPostprocessor.OnProcessScene(Scene, SceneImportContext)`；同時對 Unity 3.3 及更早版本的預製件格式發出棄用警告（Unity 7.0 將移除升級路徑）[^14][^5]。

## **6. 跨平台基礎設施：Windows 動態 CRT、Android、Apple Swift、XR、Web 與 Linux**

在目標發佈平台層面，Unity 6.7 LTS 觸及了作業系統最底層的二進位規範——從 Windows 的 C 執行期連結方式、Android 的 Java 類別可見性鎖定、Apple Swift 專案標準化，一直到 Linux 建置伺服器支援矩陣的更新。

### **6.1 Windows：動態連結 Visual C++ 執行期（/MD）與 Steam 建置設定檔**

Unity 6.7 LTS 一項核心二進位變更在於：Windows Desktop 與 Windows Dedicated Server 的全部原生二進位檔案（`UnityPlayer.dll`、主執行檔、`UnityCrashHandler64.exe`、`mono-2.0-bdwgc.dll`、`GameAssembly.dll`）從靜態連結（`/MT`）切換為**動態連結（`/MD`）Microsoft Visual C++ 執行期**[^5][^39]。預設情況下，Unity 會透過 **Copy Visual C++ runtime libraries** 選項（`PlayerSettings.Windows.copyVCRuntime`，預設啟用）自動將 `vcruntime140.dll`、`vcruntime140_1.dll` 與 `msvcp140.dll` 三個檔案複製至 `UnityPlayer.dll` 同層目錄（無需複製 `ucrtbase.dll`，因為 Windows 10 及以上系統已內建）[^5]。

如果完整分發整個建置目錄，遊戲可正常運作。但任何僅擷取固定檔案清單的**自訂安裝程式、檔案過濾封裝腳本、修補程式（patcher）或 DRM 殼**，都必須同步更新以納入這三個新 DLL；否則若玩家電腦未安裝 VC++ 可轉散發套件，程式將在執行第一行程式碼前直接當機並報錯 `VCRUNTIME140.dll was not found`[^5]。僅當透過 Steamworks Common Redistributables 等自動安裝 VC++ 執行期函式庫的管道發佈時才應停用 `copyVCRuntime`，且絕不允許第三方 C++ 外掛程式將舊版 `vcruntime140.dll` 覆寫至根目錄，因為 Windows 始終優先載入應用程式目錄中的 DLL[^5]。與此同時，Unity 6.7 在 Platform Browser 中新增獨立的 **Steam** 組態（基於 Windows/macOS/Linux），為新建 Windows Standalone 專案預設啟用 **DirectStorage**（僅在 Windows 11 上發揮完整效能，不使用 GPU 解壓縮），並繼續提醒 **Windows on Arm 不支援 Vulkan** 的限制[^14][^3][^40]。

### **6.2 Android：鎖定內部 Java 類別、移除 libmain.so 與升級 Gradle 9.3.1 / AGP 9.1.1**

在 Android 平台上，Unity 6.7 LTS 實施了三項直接衝擊原生外掛程式與行動端程式碼的破壞性變更：（1）將 `com.unity3d.player` 套件內一批內部類別與介面（如 `NativeLoader`、`UnityPermissions`、`Camera2Wrapper`、`GoogleARCoreApi`、`AudioVolumeHandler`、`NetworkConnectivity`、`UnityPlayer.setMainSurfaceViewAspectRatio`）的存取權限**由 `public` 收緊為 package-private**，導致任何直接掛鉤內部類別的 Java/Kotlin 外掛程式編譯失敗（僅 `UnityPlayer` 及其子類別維持 `public`）[^5]；（2）**徹底移除 `libmain.so`**（Java 層現直接載入 `libunity.so` 與 `libil2cpp.so`）[^3]；（3）將 `TouchScreenKeyboard.Android.consumesOutsideTouches`、`closeKeyboardOnOutsideTap` 及內建舊版 ARCore API（`ARCoreEnabled`、`ARCoreUpdate`——需遷至 Google ARCore XR Plug-in；Unity 7.0 Beta 徹底刪除）升級為硬編譯錯誤[^5][^10]。此外，RenderGraph 改由 `UvOrigin` 自動處理 Y 軸翻轉，並將 blit helper 的預設目標 slice 索引從 `0` 改為 `-1`，因此任何在 Android 上手動翻轉 Y 軸的程式碼都需排查以防畫面倒置[^39]。

| 工具鏈元件 | Unity 6.6（`6000.6.12f1`） | Unity 6.7 LTS（`6000.7.1f1`） | 部署與相容性說明 |
| :---- | :---- | :---- | :---- |
| Gradle / Android Gradle Plugin | `9.1.0` / `9.0.0` | **`9.3.1` / `9.1.1`**[^41] | 新增與 Target API Level 解耦的獨立 Compile API Level 設定（`compileSdkVersion`，支援次版本 `36.1`）[^14]。 |
| Android NDK / OpenJDK / Build Tools | `r27c` / JDK 17 / `36.0.0` | `r27c` / JDK 17 / `36.0.0`[^42] | CLI Tools `21.0`、Platform Tools `37.0.1`、CMake `3.22.1`；Hub 預設安裝 Android SDK 16（API 36）；維持最低 API 26、OpenGL ES 3.1+ 及 16 KB 頁面大小警告[^42][^43]。 |
| Apple iOS / iPadOS / tvOS 與 Xcode | OS 15+ / Xcode 16+ | **OS 16.0+ / Xcode 26+**[^40] | 在 6.7 中開啟的專案會自動將最低版本升至 `16.0`；移除舊版 GameCenter 並棄用 `iPhoneInput`；**Swift Xcode Project Type** 達到生產就緒[^5][^44]。 |
| Desktop Linux 編輯器與 CI | Ubuntu 22.04 / 24.04 | **Ubuntu 24.04 / 26.04**[^40] | 編輯器終止支援 Ubuntu 22.04（徹底解決 6.6 在 Ubuntu 26.04 上的 `libxml2.so.2`/ICU ABI 錯誤）；推出官方 Docker 映像檔 `unity/editor-base`[^14]。 |

### **6.3 Apple Swift Xcode、XR（OculusXR 與 Android XR）、Web 與 Linux Docker**

在 **Apple 生態系**方面，Unity 於 2026 年 12 月 10 日正式將面向 iOS/iPadOS/tvOS 的 **Swift Xcode Project Type** 移出實驗狀態、推進至**生產就緒**——同時將最低 OS 版本由 15 提升至 **16.0** 並要求 **Xcode 26+**（Intel `x86_64` Mac 繼續維持棄用，而 Swift 下的 *Unity as a Library* 則延後至 Unity 7.x）[^44][^40]。遷移至 Swift 後，Xcode 後處理腳本（`PostProcessBuild`）必須更新路徑，因為 `Info.plist`{: .filepath} 與 tvOS storyboard 檔案已移至 **`MainApp`**{: .filepath} 目錄；Firebase 與 LevelPlay 等主流 SDK 已支援該新標準[^44]。需留意一處文件細節：6.7 系統需求表中 visionOS 2 一欄仍誤標為 Xcode 16 Beta 6（極可能尚未與 iOS/tvOS 的 Xcode 26+ 需求同步更新）[^40]。

在 **XR 平台**方面，需記錄 2026 年 6 月計畫公告（宣稱升至 6.7 將自動徹底移除 `com.unity.xr.oculus`）與 2026 年 12 月 9 日實際發佈升級文件（表明該套件處於棄用狀態且在編輯器中 *「不建議用於生產」*）之間的差異[^39][^5]。即便如此，遷移至 **Unity OpenXR: Meta**（`com.unity.xr.meta-openxr` 2.1+）仍是必行之路[^45]。Unity 6.7 新增對 **Android XR**（Samsung Galaxy XR，API 34+，建議 Vulkan 1.1）的支援，為 Meta Quest 帶來 **Temporal Pixel Synthesis（TPS）**，最佳化 Quad views，並在使用 OpenXR `1.19.0+` 時支援後處理階段跳過 foveation（僅在停用 MSAA 時生效）[^40][^14][^46]。

在 **Web 平台**方面，*WebGPU Device Filter Asset* 現已依瀏覽器核心預設內建——**Chromium 146+、Firefox 152+、Safari 26+**（較低版本自動回退至 WebGL 2）——並新增 **Maximum Size Reduction** 壓縮模式，可將程式碼體積平均削減 **28.5%**（代價是無 LTO 時影格時間 +5.25%，有 LTO 時 +6.19%）；同時新增面向 **WebAssembly64（最高 16 GB 堆積記憶體）的 Burst** 支援，並維持 Progressive Asset Loading（與 *Name Files as Hashes* 及 *Decompression Fallback* 不相容）[^14][^47]。最後，在 **Linux 與嵌入式系統**領域，編輯器轉向 Ubuntu 24.04 與 26.04 並隨附 Docker Hub 官方映像檔 **`unity/editor-base`**，徹底免除了 Unity 6.6 在 Ubuntu 26.04 上必須手動執行的 `patchelf` 修補操作；QNX 則為 RTOS 7.1 新增 Network Stack（`io-pkt`/`io-sock`）選擇項[^14]。

## **7. 商業 SDK 生態系（IAP 5、EDM 2.2）與 DevOps CI/CD**

向 Unity 6.7 LTS 的遷移恰逢營利 SDK 與自動化建置管線層的三處關鍵基礎設施斷點，需要 DevOps 團隊與遊戲研發團隊同步介入。

第一，**Unity 6.7 LTS 在標準 manifest 中預設預裝 Unity IAP 5**[^7]。鑑於 Unity IAP 4 已於 2026 年 6 月終止支援，**任何使用 IAP 4 且未完成程式碼遷移就直升 Unity 6.7 LTS 的專案都會在建置階段立即失敗**[^7]。遷移至 IAP 5.4+（2026 年 12 月 3 日最新 `5.6.2`）同時解決了 Apple App Store 向 **StoreKit 2** 過渡的需求（收據格式變動將影響後端驗證伺服器），並為預計 2027 年 8 月生效的 **Google Play Billing Library 9** 截止期限做好準備（API 重新命名如 `GooglePlayProrationMode` → `GooglePlayReplacementMode`）[^7][^48]。需特別留意：IAP 5+ 已將 Amazon Appstore 轉為 *custom store* 流程，並**停止支援 Windows Store / UWP**[^7]。

第二，繼 Google 於 2026 年 9 月 26 日正式棄用 EDM4U 並於 10 月 26 日封存凍結程式碼存放庫後，Unity 6.7 LTS 將官方套件 **External Dependency Manager（`com.unity.external-dependency-manager@2.2.0`**，承接 9 月首發的 `2.1.0`）直接納入 UPM 生態系，維持 XML 檔案相容並同時支援 Gradle、CocoaPods 與 Swift Package Manager（移除了 Pre-Gradle 解析、ABI Stripping 並棄用了 `VersionHandler`）[^49][^3]。

第三，在 **DevOps 與 CI/CD 自動化**層面，基礎設施工程師必須立即處理以下四項要點：

1. **Unity DevOps Build Automation V1 API 關停節點（約 2026 年 12 月 21 日）：** 就在當下時間點，V1 API 端點被徹底下線並回傳 HTTP `410 Gone` 或 `404 Not Found`[^8]。CI 腳本需遷至 V2 API（以 `GET /orgs/{orgid}/projects` 取代 `/api/v1/projects`，依專案查詢建置目標，直接在 Unity Dashboard 上建立專案與管理 Webhook）[^8]。同時，雲端建置節點僅繼續保留 Windows 11 `24H2`（`22H2` 僅限主機平台）、macOS Sequoia 以及 Xcode 16.2–16.4 / Xcode `26.x`[^8]。
2. **Diagnostic Data Collection 自動重新啟用陷阱：** Unity 6.7 將診斷資料收集設定從 *Project Settings > Services > Diagnostics* 遷至各個 **Build Profile** 中[^5]。升級後，所有曾繼承專案預設值的 Build Profile 都會被**重設為 Enabled，即便專案先前已將其停用**（不過若專案未連結 Unity Cloud，Unity 不會實際收集資料）[^5]。若要在 CI 上徹底關閉，必須建立並提交帶有 `Disabled` 旗標的 Build Profile 檔案，並在建置時傳入 `-activeBuildProfile`[^5]。
3. **CI 快取與 Accelerator V2 限制：** `Library/DataStore`{: .filepath} 與 `Library/BuildHistory`{: .filepath} 目錄結構沿襲自 6.6（並在 Build Profile 中新增固定輸出目錄的 *Build Destination* 選項，以及 `6000.7.1f1` 中的 CLI 旗標 `-skipSceneTemplateDialog`）[^50][^14][^4]。然而，已知缺陷 **`UUM-165903`** 導致 **Accelerator V2 僅在透過 Unity Hub 開啟專案時運作，在 `-batchmode` 下完全失效**——這對自動化建置農場構成了重大障礙[^4]。
4. **提交套件安全原則：** 在 6.7 上啟用建置管線前，必須將 `ProjectSettings/PackageManager.policy`{: .filepath} 提交至程式碼存放庫，並核查全部內部套件的簽章狀態[^5]。

## **8. 早期回歸稽核（6000.7.0f1–6000.7.1f1）與第三方相容性**

儘管貼有 LTS 標籤，Unity 歷史發版規律顯示最初的修補程式（`.0f1`–`.1f1`）往往伴隨較高的穩定性波動。截至 2026 年 12 月 21 日，`6000.7` 分支距離 GA 僅過去 12 天，僅發佈了 **`6000.7.1f1`**（12 月 17 日）一個修補版本，而 **`6000.7.2f1`** 已作為修復目標出現在 Unity Issue Tracker 上，但尚未發佈[^4][^51]。

![展示 6000.7.0f1、6000.7.1f1 與 6000.7.2f1+ 中已修復和未修復缺陷狀態的流程圖](/assets/img/posts/2026-12-21/unity-6-7-lts-patch-regression-audit-en.png){: .shadow .rounded-10 }
_圖 4：修補程式 `6000.7.1f1` 解決了組件損壞問題，但仍有 5 項生產風險需等待 `6000.7.2f1+`。彙整截至 2026 年 12 月 21 日的 Unity 6.7 LTS 修補程式稽核狀態。註：`UUM-164418`（Steam Deck < 1 FPS）已從 `6000.7.1f1` 的 Known Issues 清單中撤下，但未出現在 Fixes 中且在 `7000.0.0b2` 上仍為未修復狀態，面向 Steam Deck 發佈前必須自行實測[^3][^4][^52][^51]。_

### **8.1 官方已知問題與社群回報回歸**

除 Unity 在 `6000.7.1f1` 發佈說明中公開承認的問題（如 `UUM-163863` 導致 MPPM Virtual Players 上 Burst 失效、`UUM-164727` 導致 macOS 調整視窗大小時 Metal 記憶體洩漏，以及 `UUM-164737` 導致 CoreCLR 下遺失自訂動畫曲線）[^4]之外，2026 年 12 月下旬 Unity Discussions 與 Reddit 的技術社群還集中反映了四類值得關注的編輯器效能回歸：

- **單一腳本編譯耗時暴增：** 開發者 FcsVorfeed 回報，儲存單一腳本時的編譯耗時從 **`6000.6.12f1` 的 10 秒暴增至 `6000.7.0f1` 的至少 24 秒**（+140%）；Unity 員工（`jivalenzuela`）確認這並非預期行為，正在徵集缺陷報告以展開調查[^53]。
- **資產匯入器卡死、Library 損壞與編輯器記憶體膨脹：** 多位開發者報告在按下 `Ctrl+S` 或離開 Play Mode 時編輯器徹底卡死並導致 `Library/`{: .filepath} 目錄損壞，被迫耗時 1–2 小時重新匯入；r/Unity3D 上的 b4nto 因離開 Play Mode 長達 1–2 分鐘而被迫降回 6.6，並發現預設自動開啟的 **Deep Scene and Prefab Indexing** 會使記憶體倍增（停用後離開耗時降至約 40 秒），OCASM 也記錄到編輯器記憶體相比 6.3 增加了約 2 GB，且無法再設定 `standby import worker count = 0`[^53][^33]。
- **Project Auditor 與 Unity Cloud 連結提示：** 部分升級團隊抱怨更新本機專案時會跳出連結 Unity Cloud 的提示以及執行稽核時出現卡死（但 Player7 的反證指出，部分卡死源自舊版第三方資產如 VoxelPlay < `v4`，已在 `v4` 修復）[^26][^53]。
- **6.3 直跳 6.7 使用者的額外警告：** 新揭露的 `UUM-168088` 會使為 `6000.3` 撰寫且繼承 `ILayoutElement` 與 `LayoutGroup` 的自訂腳本在 `6000.6+` 上編譯失敗；`UUM-167274` 則會在專案將 API Compatibility Level 設為 `.NET Framework` 時引發 `CS0433`（`ApplicationSettingsBase` 衝突）[^4]。

### **8.2 6000.7 上的第三方生態系相容性**

| 套件 / 中介軟體 | Unity 6.7 LTS 驗證狀態 | 回歸、陷阱與因應措施 |
| :---- | :---- | :---- |
| **FMOD for Unity** | **`2.03.16`**（2026 年 12 月 10 日）官方支援 6.6 與 6.7[^54]。 | 離開播放模式當機：`RuntimeManager.HandlePlayModeStateChange` 在 `OnApplicationQuit` 執行前便在 `ExitingPlayMode` 觸發 `Destroy()`，引發 `fmodstudioL.dll` 記憶體存取錯誤（搭配 Photon Voice 時尤為明顯）。由於該執行個體現已標註 `[AutoStaticsCleanup]`，暫時解法為同時移除 `ExitingPlayMode` 判斷並改為 `[NoAutoStaticsCleanup]`[^54]。 |
| **Odin Inspector** | 最新修補程式已支援 `6000.7`[^55]。 | 已修復在 `6000.7` 與 `7000.0` 上觸發 `"UnityEngine.EntityId is 0 in this version of Unity"` 日誌報錯的問題[^55]。 |
| **Addressables** | 報告已整合至 6.7 Build Analysis[^14]。 | `UUM-167223`：在 `6000.7.1f1` 啟用 **Optimize Mesh Data** 時會誤刪材質所需的網格頂點資料；若出現網格顯示異常需暫時停用該選項[^4]。 |
| **XR Interaction Toolkit / TND Upscaler** | XRI **`3.7.0`** 已面向 6.7 發佈；TND Upscaler **在 XR 上損壞**[^56][^9]。 | 無論是否將 XRI 升至 `3.7.0`，PCVR/OpenXR 專案均直接受到 Unified Upscaling Framework 缺乏 XR 支援（`IN-162564`）的影響[^9]。 |
| **Cinemachine / Behavior / Wwise** | Cinemachine 3（核心套件）、Behavior **`1.0.17`**（維護態）；**Wwise 尚無針對 6.7 的官方公告**[^57][^58]。 | Cinemachine 修復了 Timeline 預覽時 Game View 閃爍的問題（`UUM-163014`）[^3]。使用 Wwise 的團隊在截至 2026 年 12 月 21 日尚未見 Audiokinetic 官方確認前，需直接透過 Wwise Launcher 核查支援情況。 |

## **9. 架構決策框架與 10 步實戰遷移流程**

在 2026 年 12 月底決定升至 Unity 6.7 LTS 的時機，必須在 6.6 分支終止安全性支援的迫切性與 `6000.7.x` 修補程式序列尚處早期階段之間取得平衡。下表為五類典型專案明確了行動策略：

| 專案背景 | 行動建議（截至 2026 年 12 月 21 日） | 技術依據與策略反轉條件 |
| :---- | :---- | :---- |
| **目前運行於 Unity 6.6（`6000.6.12f1`）** | **短期發版維持 `6000.6.12f1`；立即基於 `6000.7.1f1` 開設試點分支；於 `6000.7.2f1+` 鎖定生產切換。** | 6.6 分支已於 2026 年 12 月 9 日 EOL，必須遷離；但應等待 `UUM-165903`、`UUM-167223`、`UUM-166252` 與 FMOD `2.03.16` 在 2027 年初趨穩後再推動全員遷入 6.7[^2][^4]。 |
| **相依於超解析度的 PCVR / OpenXR 專案** | **暫緩升至 6.7 LTS；繼續錨定 Unity 6.3 LTS（`6000.3.31f1`）。** | Unified Upscaling Framework 不支援 XR（`IN-162564`），會導致右眼算繪損壞並波及 STP 與 TND Upscaler；6.3 LTS 標準支援可持續至 2027 年 12 月 4 日（Enterprise 至 2028 年 12 月）[^9][^2]。 |
| **在 6.3 LTS 上穩定營運的線上服務產品** | **在 2027 年第一季內維持 6.3 LTS；自 `6000.7.3f1+` 起重新評估。** | 2027 年內無 EOL 壓力；僅當急需 URP SSR/GTAO、Surface Cache GI，或 `BatchDrawCommandIndirect` 的 CPU 效能紅利（社群實測 `6000.7.0f1` 較 `6000.3.19f1` 降低 35–45% CPU 耗時）時才值得提前升級[^59]。 |
| **2027 年及之後上線的新專案** | **直接基於 `6000.7.1f1` 立項（並持續跟進 `6000.7.x` 修補程式）。** | 完整享受持續至 2028/2029 年底的 LTS 週期、現代化的 URP 17.7 架構、內建 Localization、單次 Content Directories，以及邁向 Unity 7.0 最乾淨的演進路徑[^1]。 |
| **提前籌備 Unity 7.0（CoreCLR / C# 14）** | **搭建獨立 CI 分支，在 6.7 LTS 上執行 Project Auditor *Migrate to CoreCLR* 與實驗性 CoreCLR Player。** | 嚴禁在 6.7 上用 CoreCLR 進行商業發版（仍存在 `UUM-164737` 動畫曲線遺失問題）；利用 6.7 LTS 在 7.0 GA 前清理完 Domain Reload、BiRP 與 `UNITY_64`/`DEVELOPMENT_BUILD`[^4]。 |

### **9.1 從 Unity 6000.6.12f1 遷移至 6000.7.1f1+ 的 10 步實戰流程**

1. **在開啟 6.7 編輯器前預審商業 SDK 與套件相依性：** 若專案使用 Unity IAP 4，切入 6.7 前**必須先完成向 IAP 5.4+（或 `5.6.2`）的遷移**，以防建置瞬間中斷[^7]。同時清理 `com.unity.inputsystem` 與 `com.unity.charactercontroller` 的獨立版本參照，規劃用 `com.unity.external-dependency-manager@2.2.0` 取代 Google EDM4U，並核對 FMOD 版本（若為 `2.03.16`，提前備好移除 `ExitingPlayMode` 條件與 `[NoAutoStaticsCleanup]` 修補程式）[^3][^54]。
2. **使用 `6000.7.1f1` 在遷移分支開啟專案並立即提交兩項新基礎設施檔案：** 切勿跳過 `6000.7.1f1`，以免遭遇 `UUM-164419` 組件損壞[^4]。開啟後立刻覆核並提交 `ProjectSettings/PackageManager.policy`{: .filepath} 與 `NetcodeConfig`（若啟用 NGO 3.x）；若發現編輯器記憶體異常暴漲，立即停用 *Deep Scene and Prefab Indexing*[^5][^33]。
3. **清零 Entities、Hierarchy、動畫、uGUI 與音訊的全部硬編譯錯誤：** 將所有 Managed Components 改為結構 + `UnityObjectRef`/`GetCompanion`，將 `SubScene` 換為 `SubSceneReference`，放棄 ECB `MultiPlayback`，用 `RequestSceneLoaded.ImportEntity` 取代 `PostLoadCommandBuffer`；更新 `HierarchyExtensions` 方法與已移除的 `Unity.Hierarchy` API；改用父級 `PlayableBehaviour` 替代 Playables Delay；清理 25+ 個舊 uGUI/TMP 與音訊 API，同時**重新編譯全部呼叫 Scriptable Audio Pipeline 的音訊 DLL** 以避免 `MissingMethodException`[^5][^3]。
4. **遷移至 Unity Netcode 7.x 並驗證系統更新順序：** 將 `World` 型別改為 `NetcodeWorld`，執行 Script Updater 將 `NetCode` 取代為 `Netcode`，並重點排查未宣告 `UpdateBefore`/`UpdateAfter` 的預測系統，防止因系統全名雜湊變動引發隱蔽的順序錯亂[^6]。
5. **覆核 Collections 記憶體安全檢查與 UI Toolkit Theme Priority：** 排查過去相依於 `UNITY_DOTS_DEBUG` 開啟 `Native*`/`Unsafe*` 安全檢查的 QA/Development 組態，改切為 Managed Code Variants 中的 Checked/Debug 變體[^3]。查閱 `Logs/`{: .filepath} 目錄中的 TSS 報告，修復被覆寫 `:hover`/`:active` 狀態的 UI Toolkit 選擇器（或暫時啟用 *Legacy theme priority*）[^5]。
6. **重配圖形管線、超解析度與光照：** 將 `PlayerSettings.gpuSkinning` 遷至 `PlayerSettings.meshDeformation`；若在 URP 啟用 *Fast Build*（Dynamic Branching），須在最低階目標裝置上重測 GPU 影格耗時；檢查 Addressables 的 *Optimize Mesh Data* 設定以規避 `UUM-167223`；僅在停用 Static Batching、將 `Default Mesh Buffer Target` 設為 `Raw` 並完成 `D3D12` VRAM 壓力測試後再開啟 Surface Cache GI[^5][^4][^28]。
7. **更新 Windows、Android 與 Apple 的封裝腳本：** 在 Windows 端，確認安裝程式/DRM/修補程式已隨封包攜帶 `vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll`（若停用 `copyVCRuntime`，則組態 Steam Common Redistributables），並核查無外掛程式覆寫舊版 DLL[^5]。在 Android 端，確認 Java 外掛程式未存取 `com.unity3d.player` 下的 package-private 類別，移除對 `libmain.so` 的相依性，並升級至 Gradle `9.3.1` / AGP `9.1.1`[^5][^41]。在 Apple 端，升級至 Xcode `26+`，驗證 iOS `16.0+` 最低門檻，若啟用 Swift Xcode Project Type 則同步調整 `MainApp/Info.plist`{: .filepath} 路徑[^44]。
8. **敲定 DevOps CI/CD 組態並切換至 UBA V2 API：** 完成所有 Unity DevOps Build Automation 呼叫從 V1 到 V2 API 的遷移；若公司政策禁止回報診斷資料，建立並提交 *Diagnostic Data Collection = Disabled* 的 Build Profile 並附帶 `-activeBuildProfile` 參數；評估將 Linux 建置節點遷移至搭載 `unity/editor-base` 映像檔的 Ubuntu 24.04/26.04，並在等待 Unity 修復 Accelerator V2 `-batchmode` 問題（`UUM-165903`）期間保留 `Library/DataStore`{: .filepath} 本機快取備援方案[^8][^5][^4]。
9. **執行 Project Auditor 掃描與實機回歸量測：** 使用 Project Auditor 6.7（Rules `2.0.0+`）掃描全專案，提前消化 CoreCLR 與 URP 遷移警告；對比量測單一腳本編譯時間、離開 Play Mode 耗時、Steam Deck 影格率（直接驗證 `UUM-164418`）以及實機記憶體佔用[^3][^52]。
10. **設定發佈門檻（Release Gate）：** 僅當自動化建置通過連續 24 小時穩定性測試且未出現資產匯入器卡死、未發現 Content Directory 場景記憶體洩漏，並且專案相關的阻斷性缺陷（如 `UUM-165903`、`UUM-167223`）已在 `6000.7.2f1+` 上確認修復或擁有穩定規避方案後，才允許將 6.7 分支合併入主生產分支[^4]。

---

## **參考文獻**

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

### 延伸閱讀

- 從 Unity 6.5 遷移至 6.6 報告 (Long Gil Studio) - [https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-zh-tw/](https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-zh-tw/)
