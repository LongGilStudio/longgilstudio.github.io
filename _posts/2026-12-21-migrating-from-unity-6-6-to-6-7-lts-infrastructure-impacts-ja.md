---
title: "Unity 6.6からUnity 6.7 LTSへのプラットフォーム移行とインフラへの影響"
date: 2026-12-21 02:30:00 +0700
categories: [Game Development, Unity]
tags: [unity, unity6, unity67-lts, migration, urp, ecs, netcode, ui-toolkit, iap, devops]
description: "Unity 6.6からUnity 6.7 LTS（6000.7.1f1）へのアップグレードに関する詳細技術分析：コアパッケージ統合、Package Security Policy、URP 17.7、Unified Upscaling、Surface Cache GI、ECS/Netcode 7.x、Windows動的CRT、IAP 5、回帰監査。"
lang: ja
translation_id: unity-6-6-to-6-7-lts-migration-infrastructure-impacts
---

本レポートは2026年12月21日時点の最新情報に基づく詳細技術分析であり、Unity 6.5から6.6（`6000.6.12f1`）への移行ロードマップに続き、Mono基盤における最後の長期サポート（LTS）リリースであるUnity 6.7 LTS（`6000.7.0f1`およびパッチ`6000.7.1f1`）への移行を検証します。

| 指標・マイルストーン | ステータス（2026年12月21日時点） |
| :---- | :---- |
| `6000.7.1f1` | 最新パッチ（2026年12月17日） |
| 2028年12月9日 | 標準サポート終了（Enterpriseは2029年） |
| `6000.6` EOL | 2026年12月9日でセキュリティ更新終了 |
| `7000.0.0b2` | Unity 7.0がPublic Beta入り |

Unity 6.5から6.6への移行がネイティブメモリアロケーター、Dictionaryシリアライズ、マネージドコード分離のボトルネックを整理する中継点だったとすれば、**Unity 6.6（`6000.6.12f1`）からUnity 6.7 LTS（`6000.7`）**へのジャンプは、エコシステム全体がUnity 7.0のCoreCLR時代へ突入する前にUnity 6世代のインフラを総括する最終到達点です[^1][^2]。2026年12月4日に発表され、12月9日にGAビルド`6000.7.0f1`、12月17日に初回パッチ`6000.7.1f1`がリリースされたUnity 6.7 LTSは、Mono仮想マシン上でEditorを動作させる最後のLTSブランチであり、Personal/Proプランでは2028年12月9日まで、Enterprise/Industryプランでは2029年12月9日までセキュリティ修正が提供されます[^3][^4][^2]。

技術面では、6.6から6.7 LTSへのアップグレードは、一連の非推奨警告がハードコンパイルエラーへ昇格するだけにとどまりません（EntitiesのManaged Componentsおよびmulti-playback ECB、40以上の`Unity.Hierarchy` APIの完全削除、Playables Delayの廃止、25以上のレガシーuGUI/TMP API、AndroidのJavaクラス`com.unity3d.player`内部アクセス権のロックなど）[^5][^3]。同時に、WindowsにおけるVisual C++ランタイム（`vcruntime140.dll`）の動的リンク化、`PackageManager.policy`パッケージセキュリティポリシーのデフォルト強制、`com.unity.inputsystem`のバージョン固定コアパッケージ化と引き換えのNetcode for Entitiesのコアからの分離（独立パッケージ**Unity Netcode 7.x**化）、**IAP 5**のデフォルト同梱（未移行のIAP 4プロジェクトではビルドが破損）、URP 17.7における**Unified Upscaling Framework**および**Surface Cache GI**の登場、そしてちょうど2026年12月21日前後に迎えるUnity DevOps Build Automation V1 APIの廃止など、インフラの根幹を揺るがす変化をもたらします[^5][^6][^7][^8]。

しかし、2026年12月21日時点の実地監査データは、初期安定性にまだ厳重な管理を要するリスクが残っていることを示しています。パッチ`6000.7.1f1`はAPI Updaterによるアセンブリ破損（`UUM-164419`）やContent Directoryのシーンメモリリーク（`UUM-161067`）を迅速に修正したものの、6.7ブランチには未修正の重大問題が複数残存しています。具体的には、Accelerator V2がCIの`-batchmode`で動作しない問題（`UUM-165903`）、Optimize Mesh Data有効時にAddressablesがメッシュの頂点データを欠落させる問題（`UUM-167223`）、Content Directoryでクラッシュレポートを出さずにEditorが閉じる問題（`UUM-166252`）、単一スクリプトコンパイル時間の急増やアセットインポーターのハング報告、そして**Unified Upscaling FrameworkのXR非対応**という致命的な回帰（`IN-162564`）です[^4][^9]。したがって、すでに2026年12月9日でサポートが終了した`6000.6.12f1`上で運用しているスタジオに対する戦略的推奨は、**`6000.7.1f1`上で直ちに検証ブランチを立ち上げて破壊的変更をすべて解消しつつ、プロダクション全体の一斉移行は`6000.7.2f1+`（2027年第1四半期）まで待機する**ことです。なお、アップスケーリングに依存するPCVR/XRプロジェクトはUnity 6.3 LTSに留まるべきです[^2][^9]。

## **1. サポートライフサイクル、コアパッケージ統合とパッケージセキュリティポリシー**

2026年12月中旬のわずか2週間のあいだに、Unityの製品ライフサイクルは大きな転換点を迎えました。6.5から6.6への移行レポートが作成された2026年12月13〜15日時点では、Unity 7.0はまだPublic Alpha（`7000.0.0a23`）であり、Unity 6.7 LTSも初回リリース`6000.7.0f1`が出た直後でした。しかし2026年12月21日現在、**Unity 7.0は正式にPublic Beta段階へ突入**し、ビルド`7000.0.0b1`（12月14日）および`7000.0.0b2`（12月17日）が公開されています。2027年初頭の正式リリースを目指し、デスクトップ/Android向けのMono EditorおよびMono Playerを完全に撤廃して純粋なCoreCLR、.NET 10、C# 14で動作する設計です[^10][^11][^1]。同時にUnity 6.6（`6000.6.12f1`）は2026年12月9日にセキュリティサポートを終了しており、6.3 LTSを越えたプロジェクトにとってUnity 6.7 LTSが唯一の長期サポート先となりました[^2]。

![2024年から2030年までのUnity各ブランチのサポートライフサイクルを比較するガントチャート](/assets/img/posts/2026-12-21/unity-6-7-lts-support-lifecycle-gantt-en.png){: .shadow .rounded-10 }
_図1：Unity 6.7 LTSはMonoのサポートライフサイクルを2029年末まで延長する一方、6.6ブランチはセキュリティ更新を終了。2026年12月21日時点のリリース日およびセキュリティサポート期限[^2][^4][^11]。_

### **1.1 コアパッケージ統合（Core Consolidation）とNetcodeの逆方向分離**

Unity 6.7 LTSは、6.6から延期されていたコアパッケージ統合項目を完了させると同時に、マルチプレイヤーネットワーク領域では逆方向となる注目すべきアーキテクチャ変更を実施しました。6.6から6.7へアップグレードする際は、以下の主要パッケージについて`Packages/manifest.json`{: .filepath}の依存関係管理を直ちに更新する必要があります。

| パッケージ / モジュール | Unity 6.7 LTSでの構造変更 | インフラへの影響と対応策 |
| :---- | :---- | :---- |
| `com.unity.inputsystem` | Editorに同梱される**バージョン固定コアパッケージ（Core Package）**へ移行[^3][^12]。 | Editorバージョンとは独立してInput Systemを更新不可（レジストリ/GitHubの`1.20.x`ブランチはUnity 6.6以下向けのバグ修正のみ）。テンプレート作成プロジェクトには標準で含まれるが、空（Empty）プロジェクトではPackage Managerからの手動導入が必要[^12][^13]。 |
| `com.unity.collections` | コアモジュール`ManagedKernelModule`へ統合。UPMパッケージは*typeforwarders*のみに[^3]。 | `UNITY_DOTS_DEBUG`シンボルは**Player内の`Native*`および`Unsafe*`向け追加安全性チェックを制御しなくなる**（Entities内の多くのチェックには引き続き有効）。Managed Code VariantのCheckedまたはDebugバリアントへ切り替える必要あり[^3]。 |
| `com.unity.charactercontroller` | Editorバージョン同期のコアパッケージとして直接組み込み[^3][^14]。 | 外部パッケージとして利用していた場合は`manifest.json`{: .filepath}内の古い手動バージョン指定を削除し、6.7 LTS Editorのライフサイクルに同期させる[^14]。 |
| Netcode for Entities（`com.unity.netcode`） | **コアから逆方向に分離**し、`7.0.0`から独立パッケージへ復帰（`7.2.0`でUnity Netcodeへ改称）[^3][^6]。 | Core Consolidationとは逆の流れとなり、Editorライフサイクルより高速にNetcode更新を受け取れる（現在は`7.2.0`/`7.3.0`が公開済み）が、名前空間や`NetcodeWorld`の破壊的変更への対応が必要[^6][^15]。 |
| 新規パッケージと非推奨化 | `com.unity.external-dependency-manager@2.2.0`、`com.unity.pipeline@1.0.1`、組み込みのLocalization＆Smart Stringsモジュールを追加。`com.unity.analytics`、`com.unity.connect.share`、Oculus XRを非推奨化[^3]。 | `com.unity.analytics`から`com.unity.services.analytics`へ移行。WebGL PublisherをWeb Build Profile内の*Publish to Play*へ置き換え。3D URPテンプレートのデフォルトからVisual Scriptingを外したことでEditor起動が高速化[^3]。 |

### **1.2 Unity Core Standards準拠のパッケージセキュリティ設定（Package Security Settings）**

Unity 6.6が`.unitypackage`ファイルとUPM `.tgz`パッケージへのデジタル署名の許可にとどまっていたのに対し、Unity 6.7 LTSでは`ProjectSettings/PackageManager.policy`{: .filepath}ファイル（初回プロジェクト起動時に自動生成され、バージョン管理システムへのコミットが必須）による**プロジェクト単位のパッケージセキュリティ強制機構**が正式に有効化されます[^5][^16]。システムはすべてのパッケージを「署名の状態（有効・無効・欠如）」「署名組織」「インストール元（Unityレジストリ、スコープ付きレジストリ、Asset Store、ローカルtarball、名前指定）」の3基準で評価します[^17]。

*Edit > Project Settings > Package Manager*における新規プロジェクトおよび6.7へアップグレードしたプロジェクトのデフォルト設定は**"Accept packages from Unity, Asset Store, or my organizations"**であり、有効な署名がない新規パッケージや組織外のソースからの新規導入をすべてブロックします[^16][^17]。6.6からアップグレードした場合、すでに導入済みのパッケージは即時削除されませんがEditor起動時に警告フラグが付き、ブロックはアップグレード後に追加するパッケージのみに適用されます[^17]。これより緩い2つのレベルとして、*Accept all signed packages*（外部組織の署名済みパッケージに"Install Anyway"警告を表示し、未署名パッケージは引き続きブロック）と、*Accept any package*（検証目的のみ推奨）が用意されています[^17]。エンタープライズおよびCIインフラ向けに、Unity 6.7はコマンドライン引数`-packageSecurityPolicy`、Gitソースパッケージに署名するための`upmSign`フラグ、閉域網向け*Closed Network*オプション（`6000.7.1f1`では閉域網で未署名のUPMパッケージをエクスポート可能にする修正も追加）を備え、さらにWindows Editor上のすべてのソース/アナライザーDLLへのデジタル署名を完了してWindows Smart App Controlによるブロックを回避しています（`UUM-162390`、`UUM-163628`）[^3][^4]。

## **2. ランタイムアーキテクチャ、C#コンパイル、シリアライズとProject Auditor**

Unity 6.7 LTSは、進行中の商用プロジェクトの安定性を守るためEditorに**Mono（.NET Standard 2.1 APIサーフェスおよびC# 9）**を維持しつつ、Unity 7.0への移行インフラを深く組み込んでいます[^3][^18]。`6000.7.0f1`ではEditor同梱の.NET SDKを**.NET 10**へアップグレードし（旧`NetCoreRuntime`を削除、Bug Reporterを`.NET 10.0.14`へ更新）、Project Settingsに**MSBuildスクリプトコンパイルパイプライン**オプションを追加、さらにWindows・macOS・Linux向けに**.NET 10.0.15**ランタイム（4件のセキュリティ脆弱性`CVE-2026-50524`、`CVE-2026-50528`、`CVE-2026-57108`、`CVE-2026-62901`を修正済み）上で動作する実験的な**CoreCLR Player**ビルドと、.NET 10 BCL上で動作する実験的iOS IL2CPPオプションを解禁しました[^3]。自動テストにとって小さくとも非常に実用的な改善として、EditorおよびPlayerの両バイナリが`UnityScriptingBackend`（`IL2CPP`、`CoreCLR`、`Mono`）というCシンボルをエクスポートするようになり、CIスクリプトから`nm`や`dumpbin /exports`だけで正確なバックエンドを検証できます[^14]。

コンパイルライフサイクル管理の層では、**Fast Enter Play Mode（Reload Scene Only）**がコマンドライン`-createProject`やスクリプトから作成されたプロジェクト、または`EditorSettings.asset`{: .filepath}が存在しないプロジェクトにもデフォルト適用されるよう拡大されました（6.6からアップグレードしたプロジェクトは既存設定を維持）[^3]。プリプロセッサシンボル`UNITY_64`および`DEVELOPMENT_BUILD`は6.7 LTSでも引き続き非推奨状態に留まり、チームが**Managed Code Variants**（Debug、Checked、Instrumented、Release）への移行を完了する猶予が与えられていますが、**Unity 7.0 Betaでは完全に未定義化**されます（`7000.0.0b1`では同時に`BuildOptions.ForceEnableAssertions`、`ScriptCompilationOptions.DevelopmentBuild`、`ContentBuildFlags.DevelopmentBuild`が完全削除され、`CoreBuildData.developmentBuild`がハードコンパイルエラーへ昇格）[^19][^10]。

### **2.1 Dictionaryシリアライズ制約の緩和とUnity Linkerの強化**

`Dictionary<TKey, TValue>`のネイティブシリアライズシステム（`[SerializeField]`必須かつ辞書フィールド自体への`[SerializeReference]`禁止という基本ルールは維持）は、Unity 6.7 LTSで価値あるアーキテクチャ改善を受けました。**キーおよびstruct型の値内部における`[SerializeReference]`禁止が解除**されたのです[^20][^3]。Unity 6.6ではキーとして使うstructまたはclassにポリモーフィックな`[SerializeReference]`フィールドがあると`UAC1019`/`UAC1020`エラーが発生していましたが、Unity 6.7ではclass/structのキーおよびstructの値に対して、直接的または継承グラフ内にネストされた`[SerializeReference]`を含めることができます[^3]。Dictionaryインスペクターには重複キーにより無視されたエントリ向けの*Select First* / *Select All*ボタンが追加され（`UUM-151199`）、共通シリアライザーでは複数オブジェクトにまたがる`[SerializeReference]`リストの並べ替え時のクラッシュ（`UUM-161455`）、深くネストされたチェーンのスタックオーバーフロー（`UUM-159032`）、そして`6000.7.1f1`でのstruct↔class変更時の`EditorJsonUtility.FromJsonOverwrite`クラッシュが修正されました[^3][^4]。Unity Linker（Code Stripping）側では、`link.xml`{: .filepath}と同じ規約で`link.attributes.xml`{: .filepath}と`link.substitutions.xml`{: .filepath}を自動スキャンする仕組みが追加されています（`UUM-161610`）[^3]。

### **2.2 Project Auditor 6.7：CoreCLRブリッジ、URPウィザードとAPI変更**

Project Auditorはホームページが再設計され、Unity 6.7 LTS公式の移行監査ハブとなりました。Unity 7.0前にMono依存の挙動を重大度別に分類する**Migrate to CoreCLR**ビュー、**Migrate to URP**ウィザード、オンラインのパッケージバージョンデータベース（`UUM-162500`）、Issue ID単位の警告非表示機能、`List`比較におけるstructボックス化（boxing）検出が新たに加わっています[^3][^1]。カスタム監査ルールを作成しているチームは2つの破壊的変更に対応する必要があります。`com.unity.project-auditor-rules`パッケージは最低**2.0.0**へ上げる必要があり（Roslyn手動オン/オフオプションは削除）、enum値`IssueCategory.FirstCustomCategory`は削除されて`IssueCategoryExtensions`内の静的フィールドへ移行しました[^3]。またパッチ`6000.7.1f1`では、`csc.rsp`{: .filepath}で`-warnaserror+`を指定しつつMSBuildを有効化した際にProject Auditorがコンパイラ警告をエラーとして誤報告する問題（`UUM-163174`）を修正し、`VisualEffectAssets`向けメッシュRead/Writeフラグの検査を追加しています（`UUM-161609`）[^4]。

## **3. グラフィックスパイプライン刷新：URP/HDRP 17.7、Unified Upscaling Frameworkとライティング**

URPを軸としたグラフィックスパイプライン統合戦略は、Unity 6.7 LTS（URP/HDRP 17.7）においてUnity 6シリーズ最大の飛躍を遂げました。**Built-in Render Pipeline（BiRP）**は6.5で非推奨化されたものの、Unity 6.7 LTSのライフサイクル全体にわたる保守とバグ修正が引き続き約束されています（完全削除時期はまだ確定しておらずコミュニティのフィードバック次第）。一方、**HDRP 17.7**は安定化モードを維持し、Nintendo Switch 2対応に注力しています[^21][^22]。BiRPからURPへ移行する際のライティング障壁を取り除くため、Unity 6.7では*Project Settings > Graphics > URP > Lighting*にグローバル設定**Light Falloff Mode = Quadratic**を追加し、シーン全体のライティングをやり直さなくてもリアルタイム・ベイク双方でPoint/Spot Lightの減衰特性をBiRPと一致させられるようにしました[^14][^23]。

並行して、6.7アップグレードガイドは次のグラフィックス項目を正式に非推奨または無効化しています。`PlayerSettings.gpuSkinning`は非推奨となり`PlayerSettings.meshDeformation`（`MeshDeformation.CPU`または`MeshDeformation.GPUBatched`）へ置換、**Baked Occlusion Culling**は新規作成プロジェクトで非表示化（アップグレードプロジェクトは既存データを維持）、**Enlighten Realtime GI**は最終サポートバージョンに入り`DynamicGI`・`LightingSettings.realtimeGI`・`UpdateGIMaterials`でコンパイラ警告が発生、**Surface Shaders**は正式に非推奨指定、そして**Static Batching**はSurface Cache GIとの互換性のため新規URP/HDRPプロジェクトでデフォルト無効化されます[^5][^3]。なお、URPのπ正規化修正、シャドウマップ深度の16/32ビット切替、PCSS、Persistent Constant Buffer、Progressive CPU Lightmapperの完全削除といった機能は**Unity 7.0 Beta**のもの（6.7 LTSには含まれない）であり、明確に区別しておく必要があります[^24]。

### **3.1 URP 17.7の機能躍進、Shader GraphとDynamic Branching**

URP 17.7は6つのコア強化によってHDRPとのビジュアル品質差を大幅に縮めています。Gバッファとライティングパスをすべてオンチップメモリ上に保持する**Tile-Only Mode**のDeferredおよびDeferred+（XRを含む）への拡張、Renderer FeatureとVolumeオーバーライドで統合された**Screen Space Reflections（SSR）**、新しいデフォルトAOアルゴリズムとなった**Ground Truth Ambient Occlusion（GTAO）**（設定はVolumeオーバーライドへ移動し、コンピュートシェーダー経路とラスタライズフォールバックを具備）、**AgX Tone Mapping**、HDR > 1のクリップなしにHDRPで調整したライティングをそのままURPへ持ち込める**Fixed Exposure**、そして新規プロジェクト向けシャドウのデフォルト**Slope-Scale Depth Bias**です[^14]。さらにURPは、Camera Culling MaskとRenderer Layer Maskの積集合が空のときにシャドウ/プリパスを自動スキップしてCPU負荷を削減し、Render Graph監査を自動化するUnity CLIコマンド`unity command render_graph`を追加したほか、AndroidおよびWindowsのVulkan向けに**Unity Graphics Kernel（UGK）**の早期実験機能を導入しました[^14][^23]。

シェーダーコンパイル層では、**DXC**が引き続き**Windows + DirectX 12**のみでプロダクション品質となっています（VulkanとMetalは依然実験的であり、DX11 + DX12の両方を有効化するとFXC + DXCの二重コンパイルが発生します）[^25]。ビルドインフラに対して最も顕著な効果をもたらす変更は、URPにおける**Dynamic Branching**の対象拡大（ライトマップ、シャドウ、法線マップを追加）と、Graphics Settings/Build Profiles内のグローバルスイッチ**Fast Build**の組み合わせです。これによりキーワードを動的分岐へ自動変換し、クリーンビルド時間を**30%〜70%**短縮できます（Unity内部のURPプロジェクトではシェーダーバリアント数が約65,000から約20,000へ減少し、ビルド時間が43分から18分へ短縮。ただしわずかなGPUランタイムコストが伴うためターゲットデバイスでの再計測が必要です）[^14][^24]。Shader GraphはShaderLabを手書きしなくてもGraph Inspectorから直接Override Stencil、Override Depth、Write Colorを設定できるようになり、**GPU Resident Drawer（GRD）**の解析環境には、Profiler Renderingモジュール、Frame Debuggerの`GRD Exclusion Cause`プロパティ、Rendering Debuggerの*Batching Type*カラーモード、Rendering Statisticsへの直接統計表示という4層ツールセットが追加されました[^14]。

![Unity 6.7 LTSで公開されたコスト削減率を比較する横棒グラフ](/assets/img/posts/2026-12-21/unity-6-7-lts-build-memory-reductions-en.png){: .shadow .rounded-10 }
_図2：Dynamic Branchingとコア最適化により、Unity 6.7 LTSではビルド時間、容量、メモリコストを28.5%〜70%削減。6.7 LTS向けにUnityが公開した内部計測値のまとめ：URPシェーダーバリアント数（約65,000 → 約20,000）とビルド時間（43分 → 18分）は内部テストプロジェクトより抜粋。UI ToolkitはWindows Editor上のUnity 6.3との比較。Webは複数モバイル端末の平均（LTOなし時フレーム時間+5.25%、LTOあり時+6.19%）[^14][^26][^24]。_

### **3.2 Unified Upscaling Framework（IUpscaler）とXRにおける致命的な制約**

Unity 6.7 LTSで最も期待されていた追加機能の一つが、SRP Coreに配置された**Unified Upscaling Framework**です。これはすべてのアップスケーラーを単一の`IUpscaler`インターフェースと**Upscaler Priority List**の下で標準化します[^27]。パイプラインごとに個別統合コードを書く代わりに、プロジェクトは*Package Manager > Built-in*からアップスケーラーパッケージを導入して優先順位（例：DLSS 4.5 → FSR 3/4 → MetalFX → STP）を並べるだけでよく、実行時にハードウェア対応する最初のものが自動選択されるか、プレイヤーが設定画面から選べるようになります[^27][^21]。なお公式ドキュメント内に軽微な表記揺れがあり、解像度スケール参照表ではDLSS 4 Super Resolutionと記載されている一方、*What's New 6.7*ページや発表ブログではDLSS 4.5と表記されています（Intel XeSSはコミュニティのコメントで言及があるものの、公式サポート表にはまだ掲載されていません）[^21][^14][^27]。

> **PCVR / XRプロジェクトへの重大警告：** Unity 6.7 LTSのUnified Upscaling Frameworkは**XRに非対応**です。XRデバイス上でURP 6.7のアップスケーリングを有効にすると右目がレンダリングされず、Unity QAチームはこのバグ報告を*"by design"*としてクローズしました（後続トラッキングID：`IN-162564`）[^9]。このアーキテクチャ変更により、6.3 URPで安定動作していた内部STPだけでなく、TND UpscalerのようなAsset Store製のサードパーティ製アップスケーラーも動作不能となります[^9]。さらに、新フレームワークは現時点で**Frame Generation非対応**、**ビルド時に未使用アップスケーラーパッケージを自動削除しない**（容量削減には手動アンインストールが必要）、そしてSTPは依然Dynamic Resolutionと非互換です[^27][^21]。
{: .prompt-danger }

### **3.3 Surface Cache GI、Unity Compute Light BakerとDenoiserの現状**

非推奨となったEnlighten Realtime GIを段階的に置き換えるため、URP 6.7 LTSはコンピュートシェーダーを活用したリアルタイム拡散間接光ソリューション**Surface Cache GI**を導入しました（対応環境ではHardware Ray Tracingを自動利用）[^28]。Surface Cache GIを有効化するには4つの必須条件があります。対応するRenderer FeatureとVolumeオーバーライドを追加し、**Static Batchingを無効化**し、Graphics Settingsで`Default Mesh Buffer Target = Raw`を設定することです（これにより各メッシュでCPU Read/Writeを有効にせずともコンピュートシェーダーがGPUバッファを読めます）[^28][^14]。しかし、この技術はVRAMを大量に消費し、アルファクリッピングを無視（葉がソリッドオブジェクトのように光を遮り反射）し、Reflection Probesには映り込まず、さらに初期URP `17.7.0`では無制限なVRAM増加による`D3D12`クラッシュ報告（24 GBのRTX 3090上で72 GBまで膨張）も発生しています[^28][^29]。一方、`6000.7.1f1`ではSurface Cache GIにおいて片面ジオメトリ下に暗い斑点が生じる不具合（`UUM-163517`）が修正されました[^4]。

ベイク済みライティングでは、**Unity Compute Light Baker**は引き続きオプトイン（URP/HDRPのみ）の状態にあり、3つの制約が残っています。コンピュートエミュレーションモードでProgressive GPUより遅いこと、マルチGPU環境で特定のGPUを指定できないこと、インタラクティブプレビューがないことです[^30]。**Progressive CPU Lightmapper**は非推奨ラベルを維持（Unity 7.0で完全削除）し、新しい**Runtime Light Probes API**では手続き生成ワールド向けに実行時コードのみで`LightProbes`を作成・登録できます[^14][^23]。デノイザーに関しては、6.5から引き継がれた一部ドキュメントページに「OptiXは6.7で削除」との記載が残っているものの、`6000.7`の公式APIリファレンスを照合すると、`LightingSettings.DenoiserType.Optix`は**非推奨（obsolete）ステータスで依然存続**しており、Unity 7.0での完全撤廃を予定しつつOpenImage Denoiser（OIDN）への早期移行が推奨されています[^31][^32]。

## **4. ECS/DOTS 6.7、Unity.Hierarchy APIの一掃とUnity Netcode 7.xアーキテクチャ**

DOTS内のマネージドコンポーネントに警告を出すだけにとどまっていた6.5から6.6への移行とは異なり、Unity 6.7 LTSは`com.unity.entities`および`Unity.Hierarchy`における多くのレガシー設計パターンを**完全に断ち切る**節目であり、同時に過去3年間で最大のUnityネットワーキングエコシステム再編が起きたリリースでもあります[^5][^6]。なお、6.7リリース直後にコミュニティとUnityスタッフから重要な訂正が行われました。発表ブログの草案に一度掲載された*"ECS for All — すべてのGameObjectがEntityになった"*というスローガンは、6.7 LTS向けにはまだ準備が整っていないため**撤回**されています[^26][^33]。

### **4.1 Entities 6.7.0：Managed Components、ECB、PostLoadのハードコンパイルエラー**

6.6で非推奨とマークされた**Managed Components**（class型`IComponentData`）の読み書きAPI群は、`com.unity.entities` `6.7.0`で正式に**ハードコンパイルエラー**へ昇格しました[^34]。コンパイラおよびソースジェネレーターは3つのエラーコードでビルドを遮断します。`CS0619`（`EntityManager.GetComponentObject`、`GetSharedComponentManaged`、`Baker.AddComponentObject`、`SystemAPI.ManagedAPI`の呼び出し時）、`CS8377`（`SystemAPI.Query<T>`などunmanagedを要求するジェネリックAPIにマネージド型を渡した時）、`SGJE0025`（`IJobEntity`の`Execute`引数にマネージドコンポーネントが含まれる時）です[^34]。マネージドフィールドを含むstruct型`ISharedComponentData`のみ、暫定的に警告`EA0017`にとどまっています[^34]。`UnityEngine.Object`への参照はすべて`UnityObjectRef<T>`へ、SubSceneエンティティはunmanagedコンポーネント`SubSceneReference`（`SubSceneReference.SubScene.Value`経由で参照）へ、コンパニオンコンポーネント（Light、AudioSourceなど）はメインスレッド上の`EntityManager.GetCompanion<T>`へ移行する必要があります[^5][^34]。

さらに3つのEntities項目がハードコンパイルエラーとなりました。`EntityCommandBuffer`の複数回再生モード（`PlaybackPolicy.MultiPlayback`）は削除（再生ごとに新しいECBを記録する必要あり）、`PostLoadCommandBuffer`は`SceneSystem.LoadParameters`または`RequestSceneLoaded.ImportEntity`上の`ImportEntity`フィールドへ置換、そして`SubScene.HierarchyColor`は削除されました[^5][^34]。また、Entityメモリアライメントの8バイト化に伴いEntitiesシリアライズファイル形式の`CurrentFileFormatVersion`が更新されたため、6.7でプロジェクトを開いた後に**SubSceneキャッシュ全体の再構築**が必須となります[^3]。ツール面の強化では、Scene Viewでの`id=`フィルターと`F`キーによるエンティティフレーミング、Memory Profilerフィルターの`t:`/`w:`/`entities>100`への変更、*Memory Settings*またはCLIを通じたArchetype・Query Allocatorのメモリ予算設定（Worldごとにデフォルト16 MB）が可能になり、あわせてWrite Groups（`[WriteGroup]`、タグコンポーネントと`WithNone<T>()`の組み合わせへ置換）および`UnityEngine.Experimental.AI`名前空間（`NavWorld` + `NavQueryBuffer`を用いる`Unity.AI.Navigation.LowLevel`へ移行）が非推奨化されました[^14][^5]。

### **4.2 40以上のUnity.Hierarchy APIの完全削除と次なるコンパイルエラーの波**

`Unity.Hierarchy`名前空間は予定どおりの2段階ロードマップを実行しました。Unity 6.6でコンパイルエラーになっていた40以上のAPI — `HierarchyWindow.InitializingView`（`BindView`/`UnbindView`へ置換）、`HierarchyViewModel`の`*AllFlags`/`*AnyFlags`メソッド群および`bool recurse`オーバーロード全体、`RegisterNodeTypeHandler`/`UnregisterNodeTypeHandler`、`Hierarchy`を受け取るコンストラクタならびに`HierarchyNodeTypeHandlerBase`の`Dispose`/`ChangesPending`/`IntegrateChanges`、さらには`HierarchyFlattenedNodeChildren`と`HierarchyViewNodesEnumerable` — が**ソースコードから完全に削除**されました（コンパイラによる代替APIの提案も出なくなります）[^5]。同時に、6.6で警告レベルだったAPI群が**ハードコンパイルエラー**へ昇格しています。`HierarchyExtensions.GetEntityId`/`GetEntityIds`/`GetNode`/`GetNodes`（`Hierarchy`クラスの対応メソッドへ移行）、`Hierarchy.GetHashCode(node)`および`GetNodeHashCode`（`GetUIDInfo`/`WriteUIDs`/`ReadUIDs`をオーバーライド）、`HierarchySearchFilter.NumValue`（`string`型の`Value`へ移行）です[^5]。見返りとして、6.7のHierarchyウィンドウには破損Prefab用の赤いアイコン、先頭スクリプトが欠落したGameObject用のグレーアウトアイコン、検索ボックス内のヒット件数表示、そして更新時間予算の上限設定*Update Time Budget*（デフォルト0.5 ms）が追加されています[^14]。

![Unity 6.6、Unity 6.7 LTS、Unity 7.0 Betaの3列にわたるAPI破壊的変更エスカレーションマトリックス](/assets/img/posts/2026-12-21/unity-6-7-lts-breaking-api-escalation-matrix-en.png){: .shadow .rounded-10 }
_図3：破壊的API変更のエスカレーション経路により、6.6の多数の警告がUnity 6.7 LTSでハードコンパイルエラーへ昇格。Unity 6.6、Unity 6.7 LTS、Unity 7.0 Betaを通じた7つの構造的破壊変更グループの重大度比較[^5][^3][^10]。_

### **4.3 ネットワーキングエコシステムの再編：Unity Netcode 7.x（GhostObjects）、NGO 3.xとTransport 7.0**

バージョン番号で混乱を招きやすい大きな構造変化として、`6000.7.0b1`から**Netcode for Entities**は組み込みコアパッケージ群から離れ、バージョン**7.0.0**から始まる独立パッケージモデルへ戻ったのち、`7.2.0`（2026年11月5日。現在は`7.3.0`が公開済み）で正式に**Unity Netcode**へブランド名を変更しました[^6][^15]。`7.0.0`への移行には精査が必要な3つの破壊的変更が伴います。Netcode Worldを扱うすべてのAPIの型が`World`から**`NetcodeWorld`**へ変更（戻り値や`List<World>`の手動修正が必須）、`NetCode` → `Netcode`の大文字・小文字統一と`NetworkTime`/`NetworkTimeSystem`の`Unity.Netcode.NetcodeTime`への移行 — **隠れた落とし穴**として、Entitiesは`UpdateBefore`/`UpdateAfter`がない場合にシステムの完全修飾名をハッシュ化して実行順を決めるため、名前空間の変更によって予測システムの実行順が暗黙のうちに入れ替わる恐れがあります — そしてデフォルトで`AutoConnectPort`が0以外の値を持ち、*Single-World Host Mode*がデフォルトとなりました[^6][^5]。最大の注目点は、`7.2.0`で**GhostObjects**（`GhostBehaviour`、`PredictionUpdate()`、`PredictionPhysicsUpdate()`）が正式リリースされ、6.7 Physicsコアの`Rigidbody`ロールバック改善と相まってクライアントサイド予測とラグ補償がGameObjectワークフローへ直接もたらされたことです[^15]。

**Netcode for GameObjects（NGO）**ブランチでは、`3.0.0`（`6000.7.0b3`からマニフェストに標準同梱。Unity 6.7+のみ対応）が**Netcode for Entities 7.0.0へのハード依存**を設定し、プロジェクト起動時に**`NetcodeConfig`**設定ファイルを自動生成します（NGO 3.0がN4Eを未使用でも直ちにVCSへコミットすべき）。またアセンブリ/名前空間も変更されています（`Unity.Netcode.Editor` → `Unity.Netcode.GameObjects.Editor`、`NetworkTime` → `Unity.Netcode.GameObjects.Timing`）[^35][^5]。NGO `3.2.0`（2026年11月5日）では、同一GameObject上でNGOとUnity Netcodeを並列動作させるハイブリッドセッションモードが正式に解禁されました[^15]。トランスポート層では`com.unity.transport`が`6.7.0`から`7.0.0`へ更新され、`DataStreamReader`/`DataStreamWriter`を`com.unity.collections`へ移管するとともに、`DefaultDriverConstructor`における`INetworkInterface`のunmanaged制約を撤廃しています[^36][^6]。

## **5. UI Toolkit、uGUI/TMP、2Dエコシステム、Animation、Graph Toolkitとオーディオ**

Unity 6.7 LTSのUI領域はUI ToolkitとuGUIの双方が大きく成熟しましたが、UIスタイルやレガシーコードへ直撃する破壊的変更も伴います。

**UI Toolkit**において最も重要な破壊的変更は**Theme Priority**ルールです。Theme Style Sheet（`.tss`）およびそこからインポートされたUSS内のすべてのセレクターは、**CSS詳細度（specificity）にかかわらず常にUnity組み込みスタイルを上書きする**ようになりました[^5]。例えば、TSSでボタンの色を指定するルールは、明示的に`:hover`を定義しない限りデフォルトの`:hover`状態まで上書きしてしまいます。プロジェクトを開くとConsoleに影響を受けるセレクターの一覧が出力され、詳細レポートが`Logs/`{: .filepath}フォルダに保存されます（修正中の暫定措置として*Project Settings > UI Toolkit*で*Legacy theme priority*を一時的に有効化可能）[^5]。機能強化面では、UI Toolkit 6.7が以下を正式にプロダクション対応させました。Scene/Hierarchyでの直接UIオーサリング、`VisualElement`向けキーフレームアニメーション（Animator/Timeline経由でGameObjectとAnimation Clipを共有）、すべてのランタイムパネルでデフォルト化された**Advanced Text Generator（ATG）**（完全なUnicode、RTL/BiDi、ZWJ絵文字に対応し、テキスト生成CPU負荷を10%〜40%高速化）、モダンCSSプロパティ（`linear-gradient()`、`radial-gradient()`、`gap`、`z-index`、`box-shadow`）、Addressables不要の組み込み**Localization＆Smart Strings**、**Font Subsetting**、`PanelRenderer.trackScreenSpacePosition`、そして`com.unity.ui.figma`パッケージです[^14][^37]。Unity 6.3と比較して、UI Toolkit 6.7はUSS処理速度が**1.5×〜2×**高速化し、managed/nativeメモリを最大**31%**削減、要素生成速度を**1.18×〜2.3×**向上させており（Samsung Galaxy A14 IL2CPPでの計測）、さらにOpenGL ES / WebGL 2.0でvertex uniform上限を超えた際にUIが表示されなくなる不具合も修正しています[^14]。

**uGUIおよびTextMesh Pro**では、`6000.7.0f1`が長年にわたり非推奨となっていた25以上のレガシーAPIを削除しました。対象は`TouchInputModule`、`StandaloneInputModule.inputMode`、`TMP_Text.enableWordWrapping`、`TMP_Text.enableKerning`、`TMP_FontAsset.fontInfo`、`Graphic.OnPopulateMesh(Mesh)`、`BaseMeshEffect.ModifyMesh(Mesh)`、`Selectable.allSelectables`などで、さらに`TMP_FontUtilities`、`KerningPairKey`、`EventSystem.SetUITookitEventSystemOverride`をハードコンパイルエラーへ昇格させました[^3]。`CanvasScaler`のデフォルト基準解像度も800×600から1920×1080へ変更されています[^3]。その一方でuGUIには極めて実用的な新機能が加わりました。ノッチや画面欠けを自動回避する**Safe Area**コンポーネント、透明なImageのようにドローコールを消費せずクリック領域を作れる**Raycast Receiver**、`ContentSizeFitter`のClampedモードに伴うMax Width/Max Height、TMPでの実験的ATG対応（*dynamic font assets*のみで動作する点に注意）、GCアロケーションを生まない`TMP.SetText(ReadOnlySpan<char>)`、そして内容が変わらないWorld Space Canvasを移動してもバッチを再構築しない最適化です[^14][^38]。

残りの補助サブシステムでは、エンジニアリングチームは次の5つの破壊的変更および強化ポイントを管理する必要があります。

- **Animation（Playables Delay）：** 2019.1から非推奨だったPlayables遅延API一式（`PlayableExtensions.SetDelay`、`GetDelay`、`IsDelayed`、`PlayableBehaviour.OnBehaviourDelay`、`FrameData.effectiveParentDelay`、`PlayState.Delayed`）が**ハードコンパイルエラーを発生させる**ようになりました。速度や遅延を自ら制御する親`PlayableBehaviour`へ置き換える必要があります[^5]。
- **オーディオ（Scriptable Audio＆レガシーAPI）：** `ProcessorInstance.CreationParameters`を`GeneratorInstance.CreationParameters` / `RootOutputInstance.CreationParameters`へ非推奨化しました。再コンパイルされるソースコードには警告が出るだけですが、**コンパイル済み`.dll`ファイル（Asset Store製品を含む）は6.7で再コンパイルしない限り実行時に`MissingMethodException`をスローします**[^5]。同時に、`AudioClip.isReadyToPlay`、新配列を返す`AudioSource.GetOutputData(int, int)`、`AudioSettings.SetDSPBufferSize`、`roomRolloffFactor`などの旧オーディオAPIがハードコンパイルエラーへ昇格しました[^5]。強化面では、メインスレッド外でデバイス接続を非同期処理する**Enhanced Audio Foundation（EAF）**、ネイティブ**7.1.4**サラウンド出力、Android上のVideoPlayerでの**Dolby Atmos（E-AC3-JOC）**デコード、1〜3次の組み込み**Unity Quad+ Ambisonic Decoder**が登場しています[^14]。
- **2D＆Physics：** URP 2Dは`Core2D.hlsl`から`SetUpSpriteInstanceProperties()`を削除する一方、`Light2D` Shader Graphと`Shadow2D` Shader Graphを追加しました。`com.unity.2d.physics`パッケージにはPhysics 2D（Core）コンポーネント群（`Physics Pose`、`Physics Area`、`Physics Constraint`）と専用Profilerモジュールが追加され、**Entity Tiles**は実験段階を卒業、3D `BoxCollider`には*Fit to Self / Fit to Children*ボタンが付きました[^3][^14]。
- **Graph Toolkit：** グラフ種別として**State Machines**、*Set Variable*ノード、ポリモーフィックポート（`WithDataTypes`）、`NodeView<T>`/`StateView<T>`によるノード外観カスタマイズが追加されましたが、`DataTypeStyleMapper.Register(Type, null, Color)`の暗黙の挙動が変更されています（デフォルト維持ではなくアイコン非表示へ。アイコンを残すには`Register(Type, Color)`オーバーロードを使用）[^14]。
- **Content Directories＆Prefabs：** Content Directoriesはアセット単位で独立処理する**シングルパス（single-pass）ビルド**へ移行し、AddressablesレポートをBuild Analysisウィンドウに統合、インクリメンタルビルド用の`AssetPostprocessor.OnProcessScene(Scene, SceneImportContext)`を追加しました。あわせてUnity 3.3以前のPrefabフォーマットに対して非推奨警告が出るようになっています（Unity 7.0でアップグレード経路が削除）[^14][^5]。

## **6. マルチプラットフォームインフラ：Windows動的CRT、Android、Apple Swift、XR、Web、Linux**

ビルドターゲット層において、Unity 6.7 LTSはOSの最下層バイナリに踏み込む変更を行っています。WindowsでのCランタイムライブラリのリンク方式、AndroidでのJavaクラスのスコープ制限、AppleにおけるSwiftプロジェクトの標準化、LinuxビルドサーバーのサポートOS刷新がその代表例です。

### **6.1 Windows：Visual C++ランタイム動的リンク（/MD）とSteam Build Profile**

Unity 6.7 LTSの中核的なバイナリ変更として、Windows DesktopおよびWindows Dedicated Serverビルドのすべてのネイティブバイナリ（`UnityPlayer.dll`、メイン実行ファイル、`UnityCrashHandler64.exe`、`mono-2.0-bdwgc.dll`、`GameAssembly.dll`）が静的リンク（`/MT`）から**Microsoft Visual C++ランタイムの動的リンク（`/MD`）**へ移行しました[^5][^39]。デフォルトでは、**Copy Visual C++ runtime libraries**オプション（`PlayerSettings.Windows.copyVCRuntime`、デフォルト有効）により、`UnityPlayer.dll`の横に`vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll`の3ファイルが自動コピーされます（Windows 10以降は標準搭載のため`ucrtbase.dll`のコピーは不要）[^5]。

ビルドフォルダごと配布する限りゲームは問題なく動作します。しかし、固定ファイルリストだけを抽出する**カスタムインストーラー、ファイルフィルタリングを伴うパッケージングスクリプト、パッチャー、またはDRMラッパー**はすべてこれら3つの新DLLを含めるよう更新が必須です。VC++ Redistributable未導入のユーザー環境で欠落していると、コードが1行も実行される前に`VCRUNTIME140.dll was not found`エラーで即座にクラッシュします[^5]。`copyVCRuntime`の無効化はSteamworks Common RedistributablesのようにVC++ Redistributableを自動導入する配信チャネル限定とすべきであり、Windowsは常にアプリケーションフォルダ内のDLLを優先ロードするため、サードパーティ製C++プラグインが古い`vcruntime140.dll`をルートディレクトリへ上書きコピーしないよう厳重に注意してください[^5]。あわせてUnity 6.7ではPlatform Browserに独立した**Steam**構成（Windows/macOS/Linuxベース）を追加し、新規Windows Standaloneプロジェクトで**DirectStorage**をデフォルト有効化（最大性能を発揮するのはWindows 11のみでGPU解凍は非使用）していますが、引き続き**Windows on ArmではVulkan非対応**である点に注意が必要です[^14][^3][^40]。

### **6.2 Android：内部Javaクラスのロック、libmain.so削除、Gradle 9.3.1 / AGP 9.1.1更新**

Androidプラットフォームでは、Unity 6.7 LTSがネイティブプラグインとモバイルコードに直撃する3つの破壊的変更を実施しました。（1）`com.unity3d.player`パッケージ内の一連の内部クラス・インターフェース（`NativeLoader`、`UnityPermissions`、`Camera2Wrapper`、`GoogleARCoreApi`、`AudioVolumeHandler`、`NetworkConnectivity`、`UnityPlayer.setMainSurfaceViewAspectRatio`など）のアクセス修飾子を**`public`からpackage-privateへロック**し、内部クラスへ直接フックしていたJava/Kotlinプラグインのコンパイルを遮断（`public`のまま残るのは`UnityPlayer`とサブクラスのみ）[^5]。（2）**`libmain.so`ライブラリの削除**（Java層が直接`libunity.so`と`libil2cpp.so`をロード）[^3]。（3）`TouchScreenKeyboard.Android.consumesOutsideTouches`、`closeKeyboardOnOutsideTap`および旧組み込みARCore API（`ARCoreEnabled`、`ARCoreUpdate` — Google ARCore XR Plug-inへ移行。Unity 7.0 Betaで完全削除）のハードコンパイルエラー化です[^5][^10]。さらに、RenderGraphが`UvOrigin`を介してY-flipを自動処理し、blit helperのデフォルトデスティネーションスライスインデックスを`0`から`-1`へ変更したため、Android向けの手動Y軸反転コードは表示の上下反転を防ぐため必ず検証が必要です[^39]。

| ツールチェーン要素 | Unity 6.6（`6000.6.12f1`） | Unity 6.7 LTS（`6000.7.1f1`） | 展開および互換性メモ |
| :---- | :---- | :---- | :---- |
| Gradle / Android Gradle Plugin | `9.1.0` / `9.0.0` | **`9.3.1` / `9.1.1`**[^41] | Target API Levelから分離された独立設定Compile API Level（`compileSdkVersion`、マイナー版`36.1`対応）を追加[^14]。 |
| Android NDK / OpenJDK / Build Tools | `r27c` / JDK 17 / `36.0.0` | `r27c` / JDK 17 / `36.0.0`[^42] | CLI Tools `21.0`、Platform Tools `37.0.1`、CMake `3.22.1`。HubはデフォルトでAndroid SDK 16（API 36）を導入。最小要件API 26、OpenGL ES 3.1+、16 KBページサイズ警告を維持[^42][^43]。 |
| Apple iOS / iPadOS / tvOS & Xcode | OS 15+ / Xcode 16+ | **OS 16.0+ / Xcode 26+**[^40] | 6.7で開いたプロジェクトは最小OSを`16.0`へ自動引き上げ。旧GameCenterを削除し`iPhoneInput`を非推奨化。**Swift Xcode Project Type**がプロダクション対応[^5][^44]。 |
| Desktop Linux Editor & CI | Ubuntu 22.04 / 24.04 | **Ubuntu 24.04 / 26.04**[^40] | EditorでのUbuntu 22.04サポートを終了（6.6のUbuntu 26.04における`libxml2.so.2`/ICU ABI問題を完全解消）。公式Dockerイメージ`unity/editor-base`を提供開始[^14]。 |

### **6.3 Apple Swift Xcode、XR（OculusXR＆Android XR）、WebとLinux Docker**

**Appleエコシステム**では、2026年12月10日にUnityが**Swift Xcode Project Type**（iOS/iPadOS/tvOS向け）を実験段階から**プロダクション対応**へ正式に引き上げ、同時に最小OSを15から**16.0**へ、必須環境を**Xcode 26+**へ更新しました（Intel Mac `x86_64`は引き続き非推奨、Swift版*Unity as a Library*はUnity 7.xへ延期）[^44][^40]。Swift移行時は`Info.plist`{: .filepath}およびtvOSのstoryboardファイルが**`MainApp`**{: .filepath}フォルダへ移動するため、Xcodeポストプロセススクリプト（`PostProcessBuild`）のパス更新が必要です。FirebaseやLevelPlayなどの主要SDKはすでにこの新形式に対応しています[^44]。なおドキュメント上の小さな注意点として、6.7のシステム要件表のvisionOS 2欄にはまだ誤ってXcode 16 Beta 6と記載されています（iOS/tvOSのXcode 26+要件と同期更新されていない可能性が高い）[^40]。

**XRプラットフォーム**では、2026年6月の計画発表（6.7アップグレード時に`com.unity.xr.oculus`を自動完全削除すると表明）と、2026年12月9日公開の実際のアップグレードガイド（パッケージは非推奨かつEditor上で*「プロダクション非サポート」*と通知）の間に差異がある点を記録しておく必要があります[^39][^5]。いずれにせよ**Unity OpenXR: Meta**（`com.unity.xr.meta-openxr` 2.1+）への移行は必須です[^45]。Unity 6.7は**Android XR**（Samsung Galaxy XR、API 34+、Vulkan 1.1推奨）、Meta Quest向け**Temporal Pixel Synthesis（TPS）**、Quad views最適化、およびOpenXR `1.19.0+`使用時のポストプロセスでのfoveationスキップ（MSAA無効時のみ有効）に対応しました[^40][^14][^46]。

**Webプラットフォーム**では、*WebGPU Device Filter Asset*がブラウザエンジン別にデフォルトでプリロードされ — **Chromium 146+、Firefox 152+、Safari 26+**（それ未満のブラウザは自動的にWebGL 2へフォールバック） — あわせてコードサイズを平均**28.5%**削減する**Maximum Size Reduction**圧縮モード（トレードオフとしてフレーム時間がLTOなしで+5.25%、LTOありで+6.19%）、**WebAssembly64向けBurst（最大16 GBヒープ）**が追加され、Progressive Asset Loadingも維持されています（*Name Files as Hashes*および*Decompression Fallback*とは非互換）[^14][^47]。最後に**Linuxおよび組み込みシステム**では、EditorのUbuntu 24.04 / 26.04移行とDocker Hub上の公式イメージ**`unity/editor-base`**の提供により、Unity 6.6のUbuntu 26.04環境で必要だった手動の`patchelf`パッチが完全に不要となりました。QNXではRTOS 7.1向けにNetwork Stack選択オプション（`io-pkt`/`io-sock`）が追加されています[^14]。

## **7. 商用SDKエコシステム（IAP 5、EDM 2.2）とDevOps CI/CD**

Unity 6.7 LTSへの移行時期は、収益化SDK層および自動ビルドパイプラインにおける3つの重要なインフラ破壊点と重なっており、DevOps部門はゲームプログラミングチームと並行して対応を進める必要があります。

第一に、**Unity 6.7 LTSは標準マニフェストにUnity IAP 5をデフォルト同梱しています**[^7]。Unity IAP 4は2026年6月にサポートを終了しているため、**IAP 4を利用中のプロジェクトがコードを移行しないままUnity 6.7 LTSへ直接アップグレードすると、ビルド時点で即座に失敗します**[^7]。IAP 5.4+（2026年12月3日時点の最新版は`5.6.2`）への移行は、Apple App Storeでの**StoreKit 2**移行要件（レシート形式の変更がバックエンド検証サーバーに影響）への対応と、2027年8月予定の**Google Play Billing Library 9**期限（`GooglePlayProrationMode` → `GooglePlayReplacementMode`などのAPI改称）への備えを同時に満たします[^7][^48]。特に注意すべき点として、IAP 5+ではAmazon Appstoreが*custom store*フローへ移行し、**Windows Store / UWPサポートが終了**しています[^7]。

第二に、Googleが2026年9月26日にEDM4Uを正式に非推奨化し、10月26日にリポジトリを凍結したことを受け、Unity 6.7 LTSは公式パッケージ**External Dependency Manager（`com.unity.external-dependency-manager@2.2.0`、2026年9月公開の`2.1.0`の後継）**をUPMエコシステムに組み込みました。既存のXMLファイル互換性を保ちつつGradle、CocoaPods、Swift Package Managerをサポートします（Pre-Gradle解決、ABI Strippingを削除し、`VersionHandler`を非推奨化）[^49][^3]。

第三に、**DevOpsおよびCI/CD自動化**に関して、インフラエンジニアは次の4点へ直ちに対処しなければなりません。

1. **Unity DevOps Build Automation V1 APIの削除期限（2026年12月21日前後）：** まさに現時点をもってV1 APIエンドポイントは完全に撤去され、HTTP `410 Gone`または`404 Not Found`を返します[^8]。CIスクリプトはV2 API（`/api/v1/projects`の代わりに`GET /orgs/{orgid}/projects`、プロジェクト単位のビルドターゲット取得、プロジェクト作成やWebhook管理はUnity Dashboard上で直接実施）へ移行する必要があります[^8]。同時にクラウドビルドマシンのインフラはWindows 11 `24H2`（`22H2`はコンソール向けのみ）、macOS Sequoia、Xcode 16.2–16.4 / Xcode `26.x`のみが維持されます[^8]。
2. **Diagnostic Data Collectionが自動再有効化される罠：** Unity 6.7は診断データ収集の設定場所を*Project Settings > Services > Diagnostics*から個別の**Build Profile**へ移動しました[^5]。アップグレード時、プロジェクトデフォルトを参照していたすべてのBuild Profileは**以前にプロジェクト側で無効化していてもEnabledへリセットされます**（ただしプロジェクトがUnity Cloudと未連携ならUnityはデータを収集しません）[^5]。CI上で完全に無効化するには、`Disabled`フラグ付きのBuild Profileファイルを作成・コミットし、ビルド時に`-activeBuildProfile`を渡す必要があります[^5]。
3. **CIキャッシュとAccelerator V2の制約：** ディレクトリ構造`Library/DataStore`{: .filepath}および`Library/BuildHistory`{: .filepath}は6.6から維持されています（Build Profile内で出力先フォルダを固定できる*Build Destination*オプションと、`6000.7.1f1`でのCLIフラグ`-skipSceneTemplateDialog`が追加）[^50][^14][^4]。しかし既知の不具合**`UUM-165903`**により、**Accelerator V2はUnity Hub経由でプロジェクトを開いたときのみ動作し、`-batchmode`では一切動作しません**。これは自動ビルドファームにとって大きな障壁です[^4]。
4. **パッケージセキュリティポリシーのコミット：** 6.7上でビルドパイプラインを起動する前に、`ProjectSettings/PackageManager.policy`{: .filepath}を必ずリポジトリへコミットし、すべての社内パッケージの署名ステータスを検証しておく必要があります[^5]。

## **8. 初期回帰監査（6000.7.0f1–6000.7.1f1）とサードパーティ互換性**

LTSラベルを冠していても、Unityのリリース履歴は初期パッチ（`.0f1`〜`.1f1`）ほど安定性のノイズが大きいことを示しています。2026年12月21日時点で`6000.7`ブランチはGAからまだ12日しか経過しておらず、パッチは**`6000.7.1f1`**（12月17日）の1本のみであり、次の**`6000.7.2f1`**はUnity Issue Tracker上で修正ターゲットとして現れ始めたばかりで未リリースです[^4][^51]。

![6000.7.0f1、6000.7.1f1、6000.7.2f1+にわたる修正済み・未修正バグの状態図](/assets/img/posts/2026-12-21/unity-6-7-lts-patch-regression-audit-en.png){: .shadow .rounded-10 }
_図4：パッチ`6000.7.1f1`はアセンブリ破損を解消したものの、`6000.7.2f1+`を待つべき5つのプロダクションリスクが残存。2026年12月21日時点のUnity 6.7 LTSパッチ監査ステータスまとめ。注：`UUM-164418`（Steam Deckで1 FPS未満）は`6000.7.1f1`のKnown Issues一覧から外れたがFixes欄には載っておらず`7000.0.0b2`では依然未解決のため、Steam Deck向けリリース前に独自検証が必要[^3][^4][^52][^51]。_

### **8.1 公式既知の問題とコミュニティからの回帰報告**

`6000.7.1f1`のリリースノートでUnityが公式に認めている不具合（MPPM Virtual PlayersでBurstが無効化される`UUM-163863`、macOSでウィンドウの拡大/縮小時にMetalメモリリークが発生する`UUM-164727`、CoreCLR下でカスタムアニメーションカーブが失われる`UUM-164737`など）[^4]に加え、Unity DiscussionsやRedditの技術コミュニティでは2026年12月後半に次の4つの注目すべきEditor運用パフォーマンス回帰が報告されています。

- **単一スクリプトコンパイル時間の急増：** 開発者FcsVorfeedは、スクリプト1ファイル保存時のコンパイル時間が**`6000.6.12f1`の10秒から`6000.7.0f1`では最低24秒（+140%）へ悪化**したと報告しました。Unityスタッフ（`jivalenzuela`）はこれが想定挙動ではないと認め、調査用のバグレポート提出を求めています[^53]。
- **アセットインポーターのハング、Library破損とEditor RAM膨張：** 多くの開発者が、`Ctrl+S`やPlay Mode終了時にEditorが完全にフリーズして`Library/`{: .filepath}フォルダが破損し、1〜2時間の再インポートを強いられる事態を報告しています。r/Unity3Dのb4ntoはPlay Mode終了に1〜2分かかるため6.6へダウングレードし、自動有効化される**Deep Scene and Prefab Indexing**がRAM使用量を倍増させていたことを発見しました（無効化すると終了時間は約40秒に短縮）。またOCASMは6.3比でEditor RAMが約2 GB増え、`standby import worker count = 0`が設定できなくなったと報告しています[^53][^33]。
- **Project AuditorとUnity Cloud連携プロンプト：** 一部のアップグレードチームからは、ローカルプロジェクト更新時にUnity Cloud接続プロンプトが表示されることや、監査実行中にハングするとの不満が上がっています（ただしPlayer7からの反証では、ハング原因の一部はVoxelPlay `< v4`のような古いサードパーティ製アセットにあり、`v4`で修正済みと指摘）[^26][^53]。
- **6.3から6.7へ直接ジャンプするユーザーへの警告：** 新規公開された`UUM-168088`により、`6000.3`向けに書かれた`ILayoutElement`および`LayoutGroup`継承カスタムスクリプトが`6000.6+`でコンパイルエラーになります。また`UUM-167274`ではAPI Compatibility Levelを`.NET Framework`に設定しているプロジェクトで`CS0433`（`ApplicationSettingsBase`重複）が発生します[^4]。

### **8.2 6000.7におけるサードパーティエコシステム互換性**

| パッケージ / ミドルウェア | Unity 6.7 LTSでの確認済み状態 | 回帰、落とし穴と対処法 |
| :---- | :---- | :---- |
| **FMOD for Unity** | **`2.03.16`**（2026年12月10日）が6.6＆6.7を公式サポート[^54]。 | Play終了時クラッシュ：`RuntimeManager.HandlePlayModeStateChange`が`OnApplicationQuit`実行前の`ExitingPlayMode`時点で`Destroy()`を呼び出すため、`fmodstudioL.dll`内でメモリアクセス違反が発生（特にPhoton Voice併用時）。現在はインスタンスに`[AutoStaticsCleanup]`が付与されているため、暫定対処は`ExitingPlayMode`条件を削除し、`[NoAutoStaticsCleanup]`へ変更すること[^54]。 |
| **Odin Inspector** | 最新パッチが`6000.7`をサポート[^55]。 | `6000.7`および`7000.0`で発生していたログエラー`"UnityEngine.EntityId is 0 in this version of Unity"`を修正済み[^55]。 |
| **Addressables** | 6.7のBuild Analysisへレポート統合[^14]。 | `UUM-167223`：`6000.7.1f1`で**Optimize Mesh Data**有効時にマテリアルが必要とする頂点データを誤削除。メッシュ表示異常が出た場合はこのフラグを一時的に無効化する必要あり[^4]。 |
| **XR Interaction Toolkit / TND Upscaler** | XRI **`3.7.0`**が6.7向けに公開。TND Upscalerは**XR上で動作不能**[^56][^9]。 | PCVR/OpenXRプロジェクトはXRIを`3.7.0`へ更新しても、Unified Upscaling FrameworkのXR非対応問題（`IN-162564`）の影響を直接受ける[^9]。 |
| **Cinemachine / Behavior / Wwise** | Cinemachine 3（コアパッケージ）、Behavior **`1.0.17`**（保守）、**Wwiseは6.7向け公式発表未確認**[^57][^58]。 | CinemachineはTimelineプレビュー時のGame Viewちらつきを修正（`UUM-163014`）[^3]。Wwise採用チームは2026年12月21日時点でAudiokinetic公式サイトに公開確認がないため、移行計画前にWwise Launcherで直接確認すること。 |

## **9. アーキテクチャ意思決定フレームワークと実践10ステップ移行手順**

2026年12月末時点におけるUnity 6.7 LTSへのアップグレード時期の判断は、6.6ブランチのセキュリティサポート終了圧力と、`6000.7.x`パッチ系列の未成熟さとのバランスを取る必要があります。下表は、代表的な5つのプロジェクト群に対する行動戦略を明確に区分したものです。

| プロジェクト状況 | 推奨アクション（2026年12月21日時点） | 技術的根拠と判断転換条件 |
| :---- | :---- | :---- |
| **Unity 6.6（`6000.6.12f1`）で稼働中** | **短期リリースは`6000.6.12f1`を維持。直ちに`6000.7.1f1`でパイロットブランチを開設し、プロダクション移行は`6000.7.2f1+`で確定。** | 6.6は2026年12月9日でEOLのため離脱が必須だが、チーム全体を6.7へ移す前に2027年初頭にかけて`UUM-165903`、`UUM-167223`、`UUM-166252`およびFMOD `2.03.16`の安定化を待つのが賢明[^2][^4]。 |
| **アップスケーリング必須のPCVR / OpenXRプロジェクト** | **6.7 LTS移行を延期し、Unity 6.3 LTS（`6000.3.31f1`）に留まる。** | Unified Upscaling FrameworkのXR非対応（`IN-162564`）により右目描画が破綻し、STPとTND Upscalerの双方が動作不能。6.3 LTSは標準サポートを2027年12月4日まで（Enterpriseは2028年12月まで）維持[^9][^2]。 |
| **6.3 LTS上で安定稼働中のLive-Opsタイトル** | **2027年第1四半期まで6.3 LTSを維持し、`6000.7.3f1+`以降で再評価。** | 2027年内にEOL圧力はない。URPのSSR/GTAO、Surface Cache GI、または`BatchDrawCommandIndirect`のCPU性能（`6000.3.19f1`比で`6000.7.0f1`のCPU時間が35〜45%短縮とコミュニティが計測）が緊急に必要でない限り早期移行は不要[^59]。 |
| **2027年以降にリリース予定の新規プロジェクト** | **`6000.7.1f1`上で直接開始（`6000.7.x`パッチを継続適用）。** | 2028年末/2029年末までのフルLTS期間、最新のURP 17.7設計、組み込みLocalization、シングルパスContent Directories、およびUnity 7.0への最もクリーンな架け橋を享受可能[^1]。 |
| **Unity 7.0（CoreCLR / C# 14）への事前準備** | **6.7 LTS上でProject Auditor *Migrate to CoreCLR*とExperimental CoreCLR Playerを回す専用CIブランチを構築。** | 6.7のCoreCLRで商用リリースしてはならない（アニメーションカーブ欠落の`UUM-164737`が残存）。7.0 GA前にDomain Reload、BiRP、`UNITY_64`/`DEVELOPMENT_BUILD`をクリーンアップするために6.7 LTSを活用[^4]。 |

### **9.1 Unity 6000.6.12f1から6000.7.1f1+への実践10ステップ移行手順**

1. **6.7 Editorを開く前に商用SDKとパッケージ依存関係を事前監査する：** Unity IAP 4を使用している場合、ビルド即時破損を防ぐため6.7移行前に**IAP 5.4+（または`5.6.2`）への移行完了が必須**です[^7]。同時に`com.unity.inputsystem`および`com.unity.charactercontroller`の個別バージョン指定を整理し、Google EDM4Uから`com.unity.external-dependency-manager@2.2.0`への置換計画を立て、FMODバージョンを確認します（`2.03.16`の場合は`ExitingPlayMode`条件削除＋`[NoAutoStaticsCleanup]`のパッチを準備）[^3][^54]。
2. **移行ブランチを`6000.7.1f1`で開き、2つの新しいインフラファイルを即座にコミットする：** アセンブリ破損`UUM-164419`を避けるため`6000.7.1f1`をスキップしないこと[^4]。初回起動後、直ちに`ProjectSettings/PackageManager.policy`{: .filepath}と`NetcodeConfig`（NGO 3.x使用時）を確認・コミットし、Editor RAMの異常増加が見られた場合は*Deep Scene and Prefab Indexing*を無効化します[^5][^33]。
3. **Entities、Hierarchy、Animation、uGUI、Audioのハードコンパイルエラーを一掃する：** すべてのManaged Componentsをstruct＋`UnityObjectRef`/`GetCompanion`へ変換し、`SubScene`を`SubSceneReference`へ置換、ECB `MultiPlayback`を廃止、`PostLoadCommandBuffer`を`RequestSceneLoaded.ImportEntity`へ置換します。削除された`HierarchyExtensions`や`Unity.Hierarchy` APIを更新し、Playables Delayを親`PlayableBehaviour`へ置き換え、25以上のレガシーuGUI/TMP・Audio APIを整理するとともに、**`MissingMethodException`防止のためScriptable Audio Pipelineを使用するすべてのオーディオDLLを再コンパイル**します[^5][^3]。
4. **Unity Netcode 7.xへ移行しシステム実行順序を検証する：** `World`型を`NetcodeWorld`へ修正し、Script Updaterで`NetCode` → `Netcode`を実行したうえで、システム名ハッシュ変化による順序ズレを防ぐため`UpdateBefore`/`UpdateAfter`未指定の予測システムを精査します[^6]。
5. **Collectionsメモリ安全性とUI Toolkit Theme Priorityを監査する：** `Native*`/`Unsafe*`コレクション向けに`UNITY_DOTS_DEBUG`に依存していたQA/Development構成を見直し、Managed Code VariantsのChecked/Debugバリアントへ移行します[^3]。`Logs/`{: .filepath}フォルダ内のTSSレポートを読み、`:hover`/`:active`状態が上書きされているUI Toolkitセレクターを修正します（暫定的に*Legacy theme priority*を有効化することも可能）[^5]。
6. **グラフィックスパス、アップスケーリング、ライティングを再設定する：** `PlayerSettings.gpuSkinning`を`PlayerSettings.meshDeformation`へ切り替えます。URPで*Fast Build*（Dynamic Branching）を使う場合は最弱ターゲット端末でGPUフレーム時間を再計測し、`UUM-167223`回避のためAddressablesの*Optimize Mesh Data*設定を再確認します。Surface Cache GIはStatic Batchingを無効化し、`Default Mesh Buffer Target = Raw`を設定して`D3D12`のVRAM圧力を検証したうえで有効化してください[^5][^4][^28]。
7. **Windows、Android、Appleのパッケージングスクリプトを更新する：** Windowsではインストーラー/DRM/パッチャーが`vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll`を同梱していること（または`copyVCRuntime`無効時にSteam Common Redistributablesを構成済みであること）、および古いDLLを上書きするプラグインがないことを確認します[^5]。AndroidではJavaプラグインが`com.unity3d.player`のpackage-privateクラスへアクセスしていないことを確認し、`libmain.so`依存を撤去してGradle `9.3.1` / AGP `9.1.1`へ更新します[^5][^41]。AppleではXcode `26+`へ更新し、iOS `16.0+`要件およびSwift Xcode Project Type有効時の`MainApp/Info.plist`{: .filepath}パスを確認します[^44]。
8. **DevOps CI/CD構成を確定しUBA V2 APIへ移行する：** Unity DevOps Build AutomationのすべてのAPI呼び出しをV1からV2へ移行完了させます。社内ポリシーで診断データ送信を禁止している場合は*Diagnostic Data Collection = Disabled*のBuild Profileを作成・コミットして`-activeBuildProfile`で指定し、LinuxビルドノードのUbuntu 24.04/26.04＋`unity/editor-base`イメージ移行を評価するとともに、UnityがAccelerator V2の`-batchmode`問題（`UUM-165903`）を修正するまでは`Library/DataStore`{: .filepath}向けローカルキャッシュをバックアップ策として用意します[^8][^5][^4]。
9. **Project Auditor監査と実機回帰計測を実施する：** Project Auditor 6.7（Rules `2.0.0+`）でプロジェクト全体をスキャンし、CoreCLRおよびURP移行警告を前倒しで処理します。あわせて単一スクリプトコンパイル時間、Play Mode終了時間、Steam Deckでのフレームレート（`UUM-164418`の直接確認）、実機上のメモリ負荷を比較計測します[^3][^52]。
10. **リリースゲート（Release Gate）を設定する：** 自動ビルドが24時間テストをアセットインポーターハングなしで通過し、Content Directoryシーンのメモリリークが見られず、プロジェクト固有のブロッカー（`UUM-165903`や`UUM-167223`など）に`6000.7.2f1+`上の確認済みパッチまたは安定した回避策が揃うまで、6.7ブランチをメインのプロダクションブランチへマージしないこと[^4]。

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

### 関連資料

- Unity 6.5から6.6への移行レポート (Long Gil Studio) - [https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-ja/](https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-ja/)
