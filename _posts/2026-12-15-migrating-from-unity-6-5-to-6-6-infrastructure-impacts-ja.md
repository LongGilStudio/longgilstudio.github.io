---
title: "詳細技術分析レポート：Unity 6.5から6.6へのプラットフォーム移行プロセスとインフラへの影響"
date: 2026-12-15 16:00:00 +0700
categories: [Game Development, Unity]
tags: [unity, unity6, migration, burst, mimalloc, serialization, urp, webgpu, ecs, devops]
description: "Unity 6.5から6.6（6000.6.12f1）へのアップグレード詳細分析：Core Consolidation、Managed Code Variant、mimalloc、ネイティブDictionaryシリアライズ、DXC、FetchSceneDepth、Content Directories、WebGPUおよび6.7 LTSロードマップ。"
lang: ja
translation_id: unity-6-5-to-6-6-migration-infrastructure-impacts
---

開発プラットフォームのUnity 6.5（6000.5）からUnity 6.6（6000.6、2026年8月31日～9月1日正式リリース、2026年12月3日に最終パッチ6000.6.12f1確定）へのアップグレードプロセスは、6.5の`InstanceID` → `EntityId`移行のようにメモリ識別子層で広範囲なソースコード破壊を引き起こすことはありませんが、**コンパイルインフラ、アセット配信アーキテクチャ、モバイルハードウェア標準、およびコアパッケージングモデル**を根本的に再構築します[^1]。Unity 6.6の変更点の中心には、Burstコンパイラおよび複数の戦略的パッケージのエンジンコアへの統合、`UNITY_64`および`DEVELOPMENT_BUILD`の非推奨化（Deprecation）を通じたネイティブバイナリからのマネージドコードバリアント（Managed Code Variant）の分離、デフォルトのネイティブメモリアロケータの`mimalloc`への切り替え、`Dictionary<TKey, TValue>`のネイティブシリアライズ対応の追加、Dynamic Batchingおよび`UxmlFactory`/`UxmlTraits`の削除、Android最小基準のOpenGL ES 3.1への引き上げ、そしてWebGPUおよびContent Directoriesの本番環境対応（Production-Ready）への移行が含まれます[^2]。

しかしながら、現評価時点（2026年12月13日）において、Unity 6.6へのあらゆる移行計画は**サポートライフサイクルに関する重要な戦略的勧告**のもとで策定する必要があります。Unity 6.6は本来、Unity 6.7 LTSが登場するまでの間のみ安定性およびセキュリティパッチを維持する短期サポートリリース（*Supported Update release*）です[^2]。2026年12月4日にUnity 6.7 LTS（6000.7.0f1）が公式発表され、12月9日にビルドがリリースされたことで、6000.6ブランチはセキュリティサポートを終了しており、今後の追加パッチは提供されません[^4]。Unityの公式ドキュメントではリリース順にアップグレードガイド（6.5 → 6.6 → 6.7 LTS）を順次実行することが求められているため[^11]、技術チームはサポート終了済みの6.6ブランチ上で商用製品を長期運用するのではなく、最終パッチである**6000.6.12f1**を（6.7の初期パッチが安定するまでの）6.7 LTSへ進む前にソースコードを整理しインフラを標準化するための必須の中継地点として位置づけるべきです[^4]。

以下のレポートでは、すべての破壊的変更（*breaking changes*）、Unity 6.7 LTSおよびUnity 7.0における非推奨警告からコンパイルエラーへの段階的移行ロードマップ、出典および測定限界を明示した実際の定量的パフォーマンス数値、そして6000.6.0f1～6000.6.12f1のパッチ系列全体で確認された技術的リグレッション（*regressions*）の一覧を体系的に分析し、リードエンジニアとDevOpsチームに対して厳格なリスク管理に基づく移行プロセスを提供します。

## **1. 戦略的背景、サポートライフサイクル、およびコアパッケージの再構成**

Unity 6.6は、Mono仮想マシン上で動作する最後の長期サポートリリースであるUnity 6.7 LTS（6000.7）の直前における最後の技術的架け橋としての役割を担い、同時にCoreCLR時代に向けた運用基盤を構築します[^2]。2026年前半に公開されたアップグレードドキュメントを照合する際に混同しやすい点として、Unityの複数の公式発表においてMonoを削除してCoreCLR Editorへ移行するバージョンを**Unity 6.8**と呼称していた時期があることが挙げられます[^1]。実際には、Unityはこの移行マイルストーンを**Unity 7.0**として正式に命名しました（2026年10月5日にPublic Alphaを公開、11月26日のAlpha 22からCoreCLR Editor上で.NET 10およびC# 14をサポート、2026年12月1日のAlpha 23でMSBuildを統合）[^10]。したがって、6.6アップグレードガイド内で「Unity 6.8」と記載されているすべての廃止期限は、Unity 7.0マイルストーンへ直接読み替える必要があります[^5]。

![Unity 6.3 LTS、6.5、6.6、6.7 LTSブランチのサポートライフサイクルおよびUnity 7.0までのAPI破壊的変更エスカレーションマトリックス](/assets/img/posts/2026-12-15/unity-6-6-lifecycle-breaking-changes-matrix-en.png){: .shadow .rounded-10 }
_図1：2026年12月13日時点のUnityブランチ別サポートライフサイクル、およびUnity 6.5からUnity 7.0までのAPI破壊レベルのエスカレーションマトリックス。_

プロジェクト構造のレベルでは、Unity 6.6は**戦略的パッケージのエンジンコアへの統合（*Core Consolidation*）**戦略を推し進め、Editor内部サブシステムがBurstやECSエコシステムに直接依存できるようにしました[^19]。もともと6.6に予定されていた一部の項目 — Input Systemのバージョン同期コアパッケージ化（Unityは閉鎖的なモジュールではなく引き続きソースコードの埋め込みやカスタマイズが可能なコアパッケージであることを明確化）、組み込みARモジュール（`ARCoreEnabled`、`ARCoreUpdate`）の削除、および`NetcodeConfig`シングルトンの自動生成 — はUnity 6.7 LTSへ延期されました[^15]。一方、Unity 6.6で即座に実施された移行は、高度なカスタマイズを施したプロジェクトやCIキャッシュシステムを運用している環境に対して複数の直接的な破壊ポイントをもたらします。

| インフラ構成要素 | Unity 6.6における構造的変更 | ビルド破損リスクと必須対応アクション |
| :---- | :---- | :---- |
| `com.unity.burst` | 独立したUPMパッケージからエンジンコア統合型のコアモジュールへ移行[^7]。 | `manifest.json`の標準参照は自動的にリダイレクトされますが、**ローカル／埋め込みコピー（*embedded/local Burst*）が存在するとプロジェクトが破損**します。アップグレード前にカスタムコピーを削除する必要があります[^7]。Unityフォーラムのコミュニティユーザーの試算によると、`libllvm`ライブラリの重複がなくなることでプロジェクトあたり約500 MBのディスク容量が節約されます[^20]。 |
| `com.unity.cinemachine` | バージョン6.6.0同期のコアパッケージへ昇格（デフォルトでCinemachine 3）[^5]。 | **Cinemachine 2を使用中のプロジェクトは自動的にCinemachine 3へアップグレード**され、APIおよびデータフォーマットの互換性が失われます[^5]。Cinemachine 2のサポートは6.3 LTSまで（6.5+向けパッチなし）であり、一時的に維持する必要がある場合は`manifest.json`を編集してCinemachine 2のローカルコピーを手動指定する必要があります[^5]。 |
| `com.unity.render-pipelines.core` | `com.unity.modules.terrain`モジュールへの暗黙的依存関係を削除[^5]。 | SRP Core、URP、またはHDRP経由で間接的にTerrainを使用しているプロジェクトでは、アップグレード後にTerrainモジュールが失われます。*Package Manager > Built-in*から`com.unity.modules.terrain`を手動で再インストールする必要があります（新規作成プロジェクトには最初から含まれます）[^5]。 |
| Animation Rigging、Timeline、Performance Testing API、ECS | Editorにバンドルされバージョン番号6.6.0と同期されたコアパッケージへ移行[^5]。 | Editorのライフサイクルから切り離してパッケージバージョンをアップグレードできなくなります。`com.unity.test-framework.performance`に依存するプロジェクトはEditorバンドル版へ自動的に切り替わります[^5]。 |
| `Library/Artifacts`ディレクトリ | `Library/DataStore`に改名（バッファ領域として`Library/TempArtifacts`を併設し、`Library/BuildHistory`および`Library/BuildInstructions`を追加）[^6]。 | 従来`Library/Artifacts`をマッピングまたはクリーンアップしていたCI/CDキャッシュスクリプト（GitHub Actions、Jenkins、GitLab CI）は、アセットインポートキャッシュの喪失を防ぐため`Library/DataStore`へ更新する必要があります。 |
| YAMLテキストファイル形式 | 自動改行（*word wrapping*）を無効化し、**Reduce Version Control Noise**オプションを削除[^5]。 | `serializeInlineMappingsOnOneLine`のsetterが空操作（*no-op*）となり、getterは常に`true`を返します[^5]。既存アセットを保存した際にバージョン管理システム上で大量のノイズ差分（*diff*）が発生するため、アップグレード直後に`AssetDatabase.ForceReserializeAssets()`を実行して独立したコミットを作成しておくことが推奨されます[^5]。 |

## **2. C#コンパイルアーキテクチャの再構築、Managed Code Variants、およびmimallocによるメモリのブレークスルー**

Unity 6.5が静的クリーンアップ属性セットによってCoreCLRエディタライフサイクルの土台を築いたとすれば[^1]、Unity 6.6はコンパイル層とネイティブメモリ管理層における2つの長年のボトルネック — C#プリプロセッサシンボルの意味的重複と、従来のC++メモリアロケータにおけるマルチスレッドロック競合（*lock contention*） — に直接対処します[^23]。

### **2.1 ネイティブバイナリからのマネージドコード分離：UNITY_64とDEVELOPMENT_BUILDの廃止およびManaged Code Variantマトリックス**

Unityの現代的なビルドアーキテクチャでは、C#コードはマネージドアセンブリ（*managed assemblies*）へと**一度だけ**コンパイルされ、その後複数の異なるネイティブバイナリ（*native binaries*）間で共通に再利用されます — たとえば1つのAndroidビルドにおいて、同じ1回のC#コンパイル結果から32ビットARMv7と64ビットARM64の両方のアーキテクチャを同梱します[^23]。そのため、マルチアーキテクチャビルドではコンパイルシンボル`UNITY_64`は完全に意味を失います（実際、`UNITY_64`はAndroid、iOS、UWP、QNX、Embedded Linuxでは一度も定義されたことがありません）[^23]。同様に、`DEVELOPMENT_BUILD`もまた、重い安全性チェックの有効化、軽量Profiler計測の有効化、そしてコンパイル時にネイティブバイナリ（`UnityPlayer.dll`、`libunity.so`）が開発版であるかどうかを推測しようとする試み、という互いに矛盾する3つの目的を同時に背負わされていました — デバッガが商用ビルドに開発版バイナリをアタッチした時点でこの前提は容易に崩れます[^23]。

Unity 6.6（6000.6.0a5～6.0a6）から、Unityは`UNITY_64`および`DEVELOPMENT_BUILD`を公式に非推奨とし、同時にすべての`#if`ディレクティブや`[Conditional(...)]`属性に対して**UAC0008**（`UNITY_64`用）および**UAC0009**（`DEVELOPMENT_BUILD`用）の警告を出力するRoslyn静的アナライザを導入しました[^5]。Unity 6.6では実行互換性を維持するためシステムによってこれら2つの旧シンボルが引き続き生成されますが、プロジェクトで警告をエラーとして扱うフラグ（*Warnings as Errors*）を有効にしている場合は即座にコンパイルエラーとなります[^5]。Unity 7.0（旧称Unity 6.8）における廃止マイルストーンに関しては、Unityの計画における重要な方針調整に留意する必要があります。6.6アップグレードガイドの当初案ではこれら2つのシンボルの使用をハードなコンパイルエラーにする予定でしたが[^5]、Unity 7.0の公式破壊的変更アナウンス（2026年10月更新）では、旧コード移行時のサイレントな失敗を避けるため、両シンボルの**生成は完全に停止する**ものの、ハードエラーを強制する代わりにコンパイラ警告の出力を継続することが確認されています[^18]。

従来の仕組みを置き換えるのが、相互包含的（*inclusive*）な4段階で構成される**Managed Code Variant**設定（*Project Settings > Player > Other Settings > Managed Code Variant*、コードからは`PlayerSettings.SetManagedCodeVariant`で制御）であり、これによりC#の診断構成を*Development Build*チェックボックス（開発用とリリース用のどちらのC++バイナリを選択するかを引き続き制御）から切り離すことができます[^23]。

![4段階のManaged Code Variant（Debug、Checked、Instrumented、Release）マトリックスと影響を受けるUnity内部診断サブシステム](/assets/img/posts/2026-12-15/unity-6-6-managed-code-variant-matrix-en.png){: .shadow .rounded-10 }
_図2：4段階のManaged Code Variantの比較、定義されるC#プリプロセッサシンボル、およびデフォルトバリアントReleaseで削除される診断サブシステム。_

この設計で最も見落とされがちな二次的影響は、**Unityの組み込みパッケージに対するサイレントな動作変化**です。プロジェクトのソースコード内で`#if DEVELOPMENT_BUILD`を一切使用していなくても、バリアントがデフォルトのReleaseのままになっている*Development Build*には、SRPデバッグオーバーレイ、Rendering Debuggerのランタイムリソース、Render Graph Viewer、Render Graphバリデータ、非互換オブジェクトをマゼンタ表示するパス（*magenta incompatible objects pass*）、Frame Debuggerサポート、Volumeパネル、`ScriptableRenderPass.profilingSampler`パフォーマンスサンプラーポイント、Unity Physics整合性チェック、Entities Journalingデータ、Adaptive Performanceログ、AR Foundation警告、およびPolySpatialバリデータが同梱されなくなります[^5]。反対に、非開発用の*Release*ビルドでは、従来同梱されていたデバッグ表示シェーダバリアント（*debug-display shader variants*）が自動的に除外されるようになり、シェーダバリアント数とビルドサイズが削減されます[^5]。

ソースコードを正確にリファクタリングし、複数のエンジンバージョンにまたがる後方互換性を確保するため、開発者は以下の4つのルールを順次適用する必要があります[^5]。

1. **`UNITY_64`を実行時チェック`IntPtr.Size`に置き換える：** C#コンパイルフェーズではネイティブバイナリのポインタ幅が確定していないため、すべての`#if UNITY_64`ブロックを実行時条件`if (IntPtr.Size == 8)`（64ビット）または`if (IntPtr.Size == 4)`（32ビット）に書き換えるか、ビット幅に依存しないコードへ移行します[^5]。
2. **`DEVELOPMENT_BUILD`を意味的目的に応じて二分割する：** 安全性チェック、検証、アサーション（*assertions*）ブロックは`#if UNITY_ENABLE_CHECKS`へ移行します（Debug/Checkedで有効。Editorではデフォルトで定義されているため冗長な`UNITY_EDITOR ||`は削除可能）。Profiler計測コード、デバッグオブジェクト名、診断ログ出力は`#if UNITY_INCLUDE_INSTRUMENTATION`または`[Conditional("UNITY_INCLUDE_INSTRUMENTATION")]`属性へ移行します（Debug/Checked/Instrumentedで有効）[^5]。
3. **プリプロセッサフラグではなく`Debug.isDebugBuild`で機密コードを保護する：** 商用リリースビルド（*non-development Player*）であっても、フィールド診断収集のためにCheckedバリアントでコンパイルされる場合があります。そのため、認証トークン漏洩の恐れがあるログなど、商用バイナリへ絶対に混入させてはならない機密ロジックには、`#if UNITY_ENABLE_CHECKS`ではなく必ず実行時分岐`Debug.isDebugBuild`を使用する必要があります[^5]。
4. **ビルドパイプラインAPIの更新と複数バージョン対応：** カスタムSRPプロセッサ内の非推奨プロパティ`CoreBuildData.developmentBuild`（現在は常に`false`を返す）を`CoreBuildData.useDiagnosticChecks`に置き換え[^5]、`BuildOptions.ForceEnableAssertions`を`PlayerSettings.SetManagedCodeVariant(target, ManagedCodeVariant.Checked)`に置き換えます[^23]。Unity 6.5以前と6.6以降の両方で共有するパッケージでは、条件付きディレクティブを`#if UNITY_6000_6_OR_NEWER`で囲みます[^5]。

### **2.2 デフォルトのFast Enter Play Mode、CoreCLRロードマップの現実、およびAutoStaticsCleanupのトレードオフ**

Unity 6.6以降、新規作成されるすべてのプロジェクトには*Reload Scene Only / Do not reload Domain*設定の**Fast Enter Play Mode（FEPM）**モードがデフォルトで適用されます[^2]。6.5から6.6へアップグレードする既存プロジェクトでは突然の状態破損を防ぐため従来の構成が維持されますが[^25]、Unity 7.0のCoreCLR `AssemblyLoadContext`（ALC）モデルではドメインリロード（*Domain Reload*）の仕組みが永久に廃止されるため、技術チームは6.6～6.7 LTSの期間を活用してDomain Reloadへの依存を解消しておくべきです[^2]。

Unityエンジニアリングチームからの技術的訂正点に注意が必要です。**Unity 6.6はC# 14や.NET 10をサポートしていません。** Unity 6.6およびUnity 6.7 LTSはともに引き続きMono仮想マシンプラットフォーム上で標準の.NET Standard 2.1およびC# 9 APIサーフェスで動作します（プロジェクトまたは`asmdef`設定により手動で有効化できる一部の純粋なコンパイラベースのC# 10機能を除く）[^15]。Unity 6.6に統合されたProject Auditorには自動静的変数クリーンアップアナライザ（*auto statics cleanup analyzer*）が追加されていますが[^6]、コミュニティの技術的議論では`[AutoStaticsCleanup]`の実践的な限界が指摘されています。すなわち、すべての静的変数を自動リセットするとコード読み込み時間が従来のDomain Reloadと同等まで遅延する恐れがあり、セッションを跨いで意図的に保持していた静的キャッシュ構造を破壊し、Play Modeの開始／終了のたびにシステムにキャッシュを再計算させてしまう点です[^27]。自動スキャン削除機構に頼りすぎるよりも、グローバルな静的状態を最小限に抑え、オブジェクトのライフサイクルに沿った明示的な初期化／クリーンアップを設計する方が依然として持続可能なアプローチです[^28]。

### **2.3 デフォルトのネイティブメモリアロケータmimallocとインフラ性能のブレークスルー**

Unity 6.5におけるデフォルト無効での試験導入期間を経て、Microsoftのオープンソースメモリアロケータ**mimalloc**が、Unity 6.6においてiOS（OSのネイティブアロケータを直接使用）を除くすべてのプラットフォームで**デフォルトのネイティブメモリアロケータ（*Main Allocator*）**として正式採用されました[^24]。この変更はゲームコードに対して完全に透過的であり（C#コードの修正は不要）、ネイティブ／アンマネージドメモリ層（*native & unmanaged memory*：テクスチャ、メッシュ、`NativeArray`、Job System、内部リソースなど）のみに作用し、C#のマネージドガベージコレクタには影響しません[^24]。

大幅な高速化のアーキテクチャ上の要因は、旧`DynamicHeapAllocator`のボトルネックにあります。小さなブロック（≤64バイト）はロックフリーのBucket Allocatorを通り、メインスレッドは専用のDynamic Heap（TLSF）を所有していましたが、それ以外のすべてのワーカースレッド（Job Workers、レンダリングスレッド、非同期アセット読み込みスレッド）は**ロック（*lock*）で保護された単一のDynamic Heap**を奪い合う必要がありました[^24]。現代のゲームがマルチスレッド並列処理を拡大するにつれ、ロック競合によるOSレベルでのスレッド一時停止および起床のコストが実際の割り当て時間を上回るほどになっていました[^24]。`mimalloc`は**スレッドごとの専用ヒープ（*per-thread heap*）構造とロックフリーの高速パス（*lock-free fast path*）**を組み合わせることでこのボトルネックを解消します[^24]。

![シングルスレッド、12スレッド、およびスレッド間の8つのベンチマークシナリオにおけるmimallocとDynamicHeapAllocatorのネイティブメモリ割り当てレイテンシ比較チャート](/assets/img/posts/2026-12-15/unity-6-6-mimalloc-performance-benchmarks-en.png){: .shadow .rounded-10 }
_図3：8つのベンチマークシナリオにおける`DynamicHeapAllocator`とデフォルト`mimalloc`のネイティブメモリ割り当てレイテンシ比較、ならびにDXCビルド時間短縮およびContent Directories容量削減データ。_

上記数値の根拠範囲については期待値を明確に補正しておく必要があります。Unityはモバイルデバイス向けの独立した完全なベンチマークをまだ公表しておらず、上述の詳細な定量データはWindows Standalone Releaseビルド（`6000.6.0f1`、Intel i7-8750H 6コア／12スレッド、Mono + Burst、`Allocator.Persistent`で`UnsafeUtility.Malloc`/`Free`を連続呼び出し）上でコミュニティが実施した合成マイクロベンチマーク（*synthetic microbenchmark*）から得られたものです[^24]。これは高負荷かつ分離された測定であり物理的なAndroidハードウェアで検証されたものではないため[^24]、実際の完成ゲームにおけるフレームレート向上幅はプロジェクトのマルチスレッド・ネイティブメモリ割り当て密度に比例します。重要なプラス面として、Unityがチューニングした`mimalloc`構成下での物理メモリ消費量（RSS）は従来と同等またはそれ以下に抑えられていることが報告されています[^24]。アップグレード後のメモリ監査では2つの技術的ポイントに注意が必要です。Profiler APIの`allocated`および`reserved`の数値は内部アカウンティング機構を反映しているだけで物理RAMと同一ではないこと[^24]、そしてエンジニアは`-log-memory-performance-stats`引数を用いてEditor／Player終了時に詳細レポートを出力したり、*Project Settings > Memory Settings > Main Allocator > Mimalloc*（`ProjectSettings/MemorySettings.asset`{: .filepath}に保存）でリグレッション比較のために`mimalloc`を一時的に無効化したりできることです[^24]。

`mimalloc`と並行して、Unity 6.6のC++インフラ層では運用に有用な2つのアップグレードが追加されました。`ProjectName/Logs/Editor.jsonl`{: .filepath}へのJSON Lines構造化ログ出力をサポートする**マルチスレッドC++ロギングフレームワーク（*C++ logging framework*）**（*Preferences > Enable logging framework & Enable JSON logging*で有効化）と[^6]、WebGL Playerのランタイムサイズを大幅に縮小しAndroidおよびiOSのPlayer容量も削減する**バイナリコードサイズ最適化（*Code build size optimization*）**群です[^6]。

## **3. シリアライズの大刷新：ネイティブDictionaryシリアライズ、Roslynアナライザ、およびcom.unity.serializationの非推奨化**

Unity 6.6のシリアライズ（*serialization*）システムは長年待ち望まれていたマイルストーンを達成しました。IDE内でデータルールを厳格に制御する静的アナライザを伴った、`System.Collections.Generic.Dictionary<TKey, TValue>`のネイティブサポートです[^2]。ボイラープレートコードを大幅に削減できる一方で、新システムには厳格な構造上の制約、Prefabオーバーライドのインデックスずれリスク、そして一部のレガシーなカスタム辞書クラスとの実際の競合警告が伴います。

### **3.1 ネイティブDictionaryシリアライズアーキテクチャとUAC1000～UAC1022ルールシステム**

`public`宣言時に自動シリアライズされる標準データ型とは異なり、**Unity 6.6におけるDictionaryシリアライズは必須のオプトイン方式（*strictly opt-in*）を採用しています**[^35]。フィールドは`MonoBehaviour`、`ScriptableObject`、または`[Serializable]`を付与したネストされたクラス／構造体内で厳密に`Dictionary<TKey, TValue>`型として宣言される必要があり、`public`宣言であっても**必ず`[SerializeField]`を付与しなければなりません**[^35]。`public`なDictionaryフィールドに`[SerializeField]`が欠落している場合、Unityはシーン保存やPlay Mode移行時にデータを完全に無視し、アナライザが`UAC1015`警告を発します[^35]。

新しいシリアライズルールアナライザ（*Serialization Rules Analyzer*）は、コンパイル時に診断コード**UAC1000～UAC1022**の全範囲を実装します[^34]。**Unity 7.0では一貫性のないシリアライズ設定の警告がハードなコンパイルエラーへ引き上げられるため**、技術チームは6.6ブランチの段階でこれらの警告を徹底的に解消しておく必要があります[^18]。

| 診断コード | コアチェックルール | 重要度／技術ノートと対処方法 |
| :---- | :---- | :---- |
| `UAC1000`–`UAC1002` | `[SerializeReference]`型、`public`フィールド、または継承チェーンの中間クラスにおける`[Serializable]`の欠落[^34]。 | **Warning。** `[Serializable]`は自動継承されません。階層内の全クラスへ明示的に追加するか、アセンブリ単位で`[MakeSerializable]`を使用します[^34]。 |
| `UAC1003` / `UAC1004` | 構造体（struct）への`[SerializeReference]`付与（**Error**）またはプリミティブ型／enumへの付与（**Warning**）[^34]。 | `struct`は常にインライン（*inline*）でシリアライズされるため、`[SerializeReference]`を付与すると実行時エラーになります[^34]。 |
| `UAC1005`–`UAC1008` | シリアライズ可能クラス内の直接的または間接的な自己参照循環[^34]。 | コレクション構造（`List<T>`、配列）で循環を断ち切るか、リンクモデルを変更します[^34]。 |
| `UAC1009`–`UAC1011`、`UAC1017`、`UAC1018` | 非対応コレクション（`List<Dictionary<...>>`、ジャグ配列：`UAC1009`）、シリアライズ不可型への`[SerializeField]`（`UAC1010`）、32ビット超のEnum（`UAC1011`）、Tuple（`UAC1017`、**Warning**）、または`FormerlySerializedAs`との名前重複（`UAC1018`）[^34]。 | `List`／配列に入れる必要がある場合は`Dictionary`を`[Serializable]`クラス／構造体でラップします。有効なシリアライズ型へ変更するか重複名を削除します[^34]。 |
| `UAC1012`、`UAC1016` | `Dictionary`のキー／値がインターフェース／抽象クラス（PPtrで保存される`UnityEngine.Object`サブクラスを除く：`UAC1012`）またはシリアライズ不可型（`UAC1016`）[^34]。 | **Error**（同じフィールドで`UAC1012`が報告された場合`UAC1016`は非表示）。`[Serializable]`が付いた具象型へ変更します[^34]。 |
| `UAC1013` | `Dictionary`のキー型が`IEnumerable`を実装している（またはキー構造体が`IEnumerable`フィールドを含む）[^34]。 | **Error。** 唯一の例外は`string`です[^35]。可変コレクションはオブジェクト復元時にハッシュコードを破損させます[^34]。 |
| `UAC1014`、`UAC1015` | `Dictionary`への`[SerializeReference]`付与（`UAC1014`）または`public` `Dictionary`フィールドでの`[SerializeField]`欠落（`UAC1015`、**Warning**）[^34]。 | 純粋な`[SerializeField]`を使用するか、意図的に`public`フィールドを保存しない場合は`[NonSerialized]`を付与します[^35]。 |
| `UAC1019`、`UAC1020` | `[SerializeReference]`を含む構造体をキー／値として使用（`UAC1019`）、または`[SerializeReference]`を含むクラスを**キー**として使用（`UAC1020`）[^34]。 | 繊細な注意点：`[SerializeReference]`を含むクラスは**キー**としては禁止されていますが、**値（`TValue`）としては有効**です[^35]。 |
| `UAC1021`、`UAC1022` | `[DictionaryDisplayForType]`属性の対象型誤りまたは配置アセンブリ誤り[^34]。 | 正確に`Dictionary<TKey, TValue>`を対象とし、キーまたは値の型を定義した同一アセンブリ内に配置する必要があります[^34]。 |

パフォーマンスおよびツール拡張性に関しては、辞書キーとして使用するすべてのカスタムクラスまたは構造体で`Equals`および`GetHashCode`を必ずオーバーライドする必要があります（そうしないとクラスは参照比較となりリロード後の検索が破綻し、構造体はリフレクションにフォールバックして深刻な遅延を招きます）。特にキー構造体はボックス化割り当て（*boxing allocations*）を避けるため`IEquatable<T>`も追加実装すべきです[^35]。新しい2列のInspector UIは`[DictionaryDisplay(keyLabel, valueLabel, keyColumnFraction)]`でカスタマイズ可能ですが、4つの運用上の制約が残っています。マルチオブジェクト編集（*multi-object editing*）未対応、内蔵検索／フィルタバーの不在、表示ソートの再帰深度が最大8階層まで、そしてInspector上のソートは元の保存順序を一切変更しないという点です[^35]。データに重複キーや空キー（`null`）が含まれている場合、ランタイムは重複キーの最初のレコードのみを読み込み、空キーの行はすべて破棄してConsole警告を出力します。Editorツールからは`SerializedProperty.GetDictionaryIgnoredEntries()`（`duplicateEntryIndices`、`nullKeyEntryIndices`）を通じて無視されたインデックスを取得できます[^35]。

### **3.2 運用の落とし穴：Prefab OverrideインデックスずれとMemoryStream破損障害**

Unity 6.6でDictionaryを展開する際には、明確な管理プロセスが求められる2つの実戦上のリスクに注意が必要です。

1つ目は**Prefabオーバーライドのインデックスずれの罠（*Prefab override index shifting*）**です。UnityはDictionaryのPrefabインスタンス（*Prefab instance*）上の変更を、`List<T>`と同じ仕組みで**シリアライズ済み配列の保存インデックス**によって記録します[^35]。しかしデフォルトのInspectorでは行がキーのソート順で表示されます。デザイナーが元のPrefabでキーを追加または削除すると保存インデックスの位置が静かにずれ、子Prefab側のオーバーライドが別のキーへ誤って適用される可能性があります[^35]。Prefabを検査・デバッグするには、エンジニアが列ヘッダを右クリックして**Show Serialized Order (Global)**を有効にし、実際の保存順序を確認する必要があります[^35]。

2つ目は**一部のレガシーなSerializableDictionaryクラスとの競合リスク**です。Unityの公式アップグレードガイドでは従来のカスタム辞書実装（`Dictionary`の継承、または2つの並列リストを用いた`ISerializationCallbackReceiver`実装）が新システムと並行して動作すると明記していますが[^5]、プロジェクトを6.5.4f1から6.6.0f1へアップグレードした開発者からの現場障害報告では、`Editor.log`に痕跡を残さず`"The file 'MemoryStream' is corrupted! Remove it and launch unity again!"`というメッセージとともにランダムなEditorクラッシュが発生する事例が報告されました[^37]。このケースでは`Library/`{: .filepath}の削除や`ForceReserializeAssets()`の実行といった標準的な対処法では解決せず、報告者が従来の`SerializableDictionary`クラスをすべてネイティブの`[SerializeField] Dictionary<TKey, TValue>`へ置き換えた後にようやく完全に解消しました[^37]。これは特定プロジェクトからの報告でありすべてのサードパーティ製辞書パッケージに対して広く確認された不具合ではありませんが、カスタム辞書を多用しているチームはアップグレードブランチ上で早期にEditorの安定性テストを行うべきです。

旧辞書クラスからネイティブへデータを移行する際は、データをコピーする前に絶対に旧フィールドを削除してはなりません（シリアライズ済みデータがすべて失われます）[^5]。必ず別名で新しいフィールドを並列宣言し（`ISerializationCallbackReceiver`が自動入力するランタイムフィールドは再利用しない）、**厳格な依存関係順**に従ってワンショットの移行Editorスクリプトを実行する必要があります[^38]。

1. まず、他のアセットからデータを継承しないすべての**ScriptableObject**アセットを移行します[^38]。
2. 次に、系譜順（元のPrefabおよびネストされたPrefabをPrefab Variantより先に）で**Prefab**を移行し、実際に独自の値を保持するコンポーネントに対してのみ変更を記録して正当なオーバーライドを保持するため`PrefabUtility.RecordPrefabInstancePropertyModifications`を呼び出します[^38]。
3. 最後に**Scene**を移行し、すべてのオブジェクトのデータ整合性を検証したうえで初めて旧フィールドおよび`ISerializationCallbackReceiver`インターフェースを削除します[^38]。

### **3.3 com.unity.serializationパッケージの非推奨化と代替案**

`com.unity.entities`が`com.unity.serialization`への依存を完全に切り離したことに伴い、同パッケージはUnity 6.6で公式に非推奨（*deprecated*）とされました[^7]。JSONの走査やカスタムバイナリファイルの読み書き（たとえばファイル全体をRAMに読み込まずオフセット指定でセーブファイルを読み取る用途など）に`com.unity.serialization`を使用しているプロジェクトは、即時のコンパイルエラーを回避するための短期的な緩衝策としてプロジェクトのローカルディレクトリへ直接パッケージを埋め込むことができます[^7]。長期的には、Unityは`System.Text.Json`、Odin Serializer、またはMemoryPackへの移行を推奨しており、技術コミュニティからはゼロアロケーションのUTF-8／UTF-16スパンデコーダであるGenJsonや、部分バイナリ読み込み用途として`FileStream`／`AsyncReadManager`（6.5からDirectStorageを統合済み）の組み合わせも提案されています[^7]。

## **4. グラフィックスパイプラインの再編、DXCシェーダコンパイラ、およびLight Bakingアーキテクチャ**

Unity 6.6のグラフィックス領域（URP/HDRP 17.6）は、URPを中心とした統合レンダリングアーキテクチャに向けたパイプライン集約ロードマップを引き続き推進します[^39]。Built-in Render Pipeline（6.5で非推奨化）はUnity 7.0で完全に削除される前段階として6.7 LTSのライフサイクル終了（標準サポートは2028年末まで、Enterprise/Industryは2029年末まで最小限のサポート）まで維持され、一方HDRPは安定性とNintendo Switch 2対応に注力するメンテナンスモードへと移行しています[^18]。

### **4.1 Dynamic Batchingの終了とDebugStateシステムの廃止**

6.5での非推奨化を経て、CPU上での動的メッシュ結合技術である**Dynamic Batching**はUnity 6.6で**完全に削除**されました[^5]。依然としてDynamic Batchingに依存しているプロジェクトは、ドローコール（*draw calls*）削減戦略を**SRP Batcher**、**GPU Resident Drawer（GRD）**、`BatchRendererGroup`（BRG）、または**GPU Instancing**へと再設計する必要があります[^42]。URP 6.6でGPU Resident Drawerを展開する際は、Forward+またはDeferred+パスとCompute Shadersのサポート（OpenGL ESでは動作せず標準パスへフォールバック）、メッシュロックを避けるためのStatic Batchingの無効化、`BatchRendererGroup Variants`の*Keep All*設定、およびバッチを静かに破壊する`MaterialPropertyBlock`の回避という必須条件を満たす必要があります[^42]。その一方でUnity 6.6は、**Rendering Profilerへ直接統合されたGPU Resident Drawer計測データ**、**Frame DebuggerのConstant Buffer内におけるフィールド名とランタイム値の表示**、および**Project Auditor内のURP Settings Analyzer**によってグラフィックスの可観測性を大幅に向上させています[^2]。ただし、初期版6000.6.0f1においてGPU Resident Drawerを有効にした状態で加算シーン読み込み（*additive scene loading*）を行うとEditor・ビルド双方で100%クラッシュするリグレッション不具合には特に注意が必要であり、コミュニティユーザーによりこの問題は**6000.6.2f1で修正済み**であることが確認されています[^47]。

グラフィックスのソースコード層では、`com.unity.render-pipelines.core`内の**Rendering Debugger**のレガシー状態保持システム（UI ToolkitへUIを移行していた6.5では並行維持されていた）に対して`[Obsolete(..., true)]`属性が付与され、**ハードなコンパイルエラー**が発生するようになりました[^5]。`DebugState`、`DebugState<T>`、`DebugStateBool`、`DebugStateInt`、`DebugStateFloat`、`DebugStateColor`、`DebugStateVector`の全クラス、カスタムドロワー`DebugUIDrawer`、ならびに`DebugStateAttribute`と`LegacyStyles`はコンパイルできなくなります[^5]。カスタムDebugUIデバッグパネルを持つチームは、状態を`IDebugDisplaySettingsData`および`ISerializedDebugDisplaySettings`を実装した`[Serializable]`クラスへ移行し（`DebugDisplaySerializer.GetOrCreate()`で取得）、同時にUI Toolkitを用いて`DebugUI.Widget`のサブクラス上で`protected override VisualElement Create()`を直接オーバーライドする必要があります[^5]。

### **4.2 DirectX 12シェーダコンパイラ（DXC）、シェーダ定数、およびCaching Preprocessor**

Unity 6.6ではDirectX 12を実行するWindows向けに**DirectX Shader Compiler（DXC）**によるシェーダコンパイルが本番サポートレベルで有効化されます（VulkanおよびMetal向けのDXCは引き続き実験的段階）[^48]。DXCはネイティブ16ビットデータ型（*native 16-bit*）やウェーブ演算（*wave operations*）を含む**Shader Model 6**機能を解放し、従来のFXCより明らかに高速にコンパイルでき、よりコンパクトなシェーダファイルを生成するとともに、**Microsoft PIX**や**RenderDoc**などの現代的なGPUデバッグツールとの親和性も高まります[^2]。グローバル設定は*Build Profiles > Graphics Settings > Shader Build Settings > Shader Compiler Backend Selection*（Direct3D12 → DirectX 12 Compiler (DXC)）にあり、HLSLパス単位では`#pragma use_dxc`および`#pragma never_use_dxc`で上書き可能です[^48]。6.6の新Shader Buildシステムと動的ブランチ変換（*dynamic branching conversion*）を組み合わせて活用した事例では、コミュニティ開発者（`stonstad`）が実プロジェクト*Survival Kids*でテストした結果、クリーンビルド時間が**1時間46分から32分へと短縮**（69.8%削減）されました[^2]。

しかし、DXCの有効化には厳密に管理すべき3つのインフラ影響が伴います。第一に、**DXCはDirectX 11と互換性がありません**。Graphics APIリストにDX11とDX12の両方が含まれている場合、Unityは**2組の完全なシェーダを並行してコンパイル**（DX11用のFXCセットとDX12用のDXCセット）せざるを得なくなり、ビルド時間と配布サイズが大幅に増加するため、純粋なDX12構成に対してのみDXCをグローバル有効化すべきです[^6]。第二に、複数の開発チームから、プロジェクト全体設定ではなく各*Build Profile*内にDXCコンパイラオプションを配置すると、プロジェクトレベルのグラフィックス設定（HDR Display Outputなど）を変更した際に上書きされたプロファイル側が自動追従せず設定不整合を起こしやすいとの報告が上がっています[^47]。第三に、Unityの組み込みシェーダはDXC対応済みであるものの、すべてのカスタムHLSLシェーダについては以下の構文制約およびサイレントな数学的挙動の差異を精査する必要があります[^48]。

| HLSL項目 | FXC（旧）での挙動 | DXC（6.6）での必須要件または差異 |
| :---- | :---- | :---- |
| Constant Buffer変数の上書き | `cbuffer`内変数の直接変更を許容する場合がある。 | 禁止。変更前に`cbuffer`の値をローカル変数へコピーする必要がある[^48]。 |
| 旧セマンティクス（*Semantics*） | `COLOR`、`POSITION`、`VFACE`（`float`）を許容。 | `SV_Target`、`SV_Position`、`SV_IsFrontFace`（`boolean`）へ変更する必要がある[^48]。 |
| ベクトルの暗黙的切り捨て | `float a = uv.xy`を許容。 | コンパイルエラー。`uv.x`または`uv.y`の成分を明示する必要がある[^48]。 |
| `Texture2DMS`とUAV | サンプル数なしの`Texture2DMS<float4>`、レジスタ指定なしの`RWBuffer`を許容。 | サンプル数の明記（`Texture2DMS<float4, 4>`）と`Graphics.SetRandomWriteTarget`に一致する`: register(uN)`指定が必須[^48]。 |
| 関数のリソース引数 | 関数引数リストでの`StructuredBuffer`渡しを許容。 | `StructuredBuffer`は関数外のグローバルスコープで宣言する必要がある[^48]。 |
| `atan2(0, 0)`の挙動差 | `NaN`を返す。 | π / 2を返す（`isnan`チェックに依存するエフェクトの挙動がサイレントに変わる恐れあり）[^48]。 |
| `round(0.5)`の挙動差 | 定数には`1.0`、変数には`0.0`を返す。 | 常に`0.0`を返す（現代標準の偶数丸め）[^48]。 |

DXCに加えて、Unity 6.6では*Graphics Settings*および*Build Profiles*に**Shader Constant Defines**が追加され、プラットフォームごとに異なるプリプロセッサ定数（`#ifndef ... #define ... #endif`で囲まれる）を割り当てて不要なシェーダバリアント生成を回避できるようになりました[^50]。同時に、**Surface Shader**コードジェネレータがキャッシュ付きプリプロセッサ（*caching preprocessor*）の使用へ正式に移行したため、レガシーシェーダ内の複雑なマクロを再検証する必要があります[^5]。アーティスト向けツール層では、VFX Graphが出力ブロックから互換性のあるShader Graphを自動生成し、サブグラフから昇格されたプロパティ／キーワード（*promoted properties/keywords*）へアクセスできるようになりました。Shader Graphにはプリプロセッサディレクティブと非推奨サブグラフのマーク機能が追加され、Built-in Particle Systemには5つの新ノードとMesh Particles GPU Instancing対応のURPパーティクルシェーダサンプルが追加されています[^2]。

### **4.3 URPオンタイル深度バッファ読み取り（FetchSceneDepth）**

6.5の*On-Tile Post Processing*技術に続き[^1]、URP 6.6では深度バッファをメインRAM上の中間テクスチャへ書き出してから再サンプリングするのではなく、**input attachment**機構を通じてGPUのオンチップタイルメモリ（*on-chip tile memory*）から現在ピクセルの深度値を直接読み取る機能が追加されました[^2]。Android端末やXRヘッドセットで主流のタイルベース遅延レンダリング（*Tile-Based Deferred Rendering — TBDR*）アーキテクチャGPUにおいて、この仕組みは深度フォグ（*on-tile fog*）や深度ベースの煙などのエフェクトにおけるメモリ帯域幅トラフィックを大幅に削減します[^52]。

![URP 6.6における従来のメインRAMからのDepth Texture読み取りフローとオンチップタイルメモリ上のFetchSceneDepth機構の比較図](/assets/img/posts/2026-12-15/urp-6-6-fetch-scene-depth-input-attachment-en.png){: .shadow .rounded-10 }
_図4：DX12およびVulkan環境下のURP 6.6における、従来のメインRAM経由Depth Textureサンプリング手順とオンチップメモリ（`On-Chip Tile Memory`）からの直接読み取り`FetchSceneDepth`の比較。_

この機能の技術的実装には4つの厳格な制約が伴います。（1）**URP**専用かつ**DirectX 12とVulkan**でのみ動作します（Metal非対応。実行時は`SystemInfo.supportsDepthAttachmentAsInputAttachment`で動的確認）。（2）*After Rendering Opaques*以降のイベントにおける*Render Objects Renderer Feature*で*Depth*および*Set As Input Attachment*を有効にして構成します — このフラグは*Write Depth*、*Depth Test*を上書きし、すべての*Stencil*設定を無視する点に注意が必要です。（3）HLSLでは`DeclareDepthTexture.hlsl`をインクルードし、`#pragma multi_compile _ _DEPTH_AS_INPUT_ATTACHMENT _DEPTH_AS_INPUT_ATTACHMENT_MSAA`を宣言したうえで（URPが実行時に自動でキーワードを有効化）、`FetchSceneDepth(fragCoord)`または`FetchSceneDepth(fragCoord, sampleIndex)`を呼び出す必要があります。（4）**Unityは通常のDepth Textureサンプリングへのフォールバック分岐を自動生成しない**ため、シェーダ作成者が必ず自前で`#else`フォールバック分岐を記述する（またはShader Graphの*Fetch Scene Depth*ノードを使用する）必要があります[^52]。

### **4.4 Progressive CPU Lightmapperの非推奨化、Unity Compute Light Bakerへの移行、および延期項目**

**Progressive CPU Lightmapper**がUnity 6.6で正式に非推奨となりUnity 7.0で完全に削除されることで、ベイクドグローバルイルミネーション（*Baked GI*）システムはインフラ刷新フェーズに入りました[^5]。根本的な理由は、このバックエンドがメンテナンス終了済みのサードパーティ製ライブラリに依存しており、Apple SiliconおよびWindows ARMへのネイティブサポートを欠いている点にあります（Rosetta 2をインストールしていないApple Silicon MacではProgressive CPUは動作できません）[^18]。

Unity 6.6からオプトイン（*opt-in*）形式で導入された戦略的代替ソリューション（*Project Settings > Graphics > Light Baker > Default Light Baker*）が、SRP Core、Compute Shaders、および**Unified Ray Tracing API**上に構築された**Unity Compute Light Baker**です[^2]。このバックエンドはLightmaps、Light Probes、およびAdaptive Probe Volume（APV）データを生成し、GPUが対応している場合はLightingウィンドウのハードウェアアクセラレーションによるレイトレーシング（*Hardware Ray Tracing*）を自動活用し、それ以外のハードウェアではコンピュートシェーダによるエミュレーションへフォールバックします[^55]。新アーキテクチャは大規模シーンに対して3つの優位性をもたらします。高密度な三角形メッシュ化の代わりに**テレインハイトフィールド上での直接レイマーチング**（`GITerrainRayMarching`がデフォルト有効で、広大な地形ベイク時のRAMと時間を大幅に削減）、LOD Groupでの**Global Illumination LOD**レベル選択のサポート、およびRussian Rouletteによるバウンス打ち切りを組み合わせた確率的アンチエイリアシング（*stochastic antialiasing*）です[^55]。

6.6でUnity Compute Light Bakerを全面展開する前に、グラフィックスチームは4つの重要なアーキテクチャ制約を見込んでおく必要があります。第一に、新バックエンドは**URPとHDRPのみ**をサポートしており、Built-in Render Pipelineでは一切利用できません（BiRPプロジェクトはOpenCL 1.2および2 GB以上のVRAMを要するProgressive GPU Lightmapperを使用する必要がありますが、このバックエンドも長期的には非推奨ロードマップに含まれています）[^18]。第二に、Unity Compute Light Bakerは独立した*Environment Samples*項目を廃止し、環境光と自己発光サーフェス（*emissive*）のサンプリングをともに**Direct Sample Count**へ統合しているため、ライティングアーティストはノイズを防ぐために直接サンプル数を増やす必要があり、さらにバイナリ出力がProgressive CPUと異なるためすべての基準画像テスト（*golden image tests*）を更新する必要があります[^18]。第三に、このバックエンドはインタラクティブライトマッププレビュー（*interactive lightmap preview*は自動的にOpenCL GPU Lightmapperへ後退）およびマルチGPU環境での実行GPUの明示指定にまだ対応していません[^55]。第四に、ハードウェアレイトレーシングコアを持たないエミュレーションモード（*compute-emulated mode*）で動作する場合、現在のベイク速度はProgressive GPU Lightmapperより低速です[^55]。

また技術チームは、**6.6向けに予定されていたもののUnityによって延期された2つのグラフィックス項目**を明確に区別しておく必要があります。**OptiX Denoiser**の削除およびOpenImage Denoiserのエンジンモジュール化（`com.unity.rendering.denoising`パッケージの廃止）は**Unity 7.0**へ延期され[^15]、**Unified Upscaling Framework**（DLSS 4.5、FSR 3/4、MetalFX、STPの優先順位リスト設定を可能にする`IUpscaler`）は正式に**Unity 6.7 LTS**へ後ろ倒しされました（コミュニティユーザーは6.6内に定義フラグの背後に一部ソースコードが既に存在することを確認していますが、XRコミュニティからのQA報告では6.7 LTS初期版のアップスケーリングフレームワークがまだXRに対応しておらず、拙速に移行するとPCVRに深刻なリグレッションが生じることが確認されています）[^58]。

## **5. アセットエコシステムの再構築：Content Directories、Mesh Read/Write制約、およびパッケージセキュリティ標準**

Unity 6.6は、**Content Directories**、**Build Analysis**ウィンドウ、および*Unity Core Standards*に準拠した**パッケージのデジタル署名**という3本の柱を軸に、ローカルアセットのパッケージング、ロード、およびビルド分析プロセスに対する大規模な刷新を実施します。

### **5.1 Content Directories：ローカルコンテンツ向けAssetBundlesの代替**

**Content Directories**システムは、ローカルAssetBundlesの古典的なボトルネックを解消するために誕生しました。スタジオはプロジェクト初期からバンドルのグループ化構造を硬直的に設計したり、アセット重複防止のための内製ツールを維持したりする必要がなくなります[^2]。アセットは**Root Assets**を通じて宣言され、自動的に重複排除（*automatic de-duplication*）されたうえで、`Loadable` APIを用いてアセット単位で軽量にロード／アンロードされます[^6]。ビルド処理は`BuildPipeline.BuildContentDirectory`経由で呼び出され、新しい*Content Directory*スキーマと統合された*Default Build Script*を通じて**Addressables**へ直接統合されます — Addressablesを使用中の既存プロジェクトは現在のランタイムコードを維持したまま、右クリック操作**Convert Schema(s) to content directories**でローカルグループを変換でき、リモートダウンロードコンテンツ（*remote content*）については引き続きAssetBundlesを使用します[^2]。コミュニティメンバー（`stonstad`）がUnity 6.6で共有した実地テストでは、Content Directoriesへの移行によって非圧縮アセット容量が**12 GBから8 GBへ削減（-33.3%）**されました[^61]。

Content Directories適用時のランタイムクラッシュやビルド時間の爆発的増加を防ぐため、システムエンジニアは以下の4つの実装原則を遵守する必要があります。

1. **厳格な登録・解放ライフサイクル：** ランタイムでは各コンテンツディレクトリを`ContentLoadManager.RegisterContentDirectory(localPath)`（**同期ファイルアクセス**を要求）により1回登録して`ContentDirectoryHandle`を取得します[^62]。検索順序は**後入れ先出し（LIFO）スタックモデル**で動作し、最後に登録されたディレクトリが最初に検索されます[^62]。解放時は必ず、ロード済み全アセットへの`Loadable.Release`呼び出し → 関連シーンの完全アンロード（`SceneManager.UnloadSceneAsync`） → `ContentLoadManager.UnregisterContentDirectory(handle)`呼び出しの順で実行する必要があります（開いたままのファイルが残っているとUnityがエラーを報告します）[^62]。
2. **StreamingAssetsでの再インポートの罠とコードストリッピング（*Code Stripping*）エラーの回避：** `BuildContentDirectory`の出力を`Assets/StreamingAssets`{: .filepath}へ直接書き出すと、Editorがビルド済みファイルをすべて即座に再インポート（*re-import*）してしまうため避けてください[^62]。`Assets/`{: .filepath}外のディレクトリ（`Builds/ContentDirectories`{: .filepath}など）に出力し、`BuildPlayerProcessor.PrepareForBuild`内で`BuildPlayerContext.AddAdditionalPathToStreamingAssets`を使ってビルドへ組み込むとともに、Unity Linkerが必要なC#型を誤って削除しないよう`BuildHistory`および`buildPlayerContext.AddPreviousBuildReportDirectory`を通じて前回のコンテンツビルドレポートディレクトリを渡す必要があります[^62]。
3. **TypeTreesの制約：** 容量削減のために`BuildContentOptions.DisableWriteTypeTree`でTypeTreesを無効化する場合は、必ず`BuildContentOptions.SerializeUnityVersion`フラグを併用する必要があります（このフラグを欠くとビルドが失敗し、すべてのマイナーアップグレードで全ファイルのハッシュが変化します）。AddressablesのTypeTree Extract分離モードはContent Directoriesをサポートしておらず、TypeTreesが欠如している場合Play Modeで`RegisterContentDirectory`が`InvalidOperationException`をスローします[^63]。
4. **WebGL仮想ファイルシステムへのプリロード機構：** ブラウザはHTTP経由でStreamingAssetsを非同期にしか配信できないため、`RegisterContentDirectory`の同期要件を満たせません。そのためWebビルドでは、`PrepareForBuild`時に`Library/PlayerDataCache/WebGLPreloadedStreamingAssets`{: .filepath}へ`.manifest`ファイルを生成してEmscripten仮想ファイルシステム（`/vfs_streamingassets`）へプリロードし、不要なデータが同梱されないよう古いmanifestファイルを削除する必要があります[^62]。

### **5.2 Mesh Read/Writeの厳格な制約、Build Analysisウィンドウ、およびパッケージ署名**

Unity 6.6で見落とされやすい**直接的なビルド失敗要因**として、3Dメッシュ（*Mesh*）の**Read/Write**フラグの厳格化があります[^6]。従来バージョンでは、メッシュが**Particle System Shape**、**Terrain Detail Mesh**、または**Mesh Collider**コンポーネントから参照されている場合、パッケージング時にUnityが自動でCPU読み取りフラグを有効化していました（これによりビルド時間が延びていました）[^33]。Unity 6.6からはこの自動仕組みが廃止され、アセットインポート設定でRead/Write（およびURP 6000.6.2f1のMesh Collider/Decalに関する現場報告によれば*Collision Mesh Generation*）を明示的に有効にしていないすべてのメッシュはInspector警告を表示し、**ビルドプロセスを完全に失敗させます**[^6]。あわせて、実験的APIの`AssetDatabaseExperimental.OnDemandMode`および`ActiveOnDemandMode`とScriptable Build Pipelineの一部の旧内部APIも削除されました[^15]。

複雑化するパッケージングパイプラインの監査を支援するため、Unity 6.6では履歴ストア`Library/BuildHistory`{: .filepath}上で動作する**Build Analysis**ウィンドウ（*Window > Analysis > Build Analysis*）が追加されました[^2]。失敗、キャンセル、途中クラッシュ（`BuildResult.Pending`）を含むあらゆるPlayerまたはContent Directoryビルドごとに独立したレポートディレクトリが生成され、複数のCIビルドサーバから1つのフォルダへ集約して一元分析することができます（保持件数は`BuildHistory.BuildHistoryLimit`で制御）[^65]。この新ウィンドウではキャッシュ再利用割合（*Cache Reused %*）、ビルド各工程の所要時間内訳、各Root Assetの直接サイズ対依存込みサイズ表、アセット依存チェーン、Content Directoriesビルド間の直接比較が提供されるほか、CI自動化向けに`BuildHistory` APIおよび`IPostprocessBuildWithContext`コールバックが用意されています[^2]。

ソフトウェアサプライチェーンセキュリティ（*Unity Core Standards*）の面では、Unity 6.6は`.unitypackage`ファイルおよびUPMの`.tgz`エクスポート処理の両方へ**パッケージデジタル署名**を拡大し（GUIおよびUPM CLI双方に対応）、ソフトウェアパッケージを検証済みの組織IDに紐づけます[^2]。社内向けまたはAsset Store向けにアセットを配布するスタジオは3つの実践上の注意点に留意する必要があります。ソースコードから未署名の`.unitypackage`を解凍する際はワークフローを中断する警告ダイアログが表示されること、Unityスタッフ（`erick_unity`）が6.6において**2 GB超の`.unitypackage`ファイルのエクスポートおよび署名が失敗する**ソースコードバグを確認していること、そしてUnity 6.7 LTSからプロジェクト単位の積極的なパッケージブロック／許可ポリシー（*Package Security Settings*）が適用され始めるためデジタル署名付きUPMフォーマットへの段階的移行が急務であることです[^47]。さらにWindows上では、Texture、Mesh、およびDOTS/Entitiesデータ向けの**DirectStorage**機能がNVMeドライブ搭載のWindows 11で引き続き最適に動作します（Unityの公表およびコミュニティユーザーの実測フィードバックによれば読み取りレイテンシを最大40%削減し、6.5から`AsyncReadManager`経由で透過的に動作。なおUnityはDirectStorageのGPU解凍機能は使用しません）[^2]。

## **6. ECS/DOTSアーキテクチャの進化、統合Hierarchyウィンドウ、およびネットワークインフラ**

Unity 6.6は、8バイト`EntityId`識別子への移行を完了しEditor向けの仮想メモリおよびメタデータページングを最適化するとともに、エンティティ管理UIをデフォルトのHierarchyウィンドウへ統合し、Entities内部のマネージドコンポーネントパターンを整理することで*ECS for All*のビジョンを引き続き具体化しています[^19]。

### **6.1 Entities 6.6におけるManaged Componentsの非推奨化と決定性検証ツール**

マネージドコンポーネント（*Managed Components*）API群全体がUnity 6.6で非推奨となり、**Unity 6.7 LTSでは即座にハードなコンパイルエラーへ移行**するため、DOTSプロジェクトは適時リファクタリングを行う必要があります[^19]。具体的には、すべてのクラス型コンポーネント（`class IComponentData`）および`EntityManager.AddComponentObject`/`GetComponentObject`/`SetComponentObject`アクセサ群をアンマネージドな`struct IComponentData`へ変換し、内部に8バイトの`EntityId`を保持して暗黙的代入をサポートする`UnityObjectRef<T>`を用いて`UnityEngine.Object`への参照を保持する必要があります[^19]。`UnityEngine.Object`でも*blittable*でもないマネージドデータについては、開発者は`ScriptableObjectHost`ベーキングパターン（中間の`ScriptableObject`へマネージド値をベイクし`UnityObjectRef`を保持）を適用する必要があり[^19]、一方`UnityEngine.Component`を継承するCompanion Component向けには`GetComponentObject`を置き換える直接メソッド**`GetCompanion`**（6000.6.0b4から追加）が用意されています[^26]。同様に、すべてのマネージド`ISharedComponentData`はアンマネージドstructへ移行しAPI呼び出しから`Managed`接尾辞を削除する必要があります。共有struct内にマネージドフィールドが検出された場合、静的アナライザが**`EA0017`**警告を出します（`UNITY_DISABLE_MANAGED_SHARED_COMPONENT_WARNINGS`で一時抑制可能）[^19]。

Managed Components以外にも、`com.unity.entities` 6.6では一連のコア改善が実装されました。`PostLoadCommandBuffer`は非推奨となり`SceneSystem.LoadParameters.ImportEntity`へ移行（6.7 LTSでコンパイルエラー。アップグレードガイドでは`RequestSceneLoaded.ImportEntity`も指定）[^19]、`EntityCommandBuffer`の複数回再生モード（*multi-playback*）が非推奨化（6.7 LTSでコンパイルエラー。同時にECB上でのエンティティ生成操作が即座に利用可能な`Entity`を返すように変更）[^19]、旧**Entity Store V1**の完全削除[^19]、メモリチャンク充填率最適化のため`Child`バッファの内部容量（*internal capacity*）を8 → 0へ、`LinkedEntityGroup`を1 → 0へ削減、`EnabledMask.GetOptionalEnabledRef*()`を`GetEnabledRef*Optional()`へ改名、そしてJob内部で存在しないエンティティと存在しないコンポーネントを正確に区別できる`ComponentLookup.EntityExists` / `BufferLookup.EntityExists`が追加されました[^75]。

診断および検証の側面では、Entities 6.6に3つの実用ツールが追加されました。**`EntitySceneImporterDeterminismChecker.Check(path)`**はSubSceneを2回自動インポートして出力ハッシュを照合することで、パッチ肥大化の原因となる非決定的なBaker（`HashSet`/`Dictionary`の反復処理やセッションごとに変わる`EntityId`の保存など）を検出します[^19]。**`IDebugOnAdded`および`IDebugOnRemoved`**インターフェース群は、`EntityManager`とECB再生の双方で動作しReleaseビルドでは自動削除されるBurstコンパイル可能な静的コールバック（`static void OnAdded(Entity entity, in T component)`）を提供し、Unity 7.0で削除される`EntitiesJournaling`の代替となります[^6]。あわせて、Memory Profiler上の明確な割り当てラベル体系（`Entities`、`Collections`、`Entities Graphics`）およびSystemsウィンドウで`UpdateBefore`/`UpdateAfter`関係を直接表示する*Scheduling*列が追加されました[^19]。

### **6.2 デフォルトHierarchyウィンドウとUnity.Hierarchy名前空間における49件のコンパイルエラー**

6.5ではオプション扱いだった**次世代Hierarchyウィンドウ**がUnity 6.6で正式に**デフォルト**となり、大規模シーンでの優れたパフォーマンス、横スクロール、カスタム列を備えつつ、GameObject、World、Runtime Entities、SubScene（`t:LocalTransform`構文でのコンポーネントフィルタ対応）、およびUI Toolkit要素を同時に観察できるようになりました[^2]。独立していた*Window > Entities > Hierarchy*ウィンドウは非推奨となりました（Unity 7.0で完全削除）[^6]。

この標準化に伴い、`Unity.Hierarchy`名前空間内の**49個のAPI**（6.0から6.5まで警告状態だったもの）がUnity 6.6で**ハードなコンパイルエラー**へ引き上げられ、6.7 LTSで完全に除去される予定です[^15]。カスタムHierarchy拡張ツールは、以下のコアマッピング表に従って必ず更新する必要があります（あわせて、6.7 LTSへ上げた際にエラーとなる`HierarchyExtensions`および`HierarchyWindow.InitializingView` APIも事前に整理しておくべきです）[^15]。

| 影響を受けるクラス／構造体 | Unity 6.6でコンパイルエラーとなるAPI | 必須の代替API |
| :---- | :---- | :---- |
| `Hierarchy` | `RegisterNodeTypeHandler()`、`UnregisterNodeTypeHandler()` | `GetOrCreateNodeTypeHandler()`（`Unregister`は効果がないため削除）[^15]。 |
| `Hierarchy` | `GetAllNodeTypeHandlersBase*()`（3オーバーロード） | `EnumerateNodeTypeHandlersBase()`[^15]。 |
| `Hierarchy`、`HierarchyCommandList` | `SortChildren(in HierarchyNode, bool)` | `SortChildren(node)`または`SortChildrenRecursive(node)`[^15]。 |
| `HierarchyNodeTypeHandlerBase` | `Hierarchy`引数を取るコンストラクタ、`Dispose()`、`ChangesPending()`、`IntegrateChanges()` | 引数なしコンストラクタ、`IDisposable`の削除、`CommandList`へ直接コマンドをプッシュ[^15]。 |
| `HierarchyFlattenedNodeChildren`、`HierarchyViewNodesEnumerable` | 旧構造体型全体 | `HierarchyFlattenedChildrenEnumerable`および`HierarchyViewModelNodesEnumerable`[^15]。 |
| `HierarchyViewModel` | 分離されていた`*AllFlags` / `*AnyFlags`バリアント群全体（`HasAllFlags`、`HasAnyFlags`、`GetNodesWithAllFlags`、`EnumerateNodesWithoutAnyFlags`、`GetIndicesWith*`など）と`bool`を受け取る`Set`/`Clear`/`ToggleFlags` | 単一セットへ統合（`HasFlags`、`HasFlagsCount`、`DoesNotHaveFlags`、`GetNodesWithFlags`、`GetIndicesWithFlags`、`EnumerateNodesWithFlags`など）し、`*Recursive`を明示的に分離[^15]。 |

6.6ブランチの現場での安定性に関しては、コミュニティからコード生成された一部のGameObjectが新しいHierarchyウィンドウに一貫して表示されない**IN-153033**（暫定回避策：設定で*Use Legacy Hierarchy*オプションを再度有効化）[^69]、6000.6.0f1におけるAdvanced Search内の`t:`および`t=`フィルタ不具合[^47]、ならびに毎フレームのGC割り当てバグ**IN-153031**（`SimulationSystemGroup` → `SortSystems` → `GenerateMasterUpdateList`で112 B/frame）が報告されています[^69]。また、FMOD、Amplify、あるいは旧版のXR Interaction Toolkitなど多くの人気Asset Storeパッケージで、旧ブランチから6.6へ飛び級アップグレードした際にTreeView API変更や`int` → `EntityId`引数変更に関連するコンパイルエラーが発生しています[^69]。

### **6.3 ネットワークインフラの相互運用性（Unity Transport 6.6.0およびNetcode for Entities 6.6.0）**

ネットワークトランスポート層では、**`com.unity.transport` 6.6.0**がブリッジクラス**`NetworkTransportInterface`**（`Unity.Networking.Transport.NetcodeInterop`名前空間）を追加し、*Netcode for GameObjects*（NGO）向けに書かれた任意の`NetworkTransport`をUnity Transportの`NetworkDriver`内部にラップできるようになりました — これにより`INetworkStreamDriverConstructor`を通じてSteam、Epic、WebRTCなどのサードパーティ製トランスポート層を*Netcode for Entities*へ持ち込むことが可能です[^78]。同時に`INetworkInterface`から`unmanaged`制約が撤廃され、`WrapToUnmanaged`メソッドは非推奨となりました[^78]。もっとも、ネットワークアーキテクトはパフォーマンス上のトレードオフを明確に見極める必要があります。`NetworkTransport`はマネージドデータ型を用いてメインスレッド（*main thread*）上で完全に動作するため複雑な接続ハンドシェイク処理に向いている一方、Job SystemとBurstによるマルチスレッド処理を行う純粋な`INetworkInterface`は10人超の高同時接続システムにおいて引き続き優先選択肢となります[^79]。

**`com.unity.netcode` 6.6.0**（Netcode for Entities）については、*Single World*モードにおけるゴーストプレハブ用の補間スムージング（*interpolation smoothing*）機能に加え[^80]、チームはロジック破壊の恐れがある4つの挙動変更を確認する必要があります。サーバー側のゴースト生成記録が`BeginFrame` ECBから新しい`PresentationGroup` ECBへ移動したこと、`GhostAuthoringComponent`の内容が基底クラスへ移動したこと、スケーリング関数`GhostDistanceImportance`が`baseImportance`へ自動的に1000を掛けなくなったこと（`GhostSendSystem`が`GhostSystemConstants.ImportanceScalingMultiplier`を自動適用するため）、そして入力システムのティック記録を`NetworkTime.ServerTick`から`InputTargetTick`へ切り替え、`HostMigrationUtility`を`HostMigrationData`へ改名する必要があることです[^81]。なお、初期版6000.6.0f1～6000.6.2f1には`NetworkStreamReceiveSystem.cs`{: .filepath}の449行目における重大なリグレッション不具合**IN-150522**（`driverStore.Disconnect`ではなく`networkStreamDriver.Disconnect`を呼び出してしまい、driver 0のみ切断してクライアントへ切断メッセージを送信しない）が存在していましたが、この問題は**6000.6.3f1で修正済み**です[^82]。

## **7. UI Toolkitインフラ、2Dエコシステム、Graph Toolkit、およびオーディオ**

6.6のアップグレードにより、Unity 6.0から続いていたUI ToolkitのレガシーUI API移行期間は完全に終了し、同時にUIおよび2Dグラフィックスの双方に対する高度な計測ツール群が追加されます。

**UI Toolkit**では、2つの旧機構が**完全に削除され即座にコンパイルエラーとなります**。**`UxmlFactory`および`UxmlTraits`**に基づくレガシーなオーサリングワークフロー全体が削除されたため、すべてのカスタムコントロールをUnityのシリアライザに基づく`[UxmlElement]`および`[UxmlAttribute]`属性モデルへ移行する必要があります[^5]。同時に**`DefaultEventSystem.LegacyInputProcessor`**が削除され、`UIToolkitInputConfiguration.SetRuntimeInputBackend`の呼び出しはすべてコンパイルエラーとなります（もはや効果がなく代替も不要なため呼び出しごと削除すれば済みます）[^5]。機能拡張面では、UI Toolkit 6.6は2つの重要なインフラ機能を追加します。1つ目は**UIメッシュおよびUI Shader Graph向けのカスタム頂点データ（*Custom Vertex Data*）**で、`PanelSettings.extraVertexChannels`（ランタイム）または`IPanel.extraVertexChannels`（Editor）を通じて拡張頂点チャネル（`ExtraVertexChannels`：`TexCoord1`～`TexCoord3`、`Normal`、`Tangent`）を有効化でき、GPUメモリコストは**有効化したチャネル1つあたり1頂点につき+16バイト**です[^83]。開発者は`MeshGenerationContext.AllocateTempMesh(...)`で一時割り当てを行うか、Burst Jobsで生成したゼロコピーの`NativeSlice<T>`バッファを直接`UIMesh`へ渡して`DrawMesh(ref UIMesh, Texture)`で描画できます — 補助チャネルの長さが`UIMesh.vertices`と一致しない場合はドローコール全体が破棄される点、およびUI Shader Graph上ではNormal/Tangent/Bitangent Vectorノードを必ず**Object**空間に設定し**Vertex**ステージでのみ実行する（*Custom Interpolator*経由でFragmentへ渡す）必要があり、UV4～UV5は内部用に予約されている点に注意してください[^83]。2つ目は**新しいUI Toolkit Profilerモジュール**で、UIフレームコストを7つのフェーズチャート（Pick All、Bindings、Update Style、Update Layout、Update Animation、Prepare Render、Render Panels）へ分解し、パネルごとの詳細統計（Events、Hierarchy Changes、Panel Changes）を提供して**レンダリングバッチ分割の原因（*batch breaking reasons*）**を明示します[^33]。

**2Dエコシステム**では、URPに2D Lights向けの*Rendering Layer Masks*サポートが追加され、未使用の2Dライティングシェーダバリアントの自動削除、GPU Skinningを用いたSpriteのShadow Caster 2D経由での2Dシャドウ投影対応、輪郭に沿った**Delaunay subdivision**メッシュ分割アルゴリズムの追加、ソースファイル由来のスプライトデータ編集のデフォルトロック、そして3つの専用Profilerモジュール（**2D Animation**、**Tilemap**、**2D Graphics**）が追加されました[^2]。エディタ拡張層では、Unity 6.6により`ISupportsEditorTools`、`EditorToolContext`、`EditorTool`を通じて任意のカスタム`EditorWindow`へEditor Toolsを埋め込めるようになり[^6]、ツールバーに50件の選択履歴が追加され、インポータレベルで**Native Plug-ins用のDefine Constraints**がサポートされました[^6]。

**Graph Toolkit**をベースにした内製ツール開発チームは、**サイレントな破壊的変更**に特に注意する必要があります。`context.AddInputPort("name").Build()`や`AddOutputPort`で作成された型指定なしポートにおける`port.DataType`プロパティは、従来`null`を返していましたが、今後は**`typeof(Untyped)`**を返すようになります — 更新しなければ`port.DataType == null`を判定するすべての分岐でロジックが誤作動します[^33]。Graph Toolkitには同時に`Graph.IsConnectionAllowed()`、`IPortBuilder.WithCapacity`、USSによるノードUIカスタマイズ（`NodeAttribute.stylesheet`）、`GraphLogger`、および`INodeOption.TrySetValue`が追加されました[^33]。**Behavior**パッケージ（ビヘイビアAI）については、Unityが同パッケージを正式に**安定性維持のみのメンテナンスモード（*maintenance mode*）**へ移行しコミュニティ対応チームを縮小しました[^85]。特にBehavior 1.0.16バージョンでは、Editor上では正常に動作するビヘイビアグラフが`6.6.0b6`以降のビルドでは完全に動作しなくなるというフォーラムユーザー報告があり、アップグレード確定前に実機ビルドでの入念なテストが不可欠です[^86]。

**オーディオ**領域では、Unity 6.6が2次（9チャネル）および3次（16チャネル）Ambisonic空間音響のインポートをサポートしましたが、サードパーティ製または自前のデコーダ（*Ambisonic decoder plug-in*）が必要です[^6]。特筆すべき点として、最終パッチ**6000.6.12f1**（6000.2.15f1でも確認）におけるコミュニティのパフォーマンス計測報告によれば、音声再生完了後にアイドル状態となった`AudioSource`コンポーネントは — 特に`AudioMixerGroup`経由でルーティングされている場合 — 500音源のテストシナリオにおいて`AudioManager.Update`内で約**4 ms**の累積CPUコストを維持し続けます（Mixer非経由時は約0.3 ms）[^88]。`Stop()`の呼び出しや`clip = null`の代入ではこのコストは消えず、報告者が確認した有効な対処法は**`isPlaying == false`となった直後に`AudioSource`コンポーネントを無効化する**ことであり、これによりCPUコストが4 msから0.1 ms未満へと低下します[^88]。

## **8. マルチプラットフォームインフラ、パッケージングツールチェーン、およびDevOps CI/CDへの影響**

Unity 6.6へのアップグレードはターゲットプラットフォーム（*Target Platforms*）層において最も大きな変化をもたらし、なかでもAndroidグラフィックスハードウェア下限の引き上げ、Intel Mac撤退ロードマップの開始、および商用環境向けWebGPUの解禁が際立っています。

### **8.1 Androidプラットフォーム：OpenGL ES 3.1の厳格標準、ネイティブクラッシュ制約、およびツールチェーン**

Unity 6.6はAndroidプラットフォームに対して3つの直接的な破壊的変更を適用します。第一に、**OpenGL ES 3.0のサポートが完全に削除**され、最小要件が**OpenGL ES 3.1**へ引き上げられました。生成されるアプリマニフェストには`<uses-feature android:glEsVersion="0x00030001" />`が自動付与され、PlayerはES 3.0コンテキストを一切初期化しなくなります[^5]。ES 3.0のみに対応しVulkanを持たない端末（Unityの分析データによるとプレイヤーの約0.4%で、主に旧世代のAdreno 300 GPU搭載機）はGoogle Playでフィルタリングされ、アプリを実行できなくなります[^5]。`PlayerSettings.openGLRequireES31`プロパティは非推奨となり（getterは常に`true`を返し、setterは*no-op*、*warnings-as-errors*有効時はコンパイルエラー）、削除する必要があります[^5]。あわせて見落としがちなパフォーマンスの罠があります。*Require ES 3.1*オプションが**Use OpenGL ES 3.0 shaders**に置き換わりましたが（従来*Require ES 3.1*を有効にしていなかったアップグレードプロジェクトでは自動で有効化）、もしこのフラグを外して`SHADER_API_GLES30`キーワードから`SHADER_API_GLES31`へ切り替えると、**`MAX_VISIBLE_LIGHTS`の上限が16から32へ倍増**し、ミドルレンジおよびエントリー端末でフレームレート低下を引き起こす恐れがあります[^5]。

第二に、**LegacyおよびRoundアイコンのサポートが削除**され、Androidは**Adaptive Android icons**のみを受け付けるようになりました（警告を消すには*Player > Android > Icon*を開いて旧アイコンアセットを確認・整理する必要があります）[^5]。第三に、コマンドライン引数**`-androidChainedSignalHandlerBehavior`**のlegacyオプションが完全に廃止され、ネイティブコードクラッシュ（JNI境界のSIGSEGV）は`setjmp`/`longjmp`経由でJava Exceptionとしてラップされなくなり、旧引数を渡した場合はLogcatへエラーを出力したうえで自動的にデフォルト挙動へ切り替わります[^5]。これはネイティブクラッシュを捕捉するため`try`/`catch`を用いていた旧Javaコードを破損させますが、Google Play Console、Firebase Crashlytics、Bugsnag、およびUnity Cloud Diagnosticsにおけるマルチスレッドクラッシュシグナルの遮断問題を抜本的に解消します[^5]。あわせてAndroid 6.6では、Releaseビルド向けに**Profileable Shell**オプション（Android 10 / API 29以降のシェルツールおよびAndroid 11 / API 30以降のシステムサービスによる実環境に近いプロファイリングが可能。ストア公開前には無効化推奨）、ゲームパッドの振動（*gamepad rumble*）サポート、およびサードパーティプラグインの`.so`ライブラリがAndroid 15以降の**16 KB page size**標準ではなく4 KBアライメントである場合のビルド時警告が追加されました[^6]。

| Androidツールチェーン構成要素 | Unity 6.6（6000.6）標準サポートバージョン | 互換性および運用ノート |
| :---- | :---- | :---- |
| 最小／ターゲットAndroid OS | 最小 **Android 8.0 (API 26)**、ターゲット **API 35 & 36** 対応[^54] | Google Playは2026年8月31日より新規アップデートで最小API 36のターゲット指定を必須化（最長2026年11月1日まで猶予）[^9]。 |
| Gradle & Android Gradle Plugin (AGP) | **Gradle 9.1.0** & **AGP 9.0.0**[^91] | 6.5から継続。AGP 9.0.0は最大compile SDK 36.1まで検証済み[^91]。 |
| Android NDK & OpenJDK | **NDK r27c (27.2.12479018)** & **OpenJDK 17**[^54] | Unity 6000.0+系全体で統一[^93]。 |
| SDK Build / CLI / Platform Tools | Build Tools **36.0.0**、CLI Tools **16.0**（6.6.0–6.6.7）→ **21.0**（6.6.8+）、Platform Tools **36.0.0**（6.6.0–6.6.3）→ **37.0.1**（6.6.4+）[^93] | **6000.6.0f1でのAPI 37導入不具合：** API 37自動ダウンロード時に重複フォルダ`platforms\android-37.0-2`{: .filepath}が生成され`:unityLibrary:compileReleaseJavaWithJavac`タスクが失敗する。`android-37.0`と`android-37.0-2`を両方削除し、`sdkmanager.bat "platforms;android-37.0"`で再インストールして解消[^91]。 |

モバイルSDK層では、2026年後半に今回のアップグレードと並行して2つの重要なインフラ移行が発生しています。Googleは**2026年9月26日にEDM4Uを公式に非推奨化し、2026年10月26日にリポジトリをアーカイブ凍結**しました — スタジオはUPM経由でUnity公式パッケージ**External Dependency Manager（EDM 2.1.0）**へ段階的に移行すべきです（XMLファイル互換を維持し、Gradle/CocoaPods/Swift Package Managerをサポート、Pre-Gradle resolutionを廃止し`VersionHandler`を非推奨化）[^94]。同時に**Unity IAP 4は2026年6月8日にサポートを終了**しており、Unity 6.7 LTSではマニフェストのデフォルトが**IAP 5**（最小iOS 15+、Amazon App Storeはcustom storeフローへ移行、従来のWindows Store/UWP標準フローは廃止）へ切り替わります[^96]。

### **8.2 Appleエコシステム、Webプラットフォーム（WebGPU/Wasm64）、XR、およびサーバー／DevOpsインフラ**

**Appleエコシステム**では、Unity 6.6がmacOS向けUnity Editor、macOS Standalone Player（Universalオプションを含む）、およびiOS/tvOS `x86_64`・Universal Simulatorの3コンポーネントすべてにおいて**Intelチップ搭載Mac（`x86_64`）のサポートを公式に非推奨化**しました[^54]。Apple Silicon（M1以降）のサポートは一切変わりませんが、Intelアーキテクチャは**Unity 7.0で完全に削除**されるため、依然としてIntel Macノードを稼働させているCI/CDシステムはハードウェア置換計画を立てる必要があります[^18]。iOS/iPadOS/tvOS（Unity側の最小要件はOS 15+、Xcode 16+ — なおApple App Storeは2026年4月28日より**Xcode 26+**を必須化）向けには、Unity 6.6で**Swift Xcode Project Type**に属するネイティブプラグイン専用のPublic APIモジュールが追加されました（6.5–6.6では実験的扱い、6.7 LTSで本番標準に到達。Swift製プラグインはCリンケージをエクスポートするために`@_cdecl`を使用する必要があり、Swiftランタイムの埋め込みによりiOSアプリ容量がわずかに増加する点に注意）[^6]。

**Webプラットフォーム**では、Unity 6.6において**WebGPUが実験段階を卒業し標準の本番サポート状態へと昇格**しました[^6]。WebGL 2が引き続きデフォルトAPIですが、プロジェクトはGraphics APIリストの最上位にWebGPUを配置し（下位にWebGL 2をフォールバックとして保持）、WebGPU利用を許可するブラウザ／ハードウェアをきめ細かく制御する**WebGPU Device Filter asset**、ならびに旧ハードウェアで完全にWebGL 2へ落とすのではなくOpenGL ES 3.1 / D3D11上で自動ダウングレード動作させる**WebGPU Compatibility Mode**を組み合わせることができます[^104]。Compute Shadersにより、WebGPUはブラウザ上で直接GPU Resident Drawer、GPU Occlusion Culling、VFX Graph、STPアップスケーリング、APV、およびCompute Skinningを解放します[^104]。ただし、WebグラフィックスエンジニアはWebGPUの厳格な制約に合わせてコードを設計し直す必要があります。**同期GPUリードバック非対応**（`Texture2D.GetPixels`、`ComputeBuffer.GetData`、`CaptureScreenshot`は動作不可 — `AsyncGPUReadback`へ移行必須）、Async Compute、Dynamic Resolution、Cubemap Arrays、`RWBuffer`（`RWStructuredBuffer`を使用）、Wave Intrinsics、QuadShuffle、`Int64`、`Native16Bit`非対応、バリア命令に対する厳格なスレッド均一性解析（*strict uniformity analysis*）の適用、フラグメントシェーダの出力チャネル数が`RenderTexture`のチャネル数以上である必要、単一シェーダ内に同時バインド可能なテクスチャが最大16枚に制限（Terrainに大きな影響）、および無指向Baked GIのみのサポートといった制限があります[^106]。

WebGPUと並行して、Web 6.6では2つの大型アップグレードが追加されました。**WebAssembly64（Memory64）**はヒープ上限を**4 GBから16 GBへ**拡張し（WebAssembly 2023を自動有効化。コードサイズとランタイムコストが増えるためアプリが実際に4 GBを超える場合のみ有効化すべき。なお`Wasm32`は現時点でC#マルチスレッドではなくネイティブC/C++スレッドのみ対応）[^108]、**Progressive Asset Loading**は開始シーンのアセットのみを同期ロードし後続シーンをバックグラウンドで非同期ロードできるようにします（複数出力ファイルによる総サイズ肥大化を防ぐため*Compression Format*の有効化が必須であり、`LoadScene`ではなく`SceneManager.LoadSceneAsync`を使用）[^111]。

**XR**領域では、**Adaptive Performance**モジュールがOpenXRランタイム搭載デバイスに対応するようになり、**Meta Quest**ビルド構成にはライトのループ展開（*Light loop unroll*：URPで`Per Object Limit = 1`設定時）やカメラ投影クエリ最適化などの新たなシェーダ最適化が自動適用されます[^33]。**Meta Questにおける見落としやすいグラフィックスの罠**として、投影クエリ最適化はデフォルトで常にカメラが透視投影（*perspective*）を用いると仮定しているため、Questプロジェクトで**平行投影カメラ（*orthographic*）**を使用している場合はレンダリングずれを防ぐために*Project Settings > Graphics > Shader Build Settings > Keyword Declaration Overrides*で**`_META_QUEST_ORTHO_PROJ`**キーワードを手動有効化する必要があります[^112]。並行して、OculusXRはUnity 6.7 LTSで完全に削除されるため（6.5で既に非推奨化）、**Unity OpenXR: Meta**への移行を完了しておく必要があります[^113]。

最後に、**Linux、組み込みシステム、およびDevOps CI/CD**について：QNXプラットフォームにはIL2CPPオプションとウィンドウ管理拡張APIが追加されました[^6]。**Desktop Linux**では、Unity 6.6が公式にサポートするのは**Ubuntu 22.04およびUbuntu 24.04**（x64。Waylandは22.04でAMD、24.04でNvidiaドライバ≥550にも対応）のみです[^54]。より新しい**Ubuntu 26.04**上でEditor 6000.6.0f1を起動すると、OS側で2つの旧動的ライブラリABI — `libxml2.so.2`（26.04は`libxml2.so.16`を使用）と`libicu*.so.67`群（26.04はICU 78を使用） — が廃止されているため終了コード127で即座に終了します。OSに手を加えないローカル対処法は、4つの`.so`ファイル（`libxml2.so.2`、`libicuuc.so.67`、`libicudata.so.67`、`libicui18n.so.67`）を`Editor/Data/Tools/`{: .filepath}へコピーしたうえで`patchelf --set-rpath '$ORIGIN'`により内部RPATHを設定することです[^115]。**Unity DevOps Build Automation**パイプラインについては、2026年10月のWindows 11 22H2（非コンソール）、macOS Sonoma Silicon、およびXcode 15.4–16.1の廃止に続き、**2026年12月21日頃にV1 APIエンドポイントが完全削除**される予定であるため、V1 APIを呼び出しているすべての自動化スクリプトを早急に**V2 API**へ移行する必要があります[^101]。

## **9. パッチリスクマトリックス、推奨バージョン、および実践移行ロードマップ**

6000.6系列における現場での展開フィードバックを見ると、初期パッチと最終パッチの間で安定性に極めて明確な差があることがわかります。適切な中継パッチを選択することで、2026年9～12月のパッチ系列で解消された重大なリグレッション不具合を完全に回避できます。

### **9.1 6000.6.0f1～6000.6.12f1パッチ系列におけるリグレッション監査**

| バージョン／マイルストーン | 報告された不具合コード／リグレッション事象 | ステータスと実践的対処策 |
| :---- | :---- | :---- |
| 6000.6.0f1 | **GPU Resident Drawer**有効時の加算シーン読み込み（*additive scene loading*）で100%クラッシュ[^47]。 | **6000.6.2f1以降で修正済み**。6.6.0f1–6.6.1f1は使用不可[^47]。 |
| 6000.6.0f1 | **IN-150522**：`NetworkStreamReceiveSystem.cs`{: .filepath}の不具合によりdriver 0のみ切断され、Netcode for Entitiesで切断メッセージが欠落[^82]。 | **6000.6.3f1以降で修正済み**[^82]。 |
| 6000.6.0f1 | 旧`SerializableDictionary`クラスの競合に起因するとみられる`"The file 'MemoryStream' is corrupted!"`クラッシュが1プロジェクトで報告[^37]。 | 早期テストを実施。再現する場合はカスタム辞書をネイティブの`[SerializeField] Dictionary<TKey, TValue>`へ移行[^37]。 |
| 6000.6.0f1 | **IN-152935**（Input Systemの毎フレームGC）、**IN-153031**（`SimulationSystemGroup`で112 B/frame）、**IN-153033**（新Hierarchyが動的生成GameObjectを非表示化）、Advanced Searchの`t:`/`t=`フィルタ不具合、Android IL2CPP `--unsafe` CLIエラー[^47]。 | 最終パッチへアップグレード。IN-153033について動的オブジェクト生成密度の高いプロジェクトで遭遇した場合は暫定的に*Use Legacy Hierarchy*を有効化[^69]。 |
| 6000.6.6f1 | **IN-157894**：`GUIView.RepaintAll.PlayerLoopController`における深刻なリグレッションによりEditorで高いCPU負荷と大量のGC割り当てが発生[^47]。 | 6000.6.6f1は完全にスキップし、**6000.6.12f1**へ直接アップグレード。 |
| 6000.6.12f1（最終版、2026/12/03） | 多くの致命的バグを修正：Adreno GLESクラッシュ（`UUM-147815`）、Android 17折りたたみ端末の画面回転不具合（`UUM-152861`）、DX12 SRP BatcherのConstant Buffer解放クラッシュ（`UUM-159253`）、Burstのリンカ／ドメインリロード不具合（`UUM-161029`、`UUM-161724`、`UUM-162261`）、破損Libraryファイルによるクラッシュ（`UUM-160491`）[^3]。 | **6.6ブランチ内で使用すべき唯一のターゲット。** アイドル時の`AudioSource`無効化ノウハウ（`AudioManager.Update`での約4 ms CPU負荷リスク回避）およびFMOD、Amplify、Behavior 1.0.16などのプラグイン互換性は引き続き入念に検証が必要[^69]。 |

### **9.2 2026年12月時点のバージョンアーキテクチャ意思決定フレームワーク**

2026年12月13日現在のサポートライフサイクル状況に基づき、バージョンブランチ選択戦略は3つのプロジェクト状況ごとに切り分けられます。**Unity 6.5上で稼働中のプロジェクト**（2026年8月31日にサポート終了済みブランチ）は、直ちに**管理された2段階ロードマップ**でアップグレードを計画する必要があります。まず**6000.6.12f1**上で安定させて6.6の変更点を完全に解消し、その後6000.7.0f1の初期課題 — スクリプトコンパイル時間急増の報告、Project AuditorにおけるUnity Cloud接続の強制ステップ、uGUIの不具合、およびUpscaling FrameworkのXR未対応など — が2027年初頭のパッチ群で解消された段階で**Unity 6.7 LTS（6000.7.x）**へアップグレードを進めます（あわせて6.7 LTSにおけるWindows向けCランタイム`vcruntime140.dll`の動的リンク変更にも備えておきます）[^4]。

**Unity 6.3 LTS上で安定稼働している商用プロジェクト**については、6000.3.30f1ブランチが2027年12月まで標準サポート（Enterprise/Industry契約では2028年12月まで）を維持しているため急いで6.6を経由する必要はなく[^4]、チームは6.7 LTSが数回の安定化パッチを経た後に段階的移行を実施すれば十分です。反対に、**2027年以降のリリースを見据えて新規立ち上げするプロジェクト**は、サポート終了済みの6000.6ブランチへ長期定着するのではなく、**Unity 6.7 LTS**（Mono最後のLTSブランチでありUnity 7.0への標準ブリッジ）から直接開始すべきです[^4]。なお**Unity 7.0 Alpha（7000.0.0a23）**は、CoreCLR、C# 14、MSBuildの互換性評価用として独立したCI検証ブランチでのみ運用し、決して本番環境へ投入してはなりません[^9]。

### **9.3 Unity 6.5から6000.6.12f1への実践移行手順**

プロダクションパイプラインの停止時間を最小限に抑えるため、技術チームは独立したソースコードブランチ（*migration branch*）上で、以下の標準化された10ステップの順序に従ってアップグレードを実施すべきです。

1. **6.6 Editorを開く前に競合パッケージ依存をバックアップおよび整理：** `Packages/`{: .filepath}内の`com.unity.burst`のローカル／埋め込み（*embedded*）コピーをすべて削除します[^7]。Cinemachineのバージョンを確認し（Cinemachine 2を使用中でまだCinemachine 3へのデータ移行準備が整っていない場合は`manifest.json`{: .filepath}にCinemachine 2のローカルパスを固定）[^5]、サードパーティパッケージ（FMOD、Amplify、広告／分析SDK）をUnity 6.6対応版へ先行アップグレードするとともにGoogle EDM4UからUnity EDM 2.1.0への移行計画を立てます[^69]。
2. **6000.6.12f1でプロジェクトを開きファイルシステム変更を制御：** API Updaterの実行を承認し（CIバッチモード実行時は`-accept-apiupdate`を渡し、`UNITY_APIUPDATER_LOG_THRESHOLD=Info`を設定）[^118]、Terrainを使用するURP/HDRPプロジェクトでは`com.unity.modules.terrain`の再インストールを確認し[^5]、機能コードを修正する前に`AssetDatabase.ForceReserializeAssets()`を用いて改行なしYAML形式を標準化するクリーンな独立コミットを実行します[^5]。
3. **すべてのハードコンパイルエラー（*Compile Errors*）を完全に解消：** `UxmlFactory`/`UxmlTraits`を`[UxmlElement]`/`[UxmlAttribute]`へ移行し、`UIToolkitInputConfiguration.SetRuntimeInputBackend`呼び出しをすべて削除します[^5]。Rendering Debuggerパネルを`DebugState`/`DebugUIDrawer`から`ISerializedDebugDisplaySettings`と`DebugUI.Widget.Create()`へ切り替え[^5]、`Unity.Hierarchy`に属する49個のコンパイルエラーAPIをすべて更新し[^15]、`AssetDatabaseExperimental.OnDemandMode`および`PlayerSettings.openGLRequireES31`の呼び出しを削除します[^5]。
4. **Managed Code Variantの構成と`UAC0008`/`UAC0009`警告への対処：** Development/QA構成では`PlayerSettings.SetManagedCodeVariant`を**Checked**に設定し（Render Graph Viewer、Frame Debugger、Physicsチェックを復元）、商用リリース構成では**Release**を維持します[^5]。`UNITY_64`を`IntPtr.Size`へ置き換え、`DEVELOPMENT_BUILD`を`UNITY_ENABLE_CHECKS` / `UNITY_INCLUDE_INSTRUMENTATION` / `Debug.isDebugBuild`へ分割し、`CoreBuildData.developmentBuild`を`CoreBuildData.useDiagnosticChecks`に置換します[^5]。
5. **シリアライズ監査（`UAC1000`～`UAC1022`）とレガシー辞書の検証：** Unity 7.0でのハードコンパイルエラーを防ぐため新しいRoslyn警告をすべて精査・解消します[^18]。旧`SerializableDictionary`で不安定性や`MemoryStream`エラーを確認した場合は、ScriptableObjects → 系譜順のPrefabs → Scenesの順序でネイティブ`[SerializeField] Dictionary<TKey, TValue>`へ移行します[^37]。
6. **メッシュアセット、グラフィックス、およびシェーダパスの検証：** ビルド失敗を防ぐためParticle System Shape、Terrain Detail Mesh、Mesh Colliderで使用される全メッシュでRead/Write（必要に応じ*Collision Mesh Generation*も）を明示的に有効化し[^6]、従来Dynamic Batchingに頼っていたオブジェクトをSRP Batcher / GPU Resident Drawerへ置き換えます[^5]。Android上で`MAX_VISIBLE_LIGHTS`（16 → 32）によるGPUリグレッションを抑制するため*Use OpenGL ES 3.0 shaders*オプションを確認し[^5]、HLSL構文および`atan2(0,0)` / `round(0.5)`の差異を確認したうえで純粋なDX12 Build Profileに対してのみDXCを有効化し[^48]、Questプロジェクトで平行投影カメラを使用する場合は`_META_QUEST_ORTHO_PROJ`を有効化します[^112]。
7. **ECS/DOTSおよびGraph Toolkitツールの標準化（6.7 LTSを見据えた先行対応）：** Managed Componentsを`UnityObjectRef`/`GetCompanion`へ、`PostLoadCommandBuffer`を`ImportEntity`へ移行しECB multi-playbackを排除します（いずれも6.7 LTSでハードコンパイルエラーとなるため）[^19]。`EntitySceneImporterDeterminismChecker.Check()`でSubSceneの決定性を検証し[^19]、Graph Toolkit内のすべての`port.DataType == null`判定分岐を`typeof(Untyped)`へ修正します[^33]。
8. **コンテンツ配信とライティングの最適化：** ローカルAddressablesグループの**Content Directories**への移行を検証し（`Assets/`{: .filepath}フォルダ外にビルドし、`BuildPlayerProcessor.PrepareForBuild`経由で組み込み、コードストリッピング防止のため`BuildHistory`レポートを渡す）[^2]、Progressive CPU Lightmapperから**Unity Compute Light Baker**への移行を評価します（*Direct Sample Count*の調整とテスト基準画像の更新）[^18]。
9. **DevOps CI/CDパイプラインおよびビルドサーバー環境の更新：** CIキャッシュパスを`Library/Artifacts`{: .filepath}から**`Library/DataStore`**{: .filepath}へ変更し[^6]、毎回のビルド後に`Library/BuildHistory`{: .filepath}ディレクトリの収集と分析を組み込みます[^65]。Android上の非推奨フラグ`-androidChainedSignalHandlerBehavior` legacyおよびLegacy/Roundアイコンを削除し[^5]、2026年12月21日頃の期限前にUnity Build AutomationのすべてのV1 API呼び出しを**V2 API**へ移行し[^101]、LinuxビルドマシンをUbuntu 22.04/24.04に維持（Ubuntu 26.04での実行が避けられない場合は`patchelf`パッチを適用）するとともにIntel macOSビルドマシンの置き換え計画を立てます[^54]。
10. **実機上でのパフォーマンスリグレッション計測と検証：** `-log-memory-performance-stats`を付与してマルチスレッド負荷テストを実行し`mimalloc`と実RSSを照合し[^24]、Android Releaseで*Profileable Shell*を活用して実環境に近いパフォーマンスを計測し（Google Play提出前の無効化を忘れないこと）[^89]、アイドル状態の`AudioSource`が高いバックグラウンド負荷を維持しないよう`AudioManager.Update`のCPUコストを確認し[^88]、次段階のUnity 6.7 LTSへ進むためのベースラインとして*Build Analysis*に比較プロファイルを保存します[^2]。

---

## **参考文献**

[^1]: Quy Trình Chuyển Đổi Nền Tảng Từ Unity 6.4 Lên 6.5 Và Các Tác Động Cơ Sở Hạ Tầng (Long Gil Studio) - [https://devlog.longgilstudio.com/posts/migrating-from-unity-6-4-to-6-5-instanceid-to-entityid-and-infrastructure-impacts-ja/](https://devlog.longgilstudio.com/posts/migrating-from-unity-6-4-to-6-5-instanceid-to-entityid-and-infrastructure-impacts-ja/)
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

### 関連資料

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
