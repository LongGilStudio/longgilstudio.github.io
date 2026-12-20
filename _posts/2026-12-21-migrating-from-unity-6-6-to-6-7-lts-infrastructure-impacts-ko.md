---
title: "Unity 6.6에서 Unity 6.7 LTS로의 마이그레이션 및 인프라 영향 분석"
date: 2026-12-21 02:30:00 +0700
categories: [Game Development, Unity]
tags: [unity, unity6, unity67-lts, migration, urp, ecs, netcode, ui-toolkit, iap, devops]
description: "Unity 6.6에서 Unity 6.7 LTS(6000.7.1f1) 업그레이드에 대한 심층 기술 분석: 코어 패키지 통합, Package Security Policy, URP 17.7, Unified Upscaling, Surface Cache GI, ECS/Netcode 7.x, Windows 동적 CRT, IAP 5 및 회귀 감사."
lang: ko
translation_id: unity-6-6-to-6-7-lts-migration-infrastructure-impacts
---

2026년 12월 21일 기준으로 업데이트된 심층 기술 분석 보고서로, Unity 6.5에서 6.6(`6000.6.12f1`)으로 이어진 로드맵을 Mono 기반의 마지막 장기 지원(LTS) 릴리스인 Unity 6.7 LTS(`6000.7.0f1` 및 패치 `6000.7.1f1`)로 연결합니다.

| 지표 / 마일스톤 | 상태 (2026년 12월 21일) |
| :---- | :---- |
| `6000.7.1f1` | 최신 패치 (2026년 12월 17일) |
| 2028년 12월 9일 | 기본 지원 종료 (2029년 Enterprise) |
| `6000.6` EOL | 2026년 12월 9일부터 보안 지원 중단 |
| `7000.0.0b2` | Unity 7.0 Public Beta 진입 완료 |

Unity 6.5에서 6.6으로의 전환이 네이티브 메모리 할당자, 딕셔너리 직렬화 및 매니지드 코드 분리의 병목을 정리하는 경유지 역할을 했다면, **Unity 6.6(`6000.6.12f1`)에서 Unity 6.7 LTS(`6000.7`)**로의 도약은 생태계가 Unity 7.0의 CoreCLR 시대로 넘어가기 전에 Unity 6 세대 전체의 인프라를 최종 확정하는 분기점입니다[^1][^2]. 2026년 12월 4일 발표, 12월 9일 GA 빌드 `6000.7.0f1` 출시, 12월 17일 첫 패치 `6000.7.1f1` 배포를 거친 Unity 6.7 LTS는 Mono 가상 머신에서 Editor를 구동하는 마지막 LTS 브랜치이며, Personal/Pro 플랜은 2028년 12월 9일까지, Enterprise/Industry 플랜은 2029년 12월 9일까지 보안 패치 지원을 유지합니다[^3][^4][^2].

기술 계층에서 6.6→6.7 LTS 업그레이드는 다수의 구식 경고를 하드 컴파일 오류로 격상하는 것(예: Entities의 Managed Components 및 multi-playback ECB, 40개 이상의 `Unity.Hierarchy` API 완전 삭제, Playables Delay 제거, 25개 이상의 레거시 uGUI/TMP API 삭제, Android의 `com.unity3d.player` Java 내부 클래스 접근 잠금)에 그치지 않습니다[^5][^3]. 동시에 심층적인 인프라 전환을 수반합니다: Windows에서의 Visual C++ 런타임(`vcruntime140.dll`) 동적 링크, `PackageManager.policy` 패키지 보안 정책의 기본 강제, `com.unity.inputsystem`의 버전 고정 코어 패키지 전환과 반대로 Netcode for Entities를 코어에서 분리한 독립 패키지 **Unity Netcode 7.x**, **IAP 5**의 기본 번들링(마이그레이션되지 않은 IAP 4 프로젝트의 빌드 실패 유발), URP 17.7의 **Unified Upscaling Framework** 및 **Surface Cache GI** 도입, 그리고 정확히 2026년 12월 21일경 도래한 Unity DevOps Build Automation V1 API 종료가 모두 맞물려 있습니다[^5][^6][^7][^8].

그러나 2026년 12월 21일 기준의 현장 감사 데이터에 따르면 초기 안정성 지표에는 면밀히 통제해야 할 위험 요소가 적지 않습니다. 패치 `6000.7.1f1`이 API Updater에 의한 어셈블리 손상(`UUM-164419`)과 Content Directory 씬 메모리 누수(`UUM-161067`)를 제때 수정했지만, 6.7 브랜치에는 여전히 미수정된 중대 결함이 남아 있습니다: CI `-batchmode`에서 동작하지 않는 Accelerator V2(`UUM-165903`), Optimize Mesh Data 활성화 시 Addressables가 메시 정점 데이터를 제거하는 문제(`UUM-167223`), Content Directory에서 크래시 리포트 없이 Editor가 종료되는 현상(`UUM-166252`), 단일 스크립트 컴파일 시간 급증 및 에셋 임포터 멈춤 보고, 그리고 **Unified Upscaling Framework의 XR 미지원**(`IN-162564`)이라는 치명적인 회귀가 그것입니다[^4][^9]. 따라서 현재 `6000.6.12f1`(2026년 12월 9일 지원 종료)에 머무는 스튜디오에 대한 전략적 권고는 **즉시 `6000.7.1f1`에서 파일럿 브랜치를 시작해 모든 호환성 변경 사항을 선제 해소하되, 전사 프로덕션 전환은 `6000.7.2f1+`(2027년 1분기)까지 대기하는 것**입니다. 다만 업스케일링에 의존하는 PCVR/XR 프로젝트는 계속 Unity 6.3 LTS에 잔류하는 것이 바람직합니다[^2][^9].

## **1. 지원 라이프사이클, 코어 패키지 통합 및 패키지 보안 정책**

Unity의 제품 라이프사이클 지형은 2026년 12월 중순 단 2주 만에 중대한 전환점을 맞았습니다. 6.5→6.6 전환 보고서가 작성된 2026년 12월 13~15일 당시만 해도 Unity 7.0은 Public Alpha(`7000.0.0a23`) 단계였고 Unity 6.7 LTS는 첫 빌드 `6000.7.0f1`이 막 출시된 상태였습니다. 2026년 12월 21일 현재 **Unity 7.0은 공식적으로 Public Beta에 진입**하여 `7000.0.0b1`(12월 14일) 및 `7000.0.0b2`(12월 17일)가 배포되었으며, 2027년 초 정식 출시를 목표로 Mono Editor와 데스크톱/Android의 Mono Player를 완전히 제거하고 순수 CoreCLR, .NET 10, C# 14 기반으로 전환할 예정입니다[^10][^11][^1]. 이와 동시에 Unity 6.6(`6000.6.12f1`)의 보안 지원이 2026년 12월 9일부로 종료되면서, Unity 6.7 LTS는 6.3 LTS를 이미 넘어선 프로젝트가 선택할 수 있는 유일한 장기 안착 지점이 되었습니다[^2].

![2024년부터 2030년까지 Unity 브랜치별 지원 라이프사이클을 비교한 간트 차트](/assets/img/posts/2026-12-21/unity-6-7-lts-support-lifecycle-gantt-en.png){: .shadow .rounded-10 }
_그림 1: Unity 6.7 LTS는 Mono 지원 수명을 2029년 말까지 연장하는 반면 6.6 브랜치는 보안 지원이 종료되었습니다. 2026년 12월 21일 기준 릴리스 마일스톤 및 보안 지원 약정 현황[^2][^4][^11]._

### **1.1 코어 패키지 통합(Core Consolidation)과 Netcode의 역방향 분리**

Unity 6.7 LTS는 6.6에서 이연되었던 코어 패키지 통합 항목들을 마무리하는 동시에, 멀티플레이어 네트워킹 영역에서는 정반대 방향의 주목할 만한 아키텍처 조정을 단행했습니다. 프로젝트를 6.6에서 6.7로 업그레이드할 때 팀은 아래 핵심 패키지 그룹에 대해 `Packages/manifest.json`{: .filepath} 내 의존성 관리 방식을 즉시 갱신해야 합니다:

| 패키지 / 모듈 | Unity 6.7 LTS의 구조 변경 | 인프라 영향 및 대응 조치 |
| :---- | :---- | :---- |
| `com.unity.inputsystem` | Editor와 함께 번들되는 **버전 고정 코어 패키지(Core Package)**로 전환[^3][^12]. | Editor 버전과 독립적으로 Input System을 업그레이드할 수 없음(레지스트리/GitHub `1.20.x` 브랜치는 Unity ≤ 6.6 대상 버그 수정만 유지). 템플릿 기반 프로젝트에는 기본 포함되나, 빈 프로젝트(Empty)는 Package Manager에서 직접 설치해야 함[^12][^13]. |
| `com.unity.collections` | `ManagedKernelModule` 커널 모듈로 편입; UPM 패키지는 *typeforwarders*만 유지[^3]. | `UNITY_DOTS_DEBUG` 심볼이 더 이상 Player에서 `Native*` 및 `Unsafe*`의 추가 안전 검사를 제어하지 않음(Entities 내부 다수 검사에만 유효). Managed Code Variant의 Checked 또는 Debug 변형으로 전환해야 함[^3]. |
| `com.unity.charactercontroller` | Editor 버전에 동기화되는 코어 패키지로 직접 내장[^3][^14]. | 기존에 개별 패키지를 사용 중이었다면 `manifest.json`{: .filepath}의 수동 버전 고정을 제거하고 Editor 6.7 LTS 라이프사이클에 맞춰 동기화[^14]. |
| Netcode for Entities (`com.unity.netcode`) | **코어에서 역방향 분리**, `7.0.0`부터 독립 패키지로 복귀(`7.2.0`에서 Unity Netcode로 리브랜딩)[^3][^6]. | Core Consolidation 추세와 반대로, Editor 주기와 무관하게 Netcode 업데이트를 빠르게 수신 가능(현재 `7.2.0`/`7.3.0` 출시). 단, 네임스페이스 및 `NetcodeWorld` 호환성 파괴 변경을 감수해야 함[^6][^15]. |
| 신규 및 지원 중단(Deprecated) 패키지 | `com.unity.external-dependency-manager@2.2.0`, `com.unity.pipeline@1.0.1`, 통합 Localization & Smart Strings 모듈 추가; `com.unity.analytics`, `com.unity.connect.share`, Oculus XR 지원 중단[^3]. | `com.unity.analytics`에서 `com.unity.services.analytics`로 전환; WebGL Publisher를 Web Build Profile의 *Publish to Play*로 대체; 3D URP 기본 템플릿에서 Visual Scripting을 제거하여 Editor 기동 속도 개선[^3]. |

### **1.2 Unity Core Standards에 따른 패키지 보안 정책(Package Security Settings)**

Unity 6.6이 `.unitypackage` 파일과 `.tgz` UPM 패키지의 디지털 서명을 허용하는 수준에 머물렀다면, Unity 6.7 LTS는 `ProjectSettings/PackageManager.policy`{: .filepath} 파일(프로젝트를 처음 열 때 자동 생성되며 버전 관리 시스템에 반드시 커밋해야 함)을 통해 **프로젝트 수준의 패키지 보안 강제 정책**을 공식 활성화합니다[^5][^16]. 이 시스템은 세 가지 기준으로 모든 패키지를 평가합니다: 서명 상태(유효, 무효, 누락), 서명 조직, 그리고 설치 출처(Unity 레지스트리, 스코프드 레지스트리, Asset Store, 로컬 tarball 또는 이름 기반 설치)[^17].

*Edit > Project Settings > Package Manager*의 기본 설정은 신규 프로젝트와 6.7 업그레이드 프로젝트 모두에 적용되는 **"Accept packages from Unity, Asset Store, or my organizations"**로, 유효한 서명이 없거나 외부 조직 출처인 모든 신규 패키지를 차단합니다[^16][^17]. 6.6에서 업그레이드한 프로젝트의 경우 기존에 설치된 패키지는 즉시 제거되지 않지만 Editor를 열 때 경고 플래그가 표시되며, 차단 정책은 업그레이드 이후 새로 추가하는 패키지에만 적용됩니다[^17]. 완화된 두 가지 옵션은 *Accept all signed packages*(외부 조직의 서명된 패키지에 대해 "Install Anyway" 경고 표시, 미서명 패키지는 계속 차단) 및 *Accept any package*(테스트 전용 권장)입니다[^17]. 엔터프라이즈 및 CI 인프라를 위해 Unity 6.7은 `-packageSecurityPolicy` CLI 인자, Git 출처 패키지 서명을 위한 `upmSign` 플래그, 폐쇄망용 *Closed Network* 옵션(`6000.7.1f1` 패치에서는 폐쇄망에서 미서명 UPM 패키지 내보내기 허용)을 추가했으며, Windows Smart App Control 차단을 방지하기 위해 Windows Editor 내 모든 소스/애널라이저 DLL의 디지털 서명을 완료했습니다(`UUM-162390`, `UUM-163628`)[^3][^4].

## **2. 런타임 아키텍처, C# 컴파일, 직렬화 및 Project Auditor**

Unity 6.7 LTS는 프로덕션 중인 상용 프로젝트의 안정성을 보장하기 위해 Editor에 **.NET Standard 2.1 API 표면과 C# 9을 갖춘 Mono** 기반을 그대로 유지하지만, 동시에 Unity 7.0으로의 전환 인프라를 깊숙이 내장했습니다[^3][^18]. `6000.7.0f1`은 Editor에 동봉된 .NET SDK를 **.NET 10**으로 업그레이드하고(구형 `NetCoreRuntime` 제거, Bug Reporter를 `.NET 10.0.14`로 상향), Project Settings에 **MSBuild script compilation pipeline** 옵션을 추가했으며, **.NET 10.0.15** 런타임(보안 취약점 4건 `CVE-2026-50524`, `CVE-2026-50528`, `CVE-2026-57108`, `CVE-2026-62901` 패치 완료) 위에서 동작하는 Windows, macOS, Linux용 **CoreCLR Player** 실험적 빌드와 .NET 10 BCL 기반의 실험적 iOS IL2CPP 옵션을 개방했습니다[^3]. 작지만 자동화 테스트에 매우 유용한 개선점으로, 이제 Editor와 Player 바이너리 모두 `UnityScriptingBackend`(`IL2CPP`, `CoreCLR` 또는 `Mono`)라는 C 심볼을 기본 내보내기(export)하므로 CI 스크립트에서 `nm`이나 `dumpbin /exports`만으로 백엔드를 정확히 검증할 수 있습니다[^14].

컴파일 라이프사이클 관리 측면에서 **Fast Enter Play Mode (Reload Scene Only)** 모드는 `-createProject` CLI, 스크립트 코드로 생성된 프로젝트 또는 `EditorSettings.asset`{: .filepath}이 누락된 프로젝트까지 기본 적용 범위가 확대되었습니다(6.6에서 업그레이드한 프로젝트는 기존 설정 유지)[^3]. 전처리기 심볼 `UNITY_64`와 `DEVELOPMENT_BUILD`는 팀이 **Managed Code Variants**(Debug, Checked, Instrumented, Release)로 완전히 전환할 수 있도록 6.7 LTS에서도 계속 구식(deprecated) 상태로 유지된 후, **Unity 7.0 Beta에서 정의가 완전히 중단**됩니다(`7000.0.0b1`은 동시에 `BuildOptions.ForceEnableAssertions`, `ScriptCompilationOptions.DevelopmentBuild`, `ContentBuildFlags.DevelopmentBuild`를 완전 제거하고 `CoreBuildData.developmentBuild`를 하드 컴파일 오류로 격상함)[^19][^10].

### **2.1 Dictionary 직렬화 제약 완화 및 Unity Linker 업그레이드**

`Dictionary<TKey, TValue>` 네이티브 직렬화 시스템(`[SerializeField]` 필수 및 딕셔너리 필드 자체에 `[SerializeReference]` 직접 사용 금지 정책은 유지)은 Unity 6.7 LTS에서 가치 있는 아키텍처 개선을 받았습니다: **키(Key)와 struct 타입 값(Value) 내부의 `[SerializeReference]` 금지 해제**가 바로 그것입니다[^20][^3]. Unity 6.6에서는 키로 사용되는 struct나 class가 다형성 `[SerializeReference]` 필드를 포함하면 `UAC1019`/`UAC1020` 오류가 발생했으나, Unity 6.7에서는 class/struct 키와 struct 값 모두 직접 또는 상속 그래프에 중첩된 `[SerializeReference]`를 포함할 수 있습니다[^3]. 딕셔너리 Inspector에는 중복 키로 무시된 항목을 선택하는 *Select First* / *Select All* 버튼이 추가되었고(`UUM-151199`), 일반 직렬화기에서는 다중 객체 `[SerializeReference]` 리스트 순서 변경 시 크래시(`UUM-161455`), 깊이 중첩된 체인에서의 스택 오버플로(`UUM-159032`), 그리고 `6000.7.1f1`에서 struct↔class 타입 변경 시 발생하는 `EditorJsonUtility.FromJsonOverwrite` 크래시가 수정되었습니다[^3][^4]. Unity Linker(Code Stripping) 측면에서는 6.7부터 `link.xml`{: .filepath}과 동일한 규칙으로 `link.attributes.xml`{: .filepath} 및 `link.substitutions.xml`{: .filepath}을 자동 스캔하도록 보강되었습니다(`UUM-161610`)[^3].

### **2.2 Project Auditor 6.7: CoreCLR 브리지, URP 마법사 및 API 변경**

Project Auditor는 Unity 6.7 LTS의 공식 마이그레이션 감사 허브로 홈 화면이 재설계되었으며, **Migrate to CoreCLR** 뷰(Unity 7.0 진입 전 Mono 의존 동작의 심각도 분류), **Migrate to URP** 마법사, 온라인 패키지 버전 데이터베이스(`UUM-162500`), Issue ID 기반 경고 숨기기, `List` 비교 연산 내 struct 박싱(boxing) 검출 기능을 추가했습니다[^3][^1]. 커스텀 감사 규칙을 작성하는 팀은 두 가지 호환성 파괴 사항을 업데이트해야 합니다: `com.unity.project-auditor-rules` 패키지를 최소 **2.0.0**으로 올려야 하며(수동 Roslyn 켜기/끄기 옵션 제거), `IssueCategory.FirstCustomCategory` 열거형 값이 삭제되었습니다(`IssueCategoryExtensions`의 정적 필드로 이동)[^3]. 패치 `6000.7.1f1`은 또한 MSBuild와 `csc.rsp`{: .filepath}의 `-warnaserror+`를 함께 켰을 때 Project Auditor가 컴파일러 경고를 오류로 오인하던 버그(`UUM-163174`)를 수정하고, `VisualEffectAssets`에 대한 메시 Read/Write 플래그 검사를 추가했습니다(`UUM-161609`)[^4].

## **3. 그래픽스 파이프라인 개편: URP/HDRP 17.7, Unified Upscaling Framework 및 조명**

URP를 중심으로 한 그래픽스 파이프라인 통합 전략은 Unity 6.7 LTS(URP/HDRP 17.7)에서 Unity 6 시리즈 최대 폭의 도약을 이뤘습니다. **Built-in Render Pipeline(BiRP)**은 6.5에서 이미 지원 중단(deprecated)되었음에도 Unity 6.7 LTS 전체 수명 주기 동안 유지보수 및 버그 수정 지원이 보장됩니다(완전 제거 시점은 아직 확정되지 않았으며 커뮤니티 피드백에 따라 결정). 한편 **HDRP 17.7**은 안정화 모드를 유지하며 Nintendo Switch 2 지원에 집중합니다[^21][^22]. BiRP에서 URP로 마이그레이션할 때의 조명 장벽을 해소하기 위해 Unity 6.7은 *Project Settings > Graphics > URP > Lighting*에 전역 설정 **Light Falloff Mode = Quadratic**을 추가하여, 씬 전체를 다시 라이팅하지 않고도 실시간 및 베이크된 Point/Spot Light의 감쇠 곡선을 BiRP와 일치시킬 수 있게 했습니다[^14][^23].

이와 동시에 6.7 업그레이드 문서는 다섯 가지 주요 그래픽스 항목을 공식 구식화/비활성화했습니다: `PlayerSettings.gpuSkinning`이 지원 중단되어 `PlayerSettings.meshDeformation`(`MeshDeformation.CPU` 또는 `MeshDeformation.GPUBatched`)으로 대체되었고, **Baked Occlusion Culling**은 신규 프로젝트에서 숨김 처리되었으며(업그레이드 프로젝트는 기존 데이터 유지), **Enlighten Realtime GI**는 마지막 지원 버전에 진입해 `DynamicGI`, `LightingSettings.realtimeGI`, `UpdateGIMaterials`에 컴파일러 경고가 표시됩니다. 또한 **Surface Shaders**가 공식 구식(deprecated)으로 지정되었고, Surface Cache GI와의 호환성을 위해 모든 신규 URP/HDRP 프로젝트에서 **Static Batching**이 기본 비활성화되었습니다[^5][^3]. 팀은 URP의 π-normalization 조명 보정 패치, 16/32비트 섀도 맵 깊이 전환, PCSS, Persistent Constant Buffer 및 Progressive CPU Lightmapper 완전 삭제 등 **Unity 7.0 Beta** 전용 기능(6.7 LTS 미포함)을 명확히 구분해야 합니다[^24].

### **3.1 URP 17.7 핵심 기능 혁신, Shader Graph 및 Dynamic Branching**

URP 17.7은 여섯 가지 핵심 업그레이드를 통해 HDRP와의 화질 격차를 크게 좁혔습니다: Deferred 및 Deferred+(XR 포함) 경로로 확장되어 G-buffer와 라이팅 패스를 온칩 메모리에 유지하는 **Tile-Only Mode**, Renderer Feature 및 Volume override로 통합된 **Screen Space Reflections(SSR)**, 신규 기본 AO 알고리즘으로 승격된 **Ground Truth Ambient Occlusion(GTAO)**(컴퓨트 셰이더 경로 및 래스터 폴백과 함께 Volume override로 설정 이전), **AgX Tone Mapping**, HDR > 1 클리핑 없이 HDRP에서 작성한 조명을 직접 이전할 수 있는 **Fixed Exposure**, 그리고 신규 프로젝트의 그림자 기본값인 **Slope-Scale Depth Bias**입니다[^14]. 이와 함께 URP는 Camera Culling Mask와 Renderer Layer Mask의 교집합이 비어 있을 때 섀도 패스/프리패스를 자동 생략하여 CPU 부하를 줄였고, Render Graph 감사를 자동화하는 Unity CLI 명령어 `unity command render_graph`를 추가했으며, Android 및 Windows용 Vulkan 대상 **Unity Graphics Kernel(UGK)** 초기 실험 기능을 선보였습니다[^14][^23].

셰이더 컴파일 계층에서 **DXC**는 여전히 **Windows + DirectX 12**에서만 프로덕션 수준을 충족합니다(Vulkan과 Metal은 실험 상태이며, DX11과 DX12를 동시에 활성화하면 FXC + DXC 이중 컴파일이 계속 발생함)[^25]. 빌드 인프라에 가장 뚜렷한 효과를 주는 변화는 URP의 **Dynamic Branching** 확장(라이트맵, 그림자, 노멀 맵 추가 지원)과 Graphics Settings/Build Profiles의 전역 **Fast Build** 토글입니다. 이를 통해 키워드를 동적 분기로 자동 전환하여 클린 빌드 시간을 **30%에서 70%**까지 단축할 수 있습니다(Unity 내부 URP 테스트 프로젝트에서는 변형 수가 약 65,000개에서 약 20,000개로 줄어들며 빌드 시간이 43분에서 18분으로 감소; 단, 타깃 디바이스에서 소폭의 GPU 런타임 비용 재측정 필요)[^14][^24]. Shader Graph는 수동 ShaderLab 작성 없이 Graph Inspector에서 바로 Override Stencil, Override Depth, Write Color를 지원하며, **GPU Resident Drawer(GRD)** 분석 체계에는 Profiler Rendering 모듈, Frame Debugger의 `GRD Exclusion Cause` 속성, Rendering Debugger의 *Batching Type* 색상 오버레이, Rendering Statistics 직접 통계의 4계층 툴킷이 추가되었습니다[^14].

![Unity 6.7 LTS에서 공개된 비용 절감률을 비교하는 가로 막대 차트](/assets/img/posts/2026-12-21/unity-6-7-lts-build-memory-reductions-en.png){: .shadow .rounded-10 }
_그림 2: Dynamic Branching 및 코어 최적화로 Unity 6.7 LTS에서 빌드 시간, 용량, 메모리 비용을 28.5%~70% 절감했습니다. Unity가 6.7 LTS용으로 공개한 내부 측정치 종합: URP 셰이더 변형 수(~65,000 → ~20,000)와 빌드 시간(43분 → 18분)은 내부 테스트 프로젝트 기준, UI Toolkit은 Windows Editor에서 Unity 6.3 대비, Web은 다수 모바일 기기 평균치(LTO 미적용 시 프레임 시간 +5.25%, LTO 적용 시 +6.19%) 기준[^14][^26][^24]._

### **3.2 Unified Upscaling Framework(IUpscaler)와 치명적인 XR 병목**

Unity 6.7 LTS에서 가장 기대를 모았던 추가 기능 중 하나는 SRP Core 내부에 자리 잡은 **Unified Upscaling Framework**로, 모든 업스케일러를 단일 인터페이스 `IUpscaler`와 **Upscaler Priority List**로 표준화합니다[^27]. 파이프라인별 개별 연동 코드를 작성할 필요 없이 *Package Manager > Built-in*에서 업스케일러 패키지를 설치하고 우선순위(예: DLSS 4.5 → FSR 3/4 → MetalFX → STP)를 지정하기만 하면, 런타임에 엔진이 하드웨어와 호환되는 첫 번째 업스케일러를 자동 선택하거나 플레이어가 설정 UI에서 직접 고르게 할 수 있습니다[^27][^21]. 다만 공식 문서 간에 작은 불일치가 존재합니다: 해상도 스케일 참조 표에는 DLSS 4 Super Resolution으로 기재된 반면 *What's New 6.7* 및 발표 블로그에는 DLSS 4.5로 표기되어 있습니다(또한 커뮤니티 댓글에서 언급된 Intel XeSS는 아직 공식 지원 표에 포함되지 않음)[^21][^14][^27].

> **PCVR / XR 프로젝트 대상 치명적 경고:** Unity 6.7 LTS의 Unified Upscaling Framework는 **XR을 지원하지 않습니다**. XR 디바이스용 URP 6.7에서 업스케일링을 활성화하면 오른쪽 눈이 렌더링되지 않으며, Unity QA 팀은 해당 버그 리포트를 *"by design"* 사유로 종결했습니다(후속 추적 ID `IN-162564`)[^9]. 이러한 아키텍처 변경으로 인해 내장 STP(6.3 URP에서는 정상 동작)뿐만 아니라 TND Upscaler 같은 Asset Store 서드파티 업스케일러 패키지까지 모두 작동하지 않게 되었습니다[^9]. 또한 새 프레임워크는 현재 **Frame Generation을 지원하지 않으며**, **빌드 시 미사용 업스케일러 패키지를 자동 스트리핑하지 않으므로**(용량 절감을 위해 직접 패키지 제거 필요) STP는 여전히 Dynamic Resolution과 호환되지 않습니다[^27][^21].
{: .prompt-danger }

### **3.3 Surface Cache GI, Unity Compute Light Baker 및 Denoiser 상태**

지원 중단된 Enlighten Realtime GI를 단계적으로 대체하기 위해 URP 6.7 LTS는 컴퓨트 셰이더 기반 실시간 확산 간접광 솔루션인 **Surface Cache GI**(지원 시 Hardware Ray Tracing 자동 활용)를 도입했습니다[^28]. Surface Cache GI를 활성화하려면 네 가지 필수 조건이 충족되어야 합니다: 해당 Renderer Feature 및 Volume override 추가, **Static Batching 비활성화**, 그리고 Graphics Settings에서 `Default Mesh Buffer Target = Raw` 설정(메시별 CPU Read/Write를 켜지 않고도 컴퓨트 셰이더가 GPU 버퍼를 읽도록 허용)[^28][^14]. 그러나 이 기술은 상당한 VRAM을 소비하고 알파 클리핑을 무시하며(나뭇잎이 불투명 블록처럼 빛을 차단하고 반사), Reflection Probes에 반영되지 않으며, 초기 URP `17.7.0`에서 무제한 VRAM 증가(24 GB RTX 3090에서 최대 72 GB)로 인한 `D3D12` 크래시 사례가 보고되었습니다[^28][^29]. 한편 `6000.7.1f1`에서는 단면 지오메트리 아래에 어두운 반점이 생기던 Surface Cache GI 버그(`UUM-163517`)가 수정되었습니다[^4].

베이크 라이팅의 경우 **Unity Compute Light Baker**는 opt-in 상태(URP/HDRP 전용)를 유지하며 세 가지 제약이 남아 있습니다: 컴퓨트 에뮬레이션 모드에서 Progressive GPU보다 속도가 느림, 멀티 GPU 환경에서 특정 GPU 지정 불가, 인터랙티브 프리뷰 미지원[^30]. **Progressive CPU Lightmapper**는 계속 구식(deprecated) 라벨이 유지되며(Unity 7.0에서 완전 제거), 새로운 **Runtime Light Probes API**를 통해 절차적 생성 월드에서 런타임 코드만으로 `LightProbes`를 생성하고 등록할 수 있습니다[^14][^23]. 디노이저의 경우 6.5에서 이어진 일부 문서 페이지에 OptiX가 6.7에서 삭제된다고 적혀 있었으나, 공식 `6000.7` API 대조 결과 `LightingSettings.DenoiserType.Optix`는 **여전히 구식(obsolete) 상태로 존재**하며 Unity 7.0에서 완전히 제거될 예정이므로 OpenImage Denoiser(OIDN)로 조기 전환하는 것이 권장됩니다[^31][^32].

## **4. ECS/DOTS 6.7, Unity.Hierarchy API 대거 제거 및 Unity Netcode 7.x 아키텍처**

DOTS 내 매니지드 컴포넌트에 경고만 출력했던 6.5→6.6 전환과 달리, Unity 6.7 LTS는 `com.unity.entities` 및 `Unity.Hierarchy`의 수많은 레거시 아키텍처 패턴을 **완전히 절단**하는 시점이며, 지난 3년간 Unity 네트워킹 생태계 최대 규모의 재편이 함께 진행되었습니다[^5][^6]. 6.7 출시 직후 커뮤니티와 Unity 직원을 통해 확인된 중요한 정정 사항이 있습니다: 발표 블로그 초안에 잠시 등장했던 *"ECS for All — 이제 모든 GameObject가 Entity다"*라는 슬로건은 아직 6.7 LTS에 준비되지 않아 **철회**되었습니다[^26][^33].

### **4.1 Entities 6.7.0: Managed Components, ECB, PostLoad의 하드 컴파일 오류**

6.6에서 구식으로 표시되었던 **Managed Components**(`IComponentData` 클래스) 읽기/쓰기 API 그룹 전체가 `com.unity.entities` `6.7.0`에서 공식적으로 **하드 컴파일 오류**로 격상되었습니다[^34]. 컴파일러와 소스 제너레이터는 세 가지 오류 코드로 빌드를 차단합니다: `CS0619`(`EntityManager.GetComponentObject`, `GetSharedComponentManaged`, `Baker.AddComponentObject`, `SystemAPI.ManagedAPI` 호출 시), `CS8377`(`SystemAPI.Query<T>`처럼 unmanaged를 요구하는 제네릭 API에 매니지드 타입 전달 시), 그리고 `SGJE0025`(`IJobEntity`의 `Execute` 파라미터에 매니지드 컴포넌트 포함 시)[^34]. 단, 매니지드 필드를 포함한 struct 형태의 `ISharedComponentData`는 임시로 경고 `EA0017` 수준에 머뭅니다[^34]. 모든 `UnityEngine.Object` 참조는 `UnityObjectRef<T>`로, SubScene 엔티티는 비관리 컴포넌트 `SubSceneReference`(`SubSceneReference.SubScene.Value`로 접근)로, 컴패니언 컴포넌트(Light, AudioSource)는 메인 스레드에서의 `EntityManager.GetCompanion<T>`로 전환해야 합니다[^5][^34].

다른 세 가지 Entities 항목도 하드 컴파일 오류로 전환되었습니다: `EntityCommandBuffer`의 다중 재생 모드(`PlaybackPolicy.MultiPlayback`)가 제거되어 재생할 때마다 새 ECB를 기록해야 하며, `PostLoadCommandBuffer`는 `SceneSystem.LoadParameters` 또는 `RequestSceneLoaded.ImportEntity`의 `ImportEntity` 필드로 대체되었고, `SubScene.HierarchyColor`가 삭제되었습니다[^5][^34]. 또한 Entity 메모리 정렬이 8바이트로 변경되면서 Entities 직렬화 파일 포맷 버전 `CurrentFileFormatVersion`이 상향되어, 6.7에서 프로젝트를 연 후 **전체 SubScene 캐시를 재구축**해야 합니다[^3]. 도구 업그레이드 측면에서는 6.7에서 Scene View 엔티티 포커싱 단축키 `F`와 `id=` 필터가 추가되었고, Memory Profiler 필터 문법이 `t:`/`w:`/`entities>100`으로 변경되었으며, *Memory Settings* 또는 CLI를 통해 Archetype 및 Query Allocator 메모리 예산(월드당 기본 16 MB)을 구성할 수 있게 되었습니다. 아울러 Write Groups(`[WriteGroup]`, 태그 컴포넌트와 `WithNone<T>()` 조합으로 대체) 및 `UnityEngine.Experimental.AI` 네임스페이스(`NavWorld` + `NavQueryBuffer` 기반 `Unity.AI.Navigation.LowLevel`로 이전)가 지원 중단되었습니다[^14][^5].

### **4.2 40개 이상의 Unity.Hierarchy API 완전 삭제 및 후속 컴파일 오류 물결**

`Unity.Hierarchy` 네임스페이스는 예정된 2단계 로드맵을 정확히 실행했습니다: Unity 6.6에서 이미 컴파일 오류를 발생시키던 40개 이상의 API 전체—`HierarchyWindow.InitializingView`(`BindView`/`UnbindView`로 대체), `HierarchyViewModel`의 `*AllFlags`/`*AnyFlags` 계열 및 `bool recurse` 오버로드 전체, `RegisterNodeTypeHandler`/`UnregisterNodeTypeHandler`, `HierarchyNodeTypeHandlerBase`의 `Hierarchy` 수신 생성자 및 `Dispose`/`ChangesPending`/`IntegrateChanges`, 그리고 `HierarchyFlattenedNodeChildren` 및 `HierarchyViewNodesEnumerable`—가 **소스 코드에서 완전히 삭제**되었습니다(컴파일러가 대체 함수를 제안하지 않음)[^5]. 동시에 6.6에서 경고 수준이었던 API 그룹이 **하드 컴파일 오류**로 격상되었습니다: `HierarchyExtensions.GetEntityId`/`GetEntityIds`/`GetNode`/`GetNodes`(`Hierarchy` 클래스의 대응 메서드로 이동), `Hierarchy.GetHashCode(node)` 및 `GetNodeHashCode`(`GetUIDInfo`/`WriteUIDs`/`ReadUIDs` 오버라이드), 그리고 `HierarchySearchFilter.NumValue`(`string` 타입 `Value`로 전환)[^5]. 대신 Hierarchy 6.7 창에는 깨진 Prefab용 빨간색 아이콘, 첫 번째 스크립트가 누락된 GameObject용 흐린 회색 아이콘, 검색창 내 결과 카운터, 그리고 *Update Time Budget*(기본 0.5 ms) 제한 옵션이 추가되었습니다[^14].

![Unity 6.6, Unity 6.7 LTS, Unity 7.0 Beta 세 열에 걸친 API 호환성 파괴 심각도 에스컬레이션 매트릭스](/assets/img/posts/2026-12-21/unity-6-7-lts-breaking-api-escalation-matrix-en.png){: .shadow .rounded-10 }
_그림 3: API 호환성 파괴 로드맵에 따라 Unity 6.6의 다수 경고가 Unity 6.7 LTS에서 하드 컴파일 오류로 격상되었습니다. Unity 6.6, Unity 6.7 LTS, Unity 7.0 Beta 전반에 걸친 7개 구조적 파괴 변경 그룹의 심각도 비교[^5][^3][^10]._

### **4.3 네트워킹 생태계 재편: Unity Netcode 7.x(GhostObjects), NGO 3.x 및 Transport 7.0**

버전 번호 혼동을 일으키기 쉬운 대규모 구조 전환으로, `6000.7.0b1`부터 **Netcode for Entities**가 내장 코어 패키지 그룹을 떠나 **7.0.0** 버전부터 독립 패키지 모델로 복귀했고, `7.2.0`(2026년 11월 5일; 현재 `7.3.0` 출시)에서 **Unity Netcode**로 공식 리브랜딩되었습니다[^6][^15]. `7.0.0`으로의 도약에는 면밀한 검토가 필요한 세 가지 호환성 파괴 변경이 따릅니다: Netcode World를 다루는 모든 API 타입이 `World`에서 **`NetcodeWorld`**로 변경되었고(반환 타입과 `List<World>` 수동 수정 필요), 대소문자 표기가 `NetCode` → `Netcode`로 통일되며 `NetworkTime`/`NetworkTimeSystem`이 `Unity.Netcode.NetcodeTime`으로 이동했습니다(**잠재적 함정**: Entities는 `UpdateBefore`/`UpdateAfter`가 없을 때 시스템 전체 이름을 해시해 실행 순서를 정하므로, 네임스페이스 변경으로 인해 예측 시스템들의 실행 순서가 암묵적으로 뒤바뀔 수 있음). 또한 `AutoConnectPort` 기본값이 0이 아닌 값이 되었으며 *Single-World Host Mode*가 기본 모드가 되었습니다[^6][^5]. 가장 큰 하이라이트는 `7.2.0`에서 정식 출시된 **GhostObjects**(`GhostBehaviour`, `PredictionUpdate()`, `PredictionPhysicsUpdate()`)로, Physics 6.7 커널의 `Rigidbody` 롤백 개선과 맞물려 클라이언트 측 예측과 지연 보상(lag compensation)을 GameObject 워크플로에 직접 제공합니다[^15].

**Netcode for GameObjects(NGO)** 브랜치에서는 `3.0.0`(`6000.7.0b3`부터 매니페스트 기본 포함, Unity 6.7+ 전용)이 **Netcode for Entities 7.0.0에 대한 하드 의존성**을 설정하고 프로젝트를 열 때 **`NetcodeConfig`** 설정 파일을 자동 생성합니다(NGO 3.0이 아직 N4E를 쓰지 않더라도 즉시 VCS에 커밋 권장). 아울러 어셈블리/네임스페이스 이름도 변경되었습니다(`Unity.Netcode.Editor` → `Unity.Netcode.GameObjects.Editor`, `NetworkTime` → `Unity.Netcode.GameObjects.Timing`)[^35][^5]. NGO `3.2.0`(2026년 11월 5일)은 동일 GameObject에서 NGO와 Unity Netcode를 병행 구동하는 하이브리드 세션 모드를 공식 지원합니다[^15]. 전송 계층에서는 `com.unity.transport`가 `6.7.0`에서 `7.0.0`으로 상향되며 `DataStreamReader`/`DataStreamWriter`가 `com.unity.collections`로 이전되고 `DefaultDriverConstructor` 내 `INetworkInterface`의 unmanaged 제약이 해제되었습니다[^36][^6].

## **5. UI Toolkit, uGUI/TMP, 2D 생태계, Animation, Graph Toolkit 및 오디오**

Unity 6.7 LTS의 UI 영역은 UI Toolkit과 uGUI 모두 크게 성숙했지만, UI 스타일링과 레거시 코드에 직접적인 호환성 파괴 변경을 동반합니다.

**UI Toolkit**에서 가장 중요한 호환성 파괴 변경은 **Theme Priority** 규칙입니다: 이제 Theme Style Sheet(`.tss`) 및 그 파일이 임포트하는 USS 내 모든 선택자(selector)는 **CSS 명시도(specificity)와 무관하게 Unity 기본 내장 스타일을 항상 덮어씁니다**[^5]. 예를 들어 TSS의 버튼 색상 규칙은 `:hover`를 명시적으로 정의하지 않으면 기본 `:hover` 상태까지 덮어씁니다. 프로젝트를 열면 영향을 받는 선택자 목록이 Console에 출력되고 상세 리포트가 `Logs/`{: .filepath} 폴더에 저장됩니다(수정 전까지 *Project Settings > UI Toolkit*에서 *Legacy theme priority*를 임시 활성화 가능)[^5]. 업그레이드 측면에서 UI Toolkit 6.7은 다음 기능을 정식 프로덕션에 투입했습니다: Scene/Hierarchy에서의 UI 직접 저작, `VisualElement` 키프레임 애니메이션(Animator/Timeline을 통해 GameObject와 Animation Clip 공유), 모든 런타임 패널의 기본값으로 승격된 **Advanced Text Generator(ATG)**(완전한 Unicode, RTL/BiDi, ZWJ 이모지 지원, 텍스트 생성 CPU 성능 10%~40% 향상), 최신 CSS 속성(`linear-gradient()`, `radial-gradient()`, `gap`, `z-index`, `box-shadow`), Addressables 없이 내장된 **Localization & Smart Strings**, **Font Subsetting**, `PanelRenderer.trackScreenSpacePosition`, 그리고 `com.unity.ui.figma` 패키지[^14][^37]. Unity 6.3 대비 UI Toolkit 6.7은 USS 처리 속도 **1.5×–2×**, managed/native 메모리 최대 **31%** 절감, 요소 생성 속도 **1.18×–2.3×** 향상을 달성했으며(Samsung Galaxy A14 IL2CPP 측정 기준), OpenGL ES / WebGL 2.0에서 vertex uniform 한도 초과 시 UI가 렌더링되지 않던 버그도 수정했습니다[^14].

**uGUI 및 TextMesh Pro**의 경우 `6000.7.0f1`이 수년간 구식이었던 25개 이상의 레거시 API—`TouchInputModule`, `StandaloneInputModule.inputMode`, `TMP_Text.enableWordWrapping`, `TMP_Text.enableKerning`, `TMP_FontAsset.fontInfo`, `Graphic.OnPopulateMesh(Mesh)`, `BaseMeshEffect.ModifyMesh(Mesh)`, `Selectable.allSelectables` 포함—를 삭제하고, `TMP_FontUtilities`, `KerningPairKey`, `EventSystem.SetUITookitEventSystemOverride`를 하드 컴파일 오류로 격상했습니다[^3]. `CanvasScaler`의 기본 참조 해상도는 800×600에서 1920×1080으로 변경되었습니다[^3]. 대신 uGUI에는 **Safe Area**(노치/펀치홀 자동 보정), **Raycast Receiver**(투명 Image처럼 드로 콜을 소모하지 않는 투명 클릭 영역), `ContentSizeFitter`의 Clamped 모드와 결합된 Max Width/Max Height, TMP용 실험적 ATG 지원(*dynamic font assets*에서만 동작), GC 가비지를 만들지 않는 `TMP.SetText(ReadOnlySpan<char>)`, 내용이 바뀌지 않은 World Space Canvas 이동 시 배치를 재구축하지 않는 최적화가 추가되었습니다[^14][^38].

나머지 지원 서브시스템에서는 다음 다섯 가지 핵심 호환성 파괴 및 업그레이드 항목을 통제해야 합니다:

- **Animation (Playables Delay):** 2019.1부터 구식이었던 Playables 지연 API 전체—`PlayableExtensions.SetDelay`, `GetDelay`, `IsDelayed`, `PlayableBehaviour.OnBehaviourDelay`, `FrameData.effectiveParentDelay`, `PlayState.Delayed`—가 이제 **하드 컴파일 오류를 발생**시킵니다. 속도/지연을 직접 제어하는 부모 `PlayableBehaviour`로 교체해야 합니다[^5].
- **오디오 (Scriptable Audio & Legacy APIs):** `ProcessorInstance.CreationParameters`가 `GeneratorInstance.CreationParameters` / `RootOutputInstance.CreationParameters`로 전환되며 지원 중단되었습니다. 직접 다시 컴파일하는 소스는 경고만 받지만, **사전 컴파일된 `.dll` 파일(Asset Store 포함)은 6.7용으로 재컴파일하지 않으면 런타임에 `MissingMethodException`을 발생시킵니다**[^5]. 동시에 `AudioClip.isReadyToPlay`, 새 배열을 반환하는 `AudioSource.GetOutputData(int, int)`, `AudioSettings.SetDSPBufferSize`, `roomRolloffFactor` 등 구형 오디오 API가 하드 컴파일 오류로 격상되었습니다[^5]. 반면 6.7은 메인 스레드 외부에서 비동기 디바이스 연결을 처리하는 **Enhanced Audio Foundation(EAF)**, 네이티브 **7.1.4** 서라운드 출력, Android VideoPlayer 내 **Dolby Atmos(E-AC3-JOC)** 디코딩, 1~3차 내장 **Unity Quad+ Ambisonic Decoder**를 새롭게 선보였습니다[^14].
- **2D & Physics:** URP 2D는 `Core2D.hlsl`에서 `SetUpSpriteInstanceProperties()`를 제거하는 대신 `Light2D` Shader Graph와 `Shadow2D` Shader Graph를 추가했으며, `com.unity.2d.physics`는 Physics 2D(Core) 컴포넌트(`Physics Pose`, `Physics Area`, `Physics Constraint`)와 전용 Profiler 모듈을 보강했습니다. **Entity Tiles**는 실험 단계를 벗어났고, 3D `BoxCollider`에는 *Fit to Self / Fit to Children* 버튼이 추가되었습니다[^3][^14].
- **Graph Toolkit:** **State Machines** 그래프 타입, *Set Variable* 노드, 다형성 포트(`WithDataTypes`), `NodeView<T>`/`StateView<T>` 기반 노드 UI 커스터마이징이 추가되었으나, `DataTypeStyleMapper.Register(Type, null, Color)`의 암묵적 동작이 변경되었습니다(이제 기본 아이콘 유지 대신 아이콘을 숨기며, 유지하려면 `Register(Type, Color)` 오버로드 사용)[^14].
- **Content Directories & Prefabs:** Content Directories는 에셋별 독립적인 **단일 패스(single-pass) 빌드**로 전환되었고, Addressables 리포트가 Build Analysis 창으로 통합되었으며, 증분 빌드용 `AssetPostprocessor.OnProcessScene(Scene, SceneImportContext)`가 추가되었습니다. 동시에 Unity 3.3 이하 시절의 Prefab 포맷에 대해 지원 중단 경고가 표시됩니다(Unity 7.0에서 업그레이드 경로 제거)[^14][^5].

## **6. 크로스 플랫폼 인프라: Windows 동적 CRT, Android, Apple Swift, XR, Web 및 Linux**

빌드 타깃 계층에서 Unity 6.7 LTS는 Windows의 C 런타임 링크 방식, Android의 Java 클래스 가시성 잠금, Apple Swift 프로젝트 표준화, Linux 빌드 서버 OS 지원 변경 등 운영체제의 가장 낮은 바이너리 계층까지 손을 댔습니다.

### **6.1 Windows: Visual C++ 런타임 동적 링크(/MD) 및 Steam Build Profile**

Unity 6.7 LTS의 핵심 바이너리 변경 중 하나는 Windows Desktop 및 Windows Dedicated Server 빌드의 모든 네이티브 바이너리(`UnityPlayer.dll`, 메인 실행 파일, `UnityCrashHandler64.exe`, `mono-2.0-bdwgc.dll`, `GameAssembly.dll`)가 정적 링크(`/MT`)에서 **Microsoft Visual C++ 런타임과의 동적 링크(`/MD`)**로 전환된 것입니다[^5][^39]. 기본적으로 Unity는 **Copy Visual C++ runtime libraries**(`PlayerSettings.Windows.copyVCRuntime`, 기본 활성화) 옵션을 통해 `vcruntime140.dll`, `vcruntime140_1.dll`, `msvcp140.dll` 3개 파일을 `UnityPlayer.dll` 옆에 자동 복사합니다(Windows 10 이상에는 기본 내장되어 있으므로 `ucrtbase.dll` 복사는 불필요)[^5].

빌드 폴더 전체를 그대로 배포하면 게임은 정상 실행됩니다. 그러나 고정 파일 목록만 추출하는 **커스텀 인스톨러, 파일 필터링 패키징 스크립트, 패처(patcher) 또는 DRM 래퍼**는 반드시 위 3개 DLL을 포함하도록 업데이트해야 합니다. 이를 누락하면 VC++ Redistributable이 설치되지 않은 사용자 PC에서 첫 번째 코드 줄이 실행되기도 전에 `VCRUNTIME140.dll was not found` 오류로 즉시 크래시합니다[^5]. `copyVCRuntime`은 Steamworks Common Redistributables처럼 자체적으로 VC++ Redistributable을 설치하는 배포 채널에서만 비활성화해야 하며, Windows는 항상 애플리케이션 디렉터리의 DLL을 우선 로드하므로 서드파티 C++ 플러그인이 구버전 `vcruntime140.dll`을 루트 폴더에 덮어쓰지 않도록 절대 주의해야 합니다[^5]. 이와 병행해 Unity 6.7은 Platform Browser에 독립 **Steam** 프로파일(Windows/macOS/Linux 기반)을 추가하고 신규 Windows Standalone 프로젝트에 **DirectStorage**를 기본 활성화했으며(Windows 11에서만 최대 성능 발휘, GPU 압축 해제 미사용), **Windows on Arm에서의 Vulkan 미지원** 제약은 계속 유지됩니다[^14][^3][^40].

### **6.2 Android: 내부 Java 클래스 잠금, libmain.so 제거 및 Gradle 9.3.1 / AGP 9.1.1 업그레이드**

Android 플랫폼에서 Unity 6.7 LTS는 네이티브 플러그인과 모바일 코드에 직접 영향을 미치는 세 가지 호환성 파괴 변경을 단행합니다: (1) `com.unity3d.player` 패키지 내 다수의 내부 클래스 및 인터페이스(`NativeLoader`, `UnityPermissions`, `Camera2Wrapper`, `GoogleARCoreApi`, `AudioVolumeHandler`, `NetworkConnectivity`, `UnityPlayer.setMainSurfaceViewAspectRatio` 등)의 접근 권한을 **`public`에서 package-private으로 잠금** 처리해 내부 클래스를 직접 호출하는 Java/Kotlin 플러그인의 컴파일이 실패함(`UnityPlayer` 및 하위 클래스만 `public` 유지)[^5]; (2) **`libmain.so` 라이브러리 삭제**(이제 Java 계층이 `libunity.so` 및 `libil2cpp.so`를 직접 로드)[^3]; (3) `TouchScreenKeyboard.Android.consumesOutsideTouches`, `closeKeyboardOnOutsideTap` 및 구형 내장 ARCore API(`ARCoreEnabled`, `ARCoreUpdate` — Google ARCore XR Plug-in으로 이전 필요, Unity 7.0 Beta에서 완전 삭제)의 하드 컴파일 오류 격상[^5][^10]. 또한 RenderGraph가 `UvOrigin`을 통해 Y-flip을 자동 처리하고 blit helper의 기본 대상 slice 인덱스를 `0`에서 `-1`로 변경했으므로, Android에서 수동으로 Y축을 반전시키는 코드는 화면이 뒤집히지 않도록 점검해야 합니다[^39].

| 툴체인 구성 요소 | Unity 6.6 (`6000.6.12f1`) | Unity 6.7 LTS (`6000.7.1f1`) | 배포 및 호환성 참고 사항 |
| :---- | :---- | :---- | :---- |
| Gradle / Android Gradle Plugin | `9.1.0` / `9.0.0` | **`9.3.1` / `9.1.1`**[^41] | Target API Level과 분리된 독립 Compile API Level(`compileSdkVersion`, 마이너 버전 `36.1` 지원) 설정 추가[^14]. |
| Android NDK / OpenJDK / Build Tools | `r27c` / JDK 17 / `36.0.0` | `r27c` / JDK 17 / `36.0.0`[^42] | CLI Tools `21.0`, Platform Tools `37.0.1`, CMake `3.22.1`; Hub 기본 설치는 Android SDK 16(API 36); 최소 API 26, OpenGL ES 3.1+ 및 16 KB 페이지 크기 경고 유지[^42][^43]. |
| Apple iOS / iPadOS / tvOS & Xcode | OS 15+ / Xcode 16+ | **OS 16.0+ / Xcode 26+**[^40] | 6.7에서 연 프로젝트는 최소 버전이 `16.0`으로 자동 상향; 구형 GameCenter 삭제 및 `iPhoneInput` 지원 중단; **Swift Xcode Project Type** 프로덕션 준비 완료[^5][^44]. |
| Desktop Linux Editor & CI | Ubuntu 22.04 / 24.04 | **Ubuntu 24.04 / 26.04**[^40] | Editor의 Ubuntu 22.04 지원 종료(6.6의 Ubuntu 26.04 `libxml2.so.2`/ICU ABI 오류 완전 해결); 공식 Docker 이미지 `unity/editor-base` 출시[^14]. |

### **6.3 Apple Swift Xcode, XR(OculusXR & Android XR), Web 및 Linux Docker**

**Apple 생태계**에서는 2026년 12월 10일 Unity가 **Swift Xcode Project Type**(iOS/iPadOS/tvOS용)을 실험 상태에서 **프로덕션 준비 완료(production ready)**로 승격시키며, 최소 OS를 15에서 **16.0**으로 올리고 **Xcode 26+**를 필수로 지정했습니다(Intel Mac `x86_64`는 지원 중단 상태 유지, Swift 기반 *Unity as a Library*는 Unity 7.x로 연기)[^44][^40]. Swift로 전환할 때 `Info.plist`{: .filepath}와 tvOS 스토리보드 파일이 **`MainApp`**{: .filepath} 폴더로 이동했으므로 Xcode 후처리 스크립트(`PostProcessBuild`)의 경로를 업데이트해야 하며, Firebase와 LevelPlay 같은 주요 SDK는 이미 새 표준을 지원합니다[^44]. 문서상 작은 참고 사항으로, visionOS 2용 6.7 시스템 요구사항 표에는 여전히 Xcode 16 Beta 6이 오기재되어 있습니다(iOS/tvOS의 Xcode 26+ 기준과 동기화되지 않은 것으로 추정)[^40].

**XR 플랫폼**에서는 2026년 6월 계획 공지(6.7 업그레이드 시 `com.unity.xr.oculus` 완전 자동 삭제 선언)와 2026년 12월 9일 실제 출시된 업그레이드 문서(패키지 지원 중단 및 Editor에서 *"프로덕션 미지원"* 안내) 간의 차이를 유의해야 합니다[^39][^5]. 그럼에도 **Unity OpenXR: Meta**(`com.unity.xr.meta-openxr` 2.1+)로의 마이그레이션은 필수입니다[^45]. Unity 6.7은 **Android XR**(Samsung Galaxy XR, API 34+, Vulkan 1.1 권장), Meta Quest용 **Temporal Pixel Synthesis(TPS)**, Quad views 최적화, 그리고 OpenXR `1.19.0+` 사용 시 포스트 프로세싱 포비에이션 우회(MSAA 비활성화 시에만 동작)를 추가 지원합니다[^40][^14][^46].

**Web 플랫폼**에서는 브라우저 엔진별 *WebGPU Device Filter Asset*—**Chromium 146+, Firefox 152+, Safari 26+**(구버전은 자동으로 WebGL 2 폴백)—이 기본 로드되며, 코드 용량을 평균 **28.5%** 줄이는 **Maximum Size Reduction** 압축 모드(LTO 미적용 시 프레임 시간 +5.25%, LTO 적용 시 +6.19% 트레이드오프), **WebAssembly64용 Burst(최대 16 GB 힙)**, 그리고 Progressive Asset Loading(*Name Files as Hashes* 및 *Decompression Fallback*과 비호환)이 지원됩니다[^14][^47]. 마지막으로 **Linux 및 임베디드**에서는 Editor의 Ubuntu 24.04/26.04 전환과 Docker Hub 공식 이미지 **`unity/editor-base`** 배포로 6.6의 Ubuntu 26.04에서 필요했던 수동 `patchelf` 패치를 완전히 제거할 수 있게 되었고, QNX는 RTOS 7.1용 Network Stack(`io-pkt`/`io-sock`) 옵션을 추가했습니다[^14].

## **7. 상용 SDK 생태계(IAP 5, EDM 2.2) 및 DevOps CI/CD**

Unity 6.7 LTS로의 전환은 수익화 SDK 계층과 자동화 빌드 파이프라인의 세 가지 중대한 인프라 단절 지점과 맞물리므로, DevOps 팀이 게임 프로그래밍 팀과 병행하여 대응해야 합니다.

첫째, **Unity 6.7 LTS는 표준 매니페스트에 Unity IAP 5를 기본 번들합니다**[^7]. Unity IAP 4는 2026년 6월에 지원이 종료되었으므로, **코드 마이그레이션 없이 Unity IAP 4를 쓰는 프로젝트를 Unity 6.7 LTS로 바로 올리면 빌드 단계에서 즉시 실패합니다**[^7]. IAP 5.4+(최신 `5.6.2`, 2026년 12월 3일 출시)로 마이그레이션하면 Apple App Store의 **StoreKit 2** 전환 요구(영수증 포맷 변경으로 백엔드 검증 서버 영향)를 동시에 해결하고, 2027년 8월로 예정된 **Google Play Billing Library 9** 기한에도 대비할 수 있습니다(`GooglePlayProrationMode` → `GooglePlayReplacementMode` 등 API 명칭 변경)[^7][^48]. 특히 IAP 5+는 Amazon Appstore를 *custom store* 흐름으로 옮겼으며 **Windows Store / UWP 지원을 종료**했다는 점에 유의해야 합니다[^7].

둘째, Google이 2026년 9월 26일 EDM4U를 공식 지원 중단하고 10월 26일 저장소를 동결한 이후, Unity 6.7 LTS는 공식 패키지 **External Dependency Manager(`com.unity.external-dependency-manager@2.2.0`**, 2026년 9월 `2.1.0` 출시에 이은 후속 버전)를 UPM 생태계에 기본 포함시켰으며, 기존 XML 호환성을 유지한 채 Gradle, CocoaPods, Swift Package Manager를 모두 지원합니다(Pre-Gradle resolution, ABI Stripping 제거 및 `VersionHandler` 지원 중단)[^49][^3].

셋째, **DevOps 및 CI/CD 자동화** 측면에서 인프라 엔지니어는 다음 네 가지 사항을 즉시 처리해야 합니다:

1. **Unity DevOps Build Automation V1 API 종료(~2026년 12월 21일):** 바로 현시점에 V1 API 엔드포인트가 완전히 제거되어 HTTP `410 Gone` 또는 `404 Not Found`를 반환합니다[^8]. CI 스크립트는 V2 API(`/api/v1/projects` 대신 `GET /orgs/{orgid}/projects`, 프로젝트별 빌드 타깃 조회, Unity Dashboard에서의 직접 프로젝트 생성 및 웹훅 관리)로 전환해야 합니다[^8]. 아울러 클라우드 빌드 머신 인프라는 Windows 11 `24H2`(`22H2`는 콘솔 전용), macOS Sequoia 및 Xcode 16.2–16.4 / Xcode `26.x`만 유지됩니다[^8].
2. **Diagnostic Data Collection 자동 재활성화 함정:** Unity 6.7은 진단 데이터 수집 설정을 *Project Settings > Services > Diagnostics*에서 개별 **Build Profile**로 이동시켰습니다[^5]. 업그레이드 시 프로젝트 기본값을 따르던 모든 Build Profile이 **이전에 비활성화되어 있었더라도 Enabled로 초기화됩니다**(단, 프로젝트가 Unity Cloud에 연결되어 있지 않으면 실제로 데이터를 수집하지 않음)[^5]. CI에서 완전히 차단하려면 `Disabled` 플래그가 설정된 Build Profile 파일을 생성해 커밋하고 빌드 시 `-activeBuildProfile`을 전달해야 합니다[^5].
3. **CI 캐시 및 Accelerator V2 제한:** `Library/DataStore`{: .filepath} 및 `Library/BuildHistory`{: .filepath} 디렉터리 구조는 6.6과 동일합니다(Build Profile 내 출력 폴더 고정 옵션 *Build Destination* 및 `6000.7.1f1`의 CLI 플래그 `-skipSceneTemplateDialog` 추가)[^50][^14][^4]. 그러나 알려진 버그 **`UUM-165903`**으로 인해 **Accelerator V2가 Unity Hub에서 프로젝트를 열 때만 작동하고 `-batchmode`에서는 전혀 동작하지 않아** 자동화 빌드 팜에 큰 장벽이 되고 있습니다[^4].
4. **패키지 보안 정책 커밋:** 6.7에서 빌드 파이프라인을 가동하기 전에 반드시 `ProjectSettings/PackageManager.policy`{: .filepath}를 소스 저장소에 커밋하고 모든 내부 패키지의 서명 상태를 점검해야 합니다[^5].

## **8. 초기 회귀 감사(6000.7.0f1–6000.7.1f1) 및 서드파티 호환성**

LTS 라벨이 붙어 있더라도 Unity의 릴리스 역사는 초기 패치(`.0f1`–`.1f1`)에 안정성 노이즈가 높다는 점을 보여줍니다. 2026년 12월 21일 현재 `6000.7` 브랜치는 GA 출시 후 12일이 경과하며 **`6000.7.1f1`**(2026년 12월 17일) 패치 단 1회만 배포되었고, **`6000.7.2f1`**은 Unity Issue Tracker에 수정 대상 버전으로만 등장했을 뿐 아직 출시되지 않았습니다[^4][^51].

![6000.7.0f1, 6000.7.1f1 및 6000.7.2f1+ 전반의 수정 완료 버그와 미해결 버그 상태 다이어그램](/assets/img/posts/2026-12-21/unity-6-7-lts-patch-regression-audit-en.png){: .shadow .rounded-10 }
_그림 4: `6000.7.1f1` 패치가 어셈블리 손상 버그는 해결했으나 `6000.7.2f1+`까지 대기해야 하는 5건의 프로덕션 위험 요소가 남아 있습니다. 2026년 12월 21일 기준 Unity 6.7 LTS 패치 감사 요약. 참고: `UUM-164418`(Steam Deck < 1 FPS)은 `6000.7.1f1`의 Known Issues 목록에서는 빠졌으나 Fixes 항목에 없고 `7000.0.0b2`에서는 여전히 열려 있으므로, Steam Deck 출시 전 직접 테스트 필요[^3][^4][^52][^51]._

### **8.1 공식 알려진 문제 및 커뮤니티 회귀 보고**

`6000.7.1f1` 릴리스 노트에 공식 기재된 문제들(예: MPPM Virtual Players에서 Burst를 비활성화하는 `UUM-163863`, macOS 창 크기 조절 시 Metal 메모리 누수 `UUM-164727`, CoreCLR에서 커스텀 애니메이션 커브가 유실되는 `UUM-164737`) 외에도[^4], Unity Discussions 및 Reddit의 기술 커뮤니티는 2026년 12월 하반기에 주목할 만한 네 가지 Editor 운영 성능 회귀 그룹을 보고했습니다:

- **단일 스크립트 컴파일 시간 급증:** 개발자 FcsVorfeed는 파일 저장 시 단일 스크립트 컴파일 시간이 **`6000.6.12f1`의 10초에서 `6000.7.0f1`의 최소 24초**(+140%)로 급증했다고 보고했으며, Unity 직원(`jivalenzuela`)이 이는 의도된 동작이 아님을 확인하고 조사를 위해 버그 리포트를 요청했습니다[^53].
- **에셋 임포터 멈춤, Library 손상 및 Editor RAM 팽창:** 다수 개발자가 `Ctrl+S` 입력이나 Play Mode 종료 시 Editor가 완전히 멈추며 `Library/`{: .filepath} 폴더가 손상되어 재임포트에 1~2시간이 소요된다고 보고했습니다. r/Unity3D의 b4nto 사례에서는 Play Mode 종료에 1~2분이 걸려 6.6으로 다운그레이드했으며, 자동 활성화된 **Deep Scene and Prefab Indexing**이 RAM을 2배로 늘리고 있음을 발견했습니다(비활성화 시 종료 시간 약 40초로 단축). 한편 OCASM은 6.3 대비 Editor RAM이 약 2 GB 증가했고 더 이상 `standby import worker count = 0`을 설정할 수 없다고 지적했습니다[^53][^33].
- **Project Auditor 및 Unity Cloud 연동 프롬프트:** 일부 업그레이드 팀이 로컬 프로젝트 업데이트 시 나타나는 Unity Cloud 연결 안내와 감사 실행 중 멈춤 현상을 호소했습니다(단, Player7의 반증에 따르면 멈춤의 일부는 구버전 서드파티 에셋인 VoxelPlay < `v4`가 원인이며 `v4`에서 해결됨)[^26][^53].
- **6.3에서 6.7로 직행하는 사용자 경고:** 새로 공개된 `UUM-168088`은 `6000.3`용으로 작성된 `ILayoutElement` 및 `LayoutGroup` 상속 커스텀 스크립트가 `6000.6+`에서 컴파일 오류를 일으키게 하며, `UUM-167274`는 API Compatibility Level이 `.NET Framework`로 설정된 프로젝트에서 `CS0433`(`ApplicationSettingsBase` 중복) 오류를 유발합니다[^4].

### **8.2 6000.7에서의 서드파티 생태계 호환성**

| 패키지 / 미들웨어 | Unity 6.7 LTS 검증 상태 | 회귀, 함정 및 대응 방안 |
| :---- | :---- | :---- |
| **FMOD for Unity** | **`2.03.16`**(2026년 12월 10일) 6.6 & 6.7 공식 지원[^54]. | Play 종료 크래시: `RuntimeManager.HandlePlayModeStateChange`가 `OnApplicationQuit` 실행 전 `ExitingPlayMode` 시점에 `Destroy()`를 호출하여 `fmodstudioL.dll`에서 메모리 액세스 위반 유발(특히 Photon Voice 동반 시). 이제 인스턴스에 `[AutoStaticsCleanup]`이 붙어 있으므로 임시 해결책으로 `ExitingPlayMode` 조건 제거와 `[NoAutoStaticsCleanup]` 변경을 동시에 적용해야 함[^54]. |
| **Odin Inspector** | 최신 패치에서 `6000.7` 지원[^55]. | `6000.7` 및 `7000.0`에서 발생하던 `"UnityEngine.EntityId is 0 in this version of Unity"` 로그 오류 수정 완료[^55]. |
| **Addressables** | 6.7 Build Analysis로 리포트 통합[^14]. | `UUM-167223`: `6000.7.1f1`에서 **Optimize Mesh Data** 활성화 시 머티리얼에 필요한 메시 정점 데이터를 오인 삭제함. 메시 렌더링 오류 발생 시 해당 플래그를 임시 비활성화할 것[^4]. |
| **XR Interaction Toolkit / TND Upscaler** | XRI **`3.7.0`** 6.7용 출시; TND Upscaler는 **XR에서 작동 불가**[^56][^9]. | PCVR/OpenXR 프로젝트는 XRI를 `3.7.0`으로 올리더라도 Unified Upscaling Framework의 XR 미지원 버그(`IN-162564`)에 직접 영향을 받음[^9]. |
| **Cinemachine / Behavior / Wwise** | Cinemachine 3(코어 패키지), Behavior **`1.0.17`**(유지보수); **Wwise는 6.7 공식 발표 없음**[^57][^58]. | Cinemachine은 Timeline 프리뷰 시 Game View 깜빡임 버그(`UUM-163014`) 수정[^3]. Wwise 사용 팀은 2026년 12월 21일 기준 Audiokinetic 페이지에 공개 확인이 없으므로 마이그레이션 계획 전 Wwise Launcher에서 직접 확인 필요. |

## **9. 아키텍처 의사결정 프레임워크 및 실전 10단계 마이그레이션 절차**

2026년 12월 말 시점에 Unity 6.7 LTS 업그레이드 시기를 결정할 때는 6.6 브랜치의 보안 지원 종료 압박과 `6000.7.x` 패치 라인의 아직 초기 단계인 성숙도 사이에서 균형을 잡아야 합니다. 아래 표는 다섯 가지 대표 프로젝트 유형별 실행 전략을 명확히 구분합니다:

| 프로젝트 상황 | 권장 조치 (2026년 12월 21일 기준) | 기술적 근거 및 전환 조건 |
| :---- | :---- | :---- |
| **Unity 6.6(`6000.6.12f1`) 운영 중** | **단기 출시는 `6000.6.12f1` 유지; 즉시 `6000.7.1f1` 파일럿 브랜치 개설; 프로덕션 전환은 `6000.7.2f1+`에서 확정.** | 6.6은 2026년 12월 9일 EOL이므로 반드시 벗어나야 하지만, 전 팀을 6.7로 밀어 넣기 전 2027년 초까지 `UUM-165903`, `UUM-167223`, `UUM-166252` 및 FMOD `2.03.16` 안정화를 기다리는 것이 안전[^2][^4]. |
| **업스케일링이 필요한 PCVR / OpenXR** | **6.7 LTS 업그레이드 보류; Unity 6.3 LTS(`6000.3.31f1`) 유지.** | Unified Upscaling Framework의 XR 미지원(`IN-162564`)으로 오른쪽 눈 렌더링이 깨지며 STP와 TND Upscaler 모두 손상; 6.3 LTS는 2027년 12월 4일까지 기본 지원(Enterprise는 2028년 12월까지)[^9][^2]. |
| **6.3 LTS 기반 안정적 Live-Ops 제품** | **2027년 1분기까지 6.3 LTS 유지; `6000.7.3f1+` 시점부터 재평가.** | 2027년 내 EOL 압박 없음. URP SSR/GTAO, Surface Cache GI, 또는 `BatchDrawCommandIndirect` 간접 CPU 성능(`6000.3.19f1` 대비 `6000.7.0f1`에서 CPU 시간 35~45% 감소 보고)이 시급한 경우에만 조기 전환 검토[^59]. |
| **2027년 이후 출시 예정 신규 프로젝트** | **`6000.7.1f1`에서 직접 시작(`6000.7.x` 패치 지속 반영).** | 2028년 말/2029년 말까지의 LTS 수명, 최신 URP 17.7 아키텍처, 내장 Localization, 단일 패스 Content Directories 및 Unity 7.0으로의 가장 깔끔한 브리지 확보[^1]. |
| **Unity 7.0(CoreCLR / C# 14) 대비** | **6.7 LTS에서 Project Auditor *Migrate to CoreCLR* 및 실험적 CoreCLR Player용 별도 CI 브랜치 구성.** | 6.7의 CoreCLR로 상용 출시 절대 금지(`UUM-164737` 애니메이션 커브 유실 잔존); 7.0 GA 전 Domain Reload, BiRP, `UNITY_64`/`DEVELOPMENT_BUILD` 정리에 6.7 LTS 활용[^4]. |

### **9.1 Unity 6000.6.12f1에서 6000.7.1f1+로의 실전 10단계 마이그레이션 절차**

1. **6.7 Editor를 열기 전 상용 SDK 및 패키지 의존성 사전 감사:** Unity IAP 4를 사용 중이라면 빌드 즉시 실패를 피하기 위해 6.7 전환 **전에 반드시 IAP 5.4+(또는 `5.6.2`) 마이그레이션을 완료**하십시오[^7]. 동시에 `com.unity.inputsystem` 및 `com.unity.charactercontroller`의 개별 버전 고정을 정리하고, Google EDM4U를 `com.unity.external-dependency-manager@2.2.0`으로 교체할 계획을 세우며, FMOD 버전을 확인합니다(`2.03.16` 사용 시 `ExitingPlayMode` 조건 제거 + `[NoAutoStaticsCleanup]` 패치 사전 준비)[^3][^54].
2. **`6000.7.1f1`로 마이그레이션 브랜치에서 프로젝트를 열고 새 인프라 파일 2종 즉시 커밋:** 어셈블리 손상 버그 `UUM-164419`를 피하기 위해 `6000.7.1f1`을 건너뛰지 마십시오[^4]. 프로젝트를 연 직후 `ProjectSettings/PackageManager.policy`{: .filepath}와 `NetcodeConfig`(NGO 3.x 사용 시)를 검토해 커밋하고, Editor RAM이 비정상적으로 증가하면 *Deep Scene and Prefab Indexing*을 비활성화하십시오[^5][^33].
3. **Entities, Hierarchy, Animation, uGUI 및 Audio의 모든 하드 컴파일 오류 정리:** 모든 Managed Components를 struct + `UnityObjectRef`/`GetCompanion`으로 이전하고, `SubScene`을 `SubSceneReference`로 교체하며, ECB `MultiPlayback`을 제거하고 `PostLoadCommandBuffer`를 `RequestSceneLoaded.ImportEntity`로 대체합니다. `HierarchyExtensions` 함수 및 삭제된 `Unity.Hierarchy` API를 업데이트하고, Playables Delay를 부모 `PlayableBehaviour`로 교체하며, 25개 이상의 레거시 uGUI/TMP 및 Audio API를 정리하고, `MissingMethodException` 방지를 위해 **Scriptable Audio Pipeline을 사용하는 모든 오디오 DLL을 재컴파일**합니다[^5][^3].
4. **Unity Netcode 7.x 마이그레이션 및 시스템 실행 순서 검증:** `World` 타입을 `NetcodeWorld`로 수정하고, `NetCode` → `Netcode`용 Script Updater를 실행한 뒤, 시스템 이름 해시 변경으로 인한 실행 순서 뒤바뀜을 막기 위해 `UpdateBefore`/`UpdateAfter`가 없는 예측 시스템들을 면밀히 점검합니다[^6].
5. **Collections 메모리 안전성 재감사 및 UI Toolkit Theme Priority 점검:** `Native*`/`Unsafe*` 컬렉션 검증을 `UNITY_DOTS_DEBUG`에 의존하던 QA/Development 구성을 점검하여 Managed Code Variants의 Checked/Debug 변형으로 전환합니다[^3]. `Logs/`{: .filepath} 폴더의 TSS 리포트를 확인하여 `:hover`/`:active` 상태가 덮어씌워진 UI Toolkit 선택자를 수정합니다(또는 임시로 *Legacy theme priority* 활성화)[^5].
6. **그래픽스 파이프라인, 업스케일링 및 라이팅 재구성:** `PlayerSettings.gpuSkinning`을 `PlayerSettings.meshDeformation`으로 변경합니다. URP에서 *Fast Build*(Dynamic Branching)를 적용한 경우 최저 사양 기기에서 GPU 프레임 시간을 재측정하고, `UUM-167223` 회피를 위해 Addressables의 *Optimize Mesh Data* 설정을 점검합니다. Surface Cache GI는 Static Batching을 끄고 `Default Mesh Buffer Target = Raw`를 지정하며 `D3D12` VRAM 압박을 테스트한 뒤에만 활성화합니다[^5][^4][^28].
7. **Windows, Android 및 Apple 패키징 스크립트 업데이트:** Windows에서는 인스톨러/DRM/패처가 `vcruntime140.dll`, `vcruntime140_1.dll`, `msvcp140.dll`을 함께 패키징하는지(또는 `copyVCRuntime` 비활성화 시 Steam Common Redistributables 구성 완료 여부)와 구버전 DLL을 덮어쓰는 플러그인이 없는지 확인합니다[^5]. Android에서는 Java 플러그인이 `com.unity3d.player` 내부 package-private 클래스에 접근하지 않는지 점검하고 `libmain.so` 의존성을 제거하며 Gradle `9.3.1` / AGP `9.1.1`로 갱신합니다[^5][^41]. Apple에서는 Xcode `26+` 업데이트, iOS `16.0+` 기준 확인, Swift Xcode Project Type 활성화 시 `MainApp/Info.plist`{: .filepath} 경로를 점검합니다[^44].
8. **DevOps CI/CD 구성 확정 및 UBA V2 API 전환:** Unity DevOps Build Automation의 모든 API 호출을 V1에서 V2로 완전히 이전합니다. 사내 정책상 진단 데이터 전송이 금지된 경우 *Diagnostic Data Collection = Disabled*로 설정된 Build Profile을 생성/커밋하고 `-activeBuildProfile` 플래그를 전달합니다. Linux 빌드 노드는 `unity/editor-base` 이미지를 활용한 Ubuntu 24.04/26.04 전환을 검토하며, Unity의 Accelerator V2 `-batchmode` 버그(`UUM-165903`) 수정 전까지 `Library/DataStore`{: .filepath}용 로컬 캐시 대안을 유지합니다[^8][^5][^4].
9. **Project Auditor 검증 실행 및 현장 회귀 측정:** Project Auditor 6.7(Rules `2.0.0+`)로 프로젝트 전체를 스캔해 CoreCLR 및 URP 대비 경고를 조기 해소합니다. 단일 스크립트 컴파일 시간, Play Mode 종료 시간, Steam Deck 프레임 레이트(`UUM-164418` 직접 검증) 및 실기기 메모리 부하를 비교 측정합니다[^3][^52].
10. **릴리스 게이트(Release Gate) 설정:** 자동화 빌드가 24시간 테스트 동안 에셋 임포터 멈춤과 Content Directory 씬 메모리 누수 없이 통과하고, 프로젝트에 치명적인 차단 결함(`UUM-165903`, `UUM-167223` 등)에 대해 `6000.7.2f1+` 기준의 공식 패치 확인 또는 검증된 회피책이 마련된 경우에만 6.7 브랜치를 메인 프로덕션 브랜치에 병합합니다[^4].

---

## **참고문헌**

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

### 추가 읽을거리

- Unity 6.5에서 6.6으로의 마이그레이션 보고서 (Long Gil Studio) - [https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-ko/](https://devlog.longgilstudio.com/posts/migrating-from-unity-6-5-to-6-6-infrastructure-impacts-ko/)
