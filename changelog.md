# Chart 1.1.135

- Pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.58@sha256:18c0306ef3e37f43f647c070d0dc137c915ecb7af92d4b5351751eab23fbd4b0` fixing tenant switching redirect on `/control/agentenv/llm`, showing only `租户` in the top scope bar on that route, filtering `LLM Provider` rows by selected tenant, and tightening table column widths (`scroll.x: 960`).

# Chart 1.1.134

- Add `POST /v1/llm/providers/fetch-models` (OpenAI/Anthropic upstream model-list proxy with SSRF guard, same-origin key reuse, cross-host redirect blocking, and 2 MiB response cap).
- Streamline `LLM 配置` (rename `LLM Provider` / `客户端协议` / `默认 Base URL` / `上游格式`, move environment selector and troubleshooting popover into `环境虚拟 LLM Key`, move `全平台小助手基础环境模板` to `环境模板`, hide `gemini`, remove duplicate `上游协议` in compatible routes with blank default Base URL, add `FetchModelsModal` merge-append UI, default new/fetched `context_window` to `1000000`).
- Pin formal dual-arch (`linux/amd64`, `linux/arm64`) images:
  - `frontend:v1.3.57@sha256:7b7226f5f2ac3a862ff0cbf8d49c01ed90bd927f975c88ee47806d89577d06a3`
  - `agentenv:v0.1.35@sha256:2e03f0938243e26df223d2e4cce272b22429f82dc4fdc57fbab1f48e283f7860` (including `agentenv.toolsInitImage` in `values/envs/cube.yaml` and `values/envs/vm-local.yaml`)

# Chart 1.1.133

- Pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.56@sha256:22ad51c9a7773d324f4021b756383e896f1502a766061f3ef0c2c4f8c9cd50a6` tightening `镜像目录` table widths (`scroll.x: 920`) so `操作` never overlaps `引用模板`.

# Chart 1.1.132

- Pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.55@sha256:9353a5c6003e908da21ea0e717771017c0ba37f3432bf40b00079ea943f5060c` fixing `镜像目录` info banner horizontal clipping and invalidating `runtime-images` cache on template save/delete.

# Chart 1.1.131

- Extend `GET /v1/runtime-defaults` to expose both Chart-managed runtime image presets (`ubuntu` + `work`), add PG/MySQL migration `0032_runtime_images.up.sql`, and add dual-scope (`platform` / `tenant`) `/v1/runtime-images` CRUD APIs with `409 IMAGE_IN_USE` delete protection.
- Unify menu/field copy to `环境模板`, add the `镜像目录` tab and grouped `RuntimeImageSelect` in the template editor, and separate `模型配置（可选）` above `开发工具链（可选）`.
- Pin formal dual-arch (`linux/amd64`, `linux/arm64`) images:
  - `frontend:v1.3.54@sha256:bcd66fa16ed16efbb6b4be059fc32bfc7061dc7acbba4ca673aeef643e751bb0`
  - `agentenv:v0.1.34@sha256:6841285a472a7634330c6cca6e9bec8dd28559dae9fe1e25462fb198edcd1f02` (including `agentenv.toolsInitImage` in `values/envs/cube.yaml` and `values/envs/vm-local.yaml`)

# Chart 1.1.130

- Wire `integration_credential` (`auth_credential_id`) for `git_https` and `git_ssh` across environment templates, bootstrap cloning (`/workspace/.agentenv/git-auth/<index>/`, excluded from Git and S3 archives), AI pool / `dedicated_ns` managed environments, and pure-Go `POST /v1/credentials/{id}/test` connectivity probing.
- Remove `Git 凭据 Secret` inputs from frontend template and custom create modals in favor of protocol-aware `GitCredentialSelect` and `测试连接` / `测试连通性` UI actions (backend keeps read-only backward compatibility for legacy `auth_secret_name`).
- Pin formal dual-arch (`linux/amd64`, `linux/arm64`) images:
  - `frontend:v1.3.53@sha256:94acda22a6fa5830d2b61ff2fd0268d56b928582d0a0d798431abad3621da0f0`
  - `agentenv:v0.1.33@sha256:f91f0f07538216b72acbf9720ccba3505908f230a48e5dd64071c59ef2c330fb` (including `agentenv.toolsInitImage` in `values/envs/cube.yaml` and `values/envs/vm-local.yaml`)

# Chart 1.1.129

- Pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.51@sha256:eccc30bd59356997ff38f5a564851cc1635dcd79dc273c379e8da7f57d2c3904` eliminating the `类型` pill ellipsis dot (`118px`, `ellipsis: false`) and tightening `续期` spacing before `...` (`操作` `412px`).

# Chart 1.1.128

- Pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.50@sha256:4434af8a3be06d82b6aee2fc67529658ecc92ce87a1660510ee7f5ba5a96a435` unifying 「工作环境」 table styling across managed AI and custom sandbox rows (2-line symmetry, `<StatusBadge>`, calm `类型` pills, aligned fixed-slot action buttons, elastic ultrawide layout, continuous row selection background).

# Chart 1.1.127

- Pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.49@sha256:f1f26f434d49689f7832e1728e516275e182395391b378fccc6e018763390999` tightening 「工作环境」 table widths so `1280×720` and `1440×900` render cleanly with zero clipped columns or internal horizontal scrolling.

# Chart 1.1.126

- Publish and pin dual-arch (`linux/amd64`, `linux/arm64`) console `frontend:v1.3.48@sha256:4fa8780a09a79e88f2376f7071a7bd821c9b9f0fa293534d3be9358fe86eff5a` with unified 「工作环境」 UX (progressive 「快速创建（推荐）/ 自定义配置」 dialog with automatic pool fallback, always-visible iconified 「云端 IDE」 entry, filter pills, de-jargonized type column, and consolidated 「更多」 row menu). No backend, CRD, or `KubeCube/` changes.

# Chart 1.1.125

- Merge `origin/master` (`95eaba0e`, session sandbox) with Chart `1.1.123` Cloud IDE release; align `cube:v1.8.30-amd64` and `mcp:v0.1.15-amd64` with Cube rev `139` (`Chart 1.1.124`).
- Fix `mcpgateway`/`api` tool-source proxy passing through HTTP `304 Not Modified` (instead of treating it as a `502` redirect) and skip `mise activate bash` during VS Code `VSCODE_RESOLVING_ENVIRONMENT=1` shell-env probes so custom `JAVA_HOME` overrides remain intact.
- Pin formal dual-arch (`linux/amd64`, `linux/arm64`) images:
  - `frontend:v1.3.47@sha256:bf218b65dbb0d796257dc49eb482af3ba6fc0b0bdd9bca43e9c0dc88acb7d99b`
  - `agentenv:v0.1.32@sha256:d7487cffe208f841edaaaff74033496207f356de9fc82fc221b9a563557674b0`
  - `agentenv-envd:v0.1.11@sha256:f8c315e512f33d8e28290161765465b4ff5693b46f633803cc423b08fbddfd7f`
  - `agentenv-browser:v0.1.2@sha256:eec0f273d6aca87fbdb91ba8b13c0473f2fdaa929266b5df3be38c18fa13ee2e`
  - `agentenv-runtime-ubuntu:v0.1.10@sha256:d3a5b7d9779e64140d570fe6421b70fda76625d0a8b54354d492d87727b28eb2`
  - `agentenv-ide-vscode:v0.1.6@sha256:e311edbcaae9c17f991be92e8a8283019bc9af5d3d25c751642584e389f0b0f7`

# Chart 1.1.124

- Add `mcp.sandbox.isolatedClusters` for members with verified network and runtime isolation. The default list is empty. Follow the [session sandbox migration guide](../KubeCube/docs/session-sandbox.md) before enabling workloads.
- Deployed externally on Cube rev `139` from `master` `95eaba0e` (`cube:v1.8.30-amd64`, `mcp:v0.1.15-amd64`, `frontend:v1.3.46`, `agentenv:v0.1.31`).

Charts 1.1.103 and 1.1.104 are independent acceptance versions. Their fixes were independently verified and do not include the workspace Helm changes.

# Chart 1.1.123

- Publish and pin formal dual-arch (`linux/amd64`, `linux/arm64`) Cloud IDE images in `values.yaml`, `images.list`, `doc/mesh-image-build-manifest-zh_CN.md`, `values/envs/cube.yaml`, and `values/envs/vm-local.yaml`:
  - `frontend:v1.3.45@sha256:8602dfe8e4b92e3ea380a2e8864221def83a0890b0a64389c0c1acad6e75f85f`
  - `agentenv:v0.1.30@sha256:9f63149561b2fa3718a7d904309db2cfdbef21e61941d12ebe3f5c3e46186771`
  - `agentenv-envd:v0.1.11@sha256:f8c315e512f33d8e28290161765465b4ff5693b46f633803cc423b08fbddfd7f`
  - `agentenv-browser:v0.1.2@sha256:eec0f273d6aca87fbdb91ba8b13c0473f2fdaa929266b5df3be38c18fa13ee2e`
  - `agentenv-runtime-ubuntu:v0.1.9@sha256:75dd17fbea5483abf34b2136f9a5cb10894c58104fd83dcadf08149da3defd58`
  - `agentenv-ide-vscode:v0.1.5@sha256:c24ab66bdeaf3b8cce20f2a8b87e448c352653bf66667b987cbe5fd4e062a8b2`
- Update `agentenv-mise` OCI `ide-presets` catalog pins (Go / Java / Python / Node, 7 VSIX per arch):
  - Cube AMD64: `cube-m2-amd64-ide-f196db0b-1` (`sha256:41b637bce3527b0cf1a2289b781a783e93859a12acaa75edb17390e20919f98a`)
  - VM ARM64: `vm-m2-arm64-ide-v1` (`sha256:7271722092bce7f54dc17043183b5111168d1f0348c23306b52685c6b3f2ed10`, imported via `mise-layout-m2-ide-v1`)
- Add the optional `agentenv.cloudIDE.prewarm` DaemonSet (`templates/agentenv/ide-prewarm-daemonset.yaml`, disabled by default) using `agentenvIdeVscode` and existing `busybox:1.36`.

# Chart 1.1.122

- Pin `frontend:v1.3.44@sha256:520846c465314dcf4e42e3cd859389bc7f6f05ed48350966ffb4b209118952a5` for AMD64 and ARM64. Restore the Cloud IDE console alongside the 1.1.120 Helm permission changes. Keep the Cube v1.8.29, MCP v0.1.14 and AgentEnv v0.1.29 pins.
- Check the active console script after upgrading with the Cube overlay. Run `python3 -B kubecube-chart/hack/cube/verify_cloud_ide.py` from the workspace root with the reviewed kubeconfig and `EXPECTED_CUBE_CONTEXT`.

# Chart 1.1.121

- Pin Cube v1.8.29 for Helm partial resource authorization.

# Chart 1.1.120

- Pin Cube v1.8.28, MCP v0.1.14 and frontend v1.3.43-amd64 for session-based Helm approval.

# Chart 1.1.119

- Separate session approvals from changes verified in the sandbox. Update Cube to v1.8.27, MCP to v0.1.13 and the console to v1.3.42-amd64.

# Chart 1.1.118

- Restore the AgentEnv Cloud IDE workspace settings and VS Code image pin for Cube. Keep the dedicated domain optional and preserve the existing assistant resources.
- Pin `frontend:v1.3.41@sha256:4a51fb48436b099efb1b5e7be27e9e8509d52a91e92ea17c94a5bdff0bab5fef` for AMD64 and ARM64. Cube stays on v1.8.26 and AgentEnv stays on v0.1.29.
- After a Helm upgrade with the Cube overlay, run `python3 -B kubecube-chart/hack/cube/verify_cloud_ide.py` from the workspace root with the target kubeconfig and `EXPECTED_CUBE_CONTEXT` set. It checks the running workloads and the active console entry script.

# Chart 1.1.117

- Keep effective denials ahead of mandatory review across session operations, including Helm. Pin Cube v1.8.26.

# Chart 1.1.116

- Show inherited session grants and defer unresolved targets in previews. Preserve environment labels during approval.
- Pin frontend v1.3.40, Cube v1.8.25 and MCP v0.1.12.

# Chart 1.1.115

- Pin Cube v1.8.24 to serialize Helm session approval snapshots and controller reconciliation.

# Chart 1.1.114

- Move Helm into workspace application delivery. User-confirmed operations use existing permissions. Agent operations follow session policy.
- Pin frontend v1.3.39, Cube v1.8.23 and MCP v0.1.11. Finish any pending workspace Helm approvals before upgrading.

# Chart 1.1.111

- Preserve the Cube v1.8.21 image deployed with 1.1.110 when enabling the Helm console and its nginx route.

# Chart 1.1.110

- Use session permissions for ordinary writes, retain sandbox isolation in Warden, and update resources created by Cube without taking over fields from other managers. Pin Cube v1.8.21.

# Chart 1.1.109

- Combine the merged Helm console with the Cube v1.8.20, Warden v1.8.4 and MCP v0.1.9 images already deployed on the Cube pivot.

# Chart 1.1.108

- Pin the AMD64 console built from 4e9893cf with workspace Helm management, platform governance and the merged session permission changes.

# Chart 1.1.107

- Pin AgentEnv and the tool exporter to the existing v0.1.28 release in the Cube overlay. Keep the Helm console, Cube and MCP image references from 1.1.106.

# Chart 1.1.106

- Update Cube to v1.8.19 and MCP to v0.1.8 for session approval of resource apply and delete.

# Chart 1.1.105

- Update Parallels ARM64 images for resource group approval and target-aware session previews.
- Merge the independently verified chart changes with the workspace Helm changes below.

# Chart 1.1.104 (independent verification)

- Check the approvals subresource when showing change request actions in the console.

# Chart 1.1.103 (independent verification)

- Allow change requests to enter Pending and omit the password hash from user creation audits.

# Chart 1.1.103

- Update Parallels ARM64 images for session permissions, effective previews and live MCP refresh.

# Chart 1.1.103-helm.2

- Update the published AMD64 Cube and frontend images to `v1.8.16-helm.2862415f-amd64` and `v1.3.35-helm.b0df2f1-amd64`.

# Chart 1.1.103-helm.1

- Allow Helm workspace actions to wait for readiness and accept base64-encoded offline charts through the console proxy.
- To enable workspace Helm, supply the corresponding Cube and frontend images through `global.images.kubecube` and `global.images.frontend`. The default published image pins are unchanged.

# Chart 1.1.102

- Retain existing Cloud IDE settings and externally managed AgentEnv assistant resources on upgrade.

# Chart 1.1.100

- Preserve the resource group name in form handoffs and include the existing assistant launcher in the published AgentEnv image.

# Chart 1.1.98

- Pin the AMD64 Cube and console images for assistant form drafts and single-use platform MCP handoffs.

# Chart 1.1.97

- Pin the AMD64 console with the session permission, target preview and approval reset fixes.

# Chart 1.1.96

- Support one-use HTTPS ticket exchange and streaming VS Code assets on an optional wildcard host. The default console path stays enabled. Use a single AgentEnv replica and a matching certificate.
- Add a read-only [post-upgrade check](hack/cube/verify_cloud_ide.py) for the repository Chart and enabled Cube overlay. From the repository root, set `KUBECONFIG` and `EXPECTED_CUBE_CONTEXT` for the reviewed cluster, then run `python3 -B kubecube-chart/hack/cube/verify_cloud_ide.py` with PyYAML, Helm 3 and kubectl installed. Check the HTTPS health endpoints separately.

The [Cube overlay](values/envs/cube.yaml) pins these Cloud IDE images for Chart 1.1.96.

- `agentenv:v0.1.28@sha256:bd05402e5ba66b212caa7d731565510aa2dcd643b6928d3a2a0ab13585780883`
- `agentenv-envd:v0.1.10@sha256:b204cbfeed53931e8fd0c5caa980771c1850c67757fb0f09ca97b422646cbb4e`
- `agentenv-ide-vscode:v0.1.4@sha256:d0e5cee2c775a50ce87156f06ebc1ba87262984250ea50546e18bd6eb9c2f6e6`
- `frontend:v1.3.31-amd64@sha256:2b7939f88e232d9510aa298df82c723b00ca84213051f81416beb398aaa0928e`

# Chart 1.1.95

- Keep the verification port in the environment NetworkPolicy when VS Code starts or stops and when AgentEnv reapplies the policy. Only environments configured for formal QA receive this port.

The [Cube overlay](values/envs/cube.yaml) pins these Cloud IDE images for Chart 1.1.95.

- `agentenv:v0.1.27@sha256:238b63567b25194afc35ee390153f570ed4bdf84a6ca0b0f75ee2163ef352208`
- `agentenv-envd:v0.1.10@sha256:b204cbfeed53931e8fd0c5caa980771c1850c67757fb0f09ca97b422646cbb4e`
- `agentenv-ide-vscode:v0.1.4@sha256:d0e5cee2c775a50ce87156f06ebc1ba87262984250ea50546e18bd6eb9c2f6e6`
- `frontend:v1.3.31-amd64@sha256:2b7939f88e232d9510aa298df82c723b00ca84213051f81416beb398aaa0928e`

# Chart 1.1.94

- Use agentenv v0.1.25 to preview and reset pooled IDEs through the orchestrator that owns the active lease. Reject mismatches before changing environment state.

The [Cube overlay](values/envs/cube.yaml) pins these Cloud IDE images for Chart 1.1.94.

- `agentenv:v0.1.25@sha256:6064605885273fa6ad69c5aa226651a6b52fd67f5f4ff2c97f3a43c18aeb45a3`
- `agentenv-envd:v0.1.10@sha256:b204cbfeed53931e8fd0c5caa980771c1850c67757fb0f09ca97b422646cbb4e`
- `agentenv-ide-vscode:v0.1.4@sha256:d0e5cee2c775a50ce87156f06ebc1ba87262984250ea50546e18bd6eb9c2f6e6`
- `frontend:v1.3.31-amd64@sha256:2b7939f88e232d9510aa298df82c723b00ca84213051f81416beb398aaa0928e`

# Chart 1.1.93

- Use agentenv-ide-vscode v0.1.4. Include the extension identity, version and display name in the Simplified Chinese language pack index so the workbench can load remote extensions. Repair incomplete indexes on IDE startup.

# Chart 1.1.92

- Use agentenv-ide-vscode v0.1.3. Remove references to missing browser entry points from installed extension manifests when Node.js bundles are available.

# Chart 1.1.91

- Use agentenv v0.1.24 to serialize IDE and formal QA starts for each environment. Wait for terminating IDE Pods to exit before admitting QA.

# Chart 1.1.90

- Use agentenv v0.1.23 for the controller and tools initializer. Keep short-timeout IDEs active while the workbench is connected and recheck activity before idle cleanup.
- Prefix new pooled StatefulSet claim templates with the environment ID so normal teardown removes dynamically provisioned volumes.
- Set `appVersion` to `1.8.14` to match the Cube overlay. The default control plane image remains `cube:v1.8.13-amd64`.

# Chart 1.1.89

- Use agentenv v0.1.22 for the controller and tools initializer. New IDE pods report readiness only after code-server responds on loopback.

# Chart 1.1.88

- Use agentenv-ide-vscode v0.1.2. Index the offline Simplified Chinese language pack in the mounted user data directory before starting the workbench.

# Chart 1.1.87

- Use agentenv v0.1.21 for the controller and tool initializer. Pass the configured Cloud IDE policy to the shared TTL reaper.
- Use envd v0.1.10 for the final WebSocket hop to code-server and agentenv-ide-vscode v0.1.1 for the Simplified Chinese workbench.

# Chart 1.1.86

- Align ARM64 session permissions, previews and rebuild behavior with MCP discovery.
- Reuse the externally managed agentenv-assistant Secret, Service and NetworkPolicy on Cube without changing their ownership.
- Add the optional AgentEnv VS Code companion, workspace storage settings, resource profiles, idle timeout, access checks and an IDE-specific streaming proxy.
- Align the Cube overlay with release 1.1.85 revision 90 for cube v1.8.14-amd64 and mcp v0.1.5-amd64. Keep the existing Ubuntu runtime v0.1.8.
- Update frontend to v1.3.31-amd64, agentenv and the tools initializer to v0.1.20, envd to v0.1.9 and add agentenv-ide-vscode v0.1.0.

# Chart 1.1.84

- Show effective AgentEnv tools in the shared ARM64 session preview.

# Chart 1.1.83

- Preserve mixed session targets and approve pinned application environment operations on ARM64.

# Chart 1.1.76

- Use ApplicationEnvironment for approval of application environment operations on ARM64.

# Chart 1.1.75

- Skip pipeline stages without a Job during cancellation and log collection on ARM64.

# Chart 1.1.74

- Use the verified namespace placement for ordinary session environment creation on ARM64.

# Chart 1.1.73

- Pin the ARM64 envd runtime for the existing browser tools.

# Chart 1.1.72

- Align the 57 user and 38 fixed environment tools, discovery and owner approvals on ARM64.

# Chart 1.1.71

- Pass file and process log queries through the ARM64 local AgentEnv proxy.

# Chart 1.1.70

- Pin MCP for ordinary session discovery and AgentEnv for file reads on the ARM64 pivot.

# Chart 1.1.69

- Allow native AgentEnv tools on ordinary sessions and pin the ARM64 pivot images in values/envs/parallels-arm64/cube.yaml.

# Chart 1.1.68

- Update Cube to remove obsolete session mode and tool fields from assistant drafts.

# Chart 1.1.67

- Update Cube for scoped approvals and resource group environment calls.

# Chart 1.1.66

- Ship the unified AgentSession schema and the matching Cube, MCP and console images.

# Chart 1.1.65

- Upgrade Cube to v1.8.7 and frontend to v1.3.22-amd64 together. Keep the CRD upgrade hook enabled for administrator approval rules.

# Chart 1.1.64

- Ship Cube v1.8.5, MCP v0.1.2 and frontend v1.3.20-amd64 with the unified session CRDs and decision window. Upgrade all three together. Check for legacy spec.modificationApproval data before upgrading.

# v1.8.3

## Feature
- Port Exposure & Local Agent Dispatch release (`linux/amd64` images on `docker-hub.gitee.work/gitee-test/`):
  - `agentenv:v0.1.18` (`sha256:3704119c247f70cecfc845d50b2d789cac52a2c7e237e18cff2e6ee3c847f032`)
  - `agentenv-envd:v0.1.7` (`sha256:731deeea4a9fc0f364b300cebb3aeaa6cf8f5df395021230bf8e9b472cca44ca`)
  - `frontend:v1.3.19-amd64` (`sha256:eb911973882f49118a39ae6b6a2ce4746ca7f5d767505c90ba6ca36a288c6e67`)
  - `agentenv-runtime-ubuntu:v0.1.7` (`sha256:d8fe7fc9723030dc750ed1de3d69f84b0cb60d3363d76b8ae2b84b2885bead5b`, thin `headless` dsh profile layer on `v0.1.6`)
  - `agentenv-runtime-work:v0.1.2` (`sha256:9f35daaf0d514d6a07bd2667c779215eb597e5486769e0a42e584e29eb01921d`, thin `headless` dsh profile layer on `v0.1.1`)
  - Port exposure: `envd` loopback bridge (`28000–28999`, `port-bridges.json` recovery, legacy hot migration), `socat:18000` Restricted PSS, reserved port blacklist, quota (10), duplicate `409 Conflict`, `AIPool` routing, dual UI status badges & host-matched open link.
  - Local agent dispatch: `env_external` single-environment PAT (default 45 tools, optional `allow_expose` 47 tools), 7 `env_run_*` + `env_unexpose` MCP tools, unlocked headless `dsh` with `final_text` de-noising & `resume_session_id`, `artifact_globs` S3-free collection + `agw_*` REST download, `workspaceLease` coexistence with Mesh/Multica, `GET /v1/mcp-gateway/ca.crt`, console connect modal, and `.agents/skills/agentenv-remote-delegate/`.

## Fix
- Fix `LD-08/LD-09` by shipping the missing `@deepseek-ai/dsh-headless` bundle in the `headless` dsh profile of both runtime images: `agentenv-runtime-ubuntu:v0.1.8` (`sha256:883b7421a0139c9eff7ef5073217371248a037eb6a9ffad2ddc85046feed6595`) and `agentenv-runtime-work:v0.1.3` (`sha256:d1bb06aa56313e2cf3dc2cb7674739179519b0a712206eb5fad6d39466071975`).
- Ship `agentenv:v0.1.19` (`sha256:7c822b914feea2f3353149a047b496caa187851da297fc8d39f98356bfd6fa01`) and `agentenv-envd:v0.1.8` (`sha256:139b902b9a1d572e9c02aec3ba9207c21ce7cd2ea94e7004302114d9826baf26`) with the five E2E defect fixes: PE-13 (pool gateway ingress policy admits only gateway Pods on TCP 18000), LD-05, LD-01, LD-08/LD-09, and LD-10.
- Release formal `linux/amd64` images across all 13 platform and runtime components on `docker-hub.gitee.work/gitee-test/` (built from merged `master` `347fb301` plus CR-16/CR-19 fixes in `pkg/envd`):
  - `agentenv:v0.1.17` (`sha256:caca2d0bbcfad2ef41ae10c6222f5e6b2016f713a3e5c4cdf5aab744292fa3d8`)
  - `agentenv-envd:v0.1.6` (`sha256:af6f5e2bb3bbfa3bfaf0da7fad25fafbec791a92ceff9fc1d2c1c40575e56d99`)
  - `agentenv-browser:v0.1.1` (`sha256:d362449cb14ab06d360da6608323add06db10aaa8120d03191afe18e5d667349`)
  - `agentenv-runtime-ubuntu:v0.1.6` (`sha256:b0f5933de678430218880bb6b7ad0bd6a2c84484dbe895665d65ed91b4e867c5`, promoted from identical `cr-a656f3a1-amd64`)
  - `agentenv-runtime-work:v0.1.1` (`sha256:d09f1eb7d3df507d1194bfdc8f76d0d43513de4966783a5029f66b0d475fd363`)
  - `cube:v1.8.4` (`sha256:06f2750a7c8170e72cd9fe5a38a4a26f796c598d2cc3b0b0fdf9dd9c1ad61b5f`)
  - `warden:v1.8.3` (`sha256:b2a2d71472009cf8a3d66a57785c4486526dc517b92982154325569e44c4542b`)
  - `mcp:v0.1.1` (`sha256:572832c4d18df9b17e4b4b071b142debff067ec685fa8c725a7253e2f9ba08ca`)
  - `frontend:v1.3.18-amd64` (`sha256:8a50dab2f29769ed35769e137d9092e3fda5da04c03bfa82a7276763e5c4b60c`)
  - `audit:v1.2.1` (`sha256:871af4d5e5aab6187d71d568dbf046a105c79f410d6b919942d30c1725963d4c`)
  - `webconsole:v1.3.1` (`sha256:465c87bf46947b072e5d688fc5d5a27893b66c0596c823e4c36c2f4721e51b6d`)
  - `cloudshell:v1.2.7` (`sha256:a54351cecb4673281746bc0f8d1f0a9d505122a4083ff73e84c172856c36862f`)
  - `netmgmt:v0.1.2` (`sha256:9d7dbf0e9c5cf43ecca57fddf088e409a49f0b435882ab445730e67900d5593f`)
  - `envd` fixes: decode numeric/boolean/null `Accessibility.AXValue.value` in `browser_snapshot` (CR-16), and fail closed with `not_installed` when an explicit `CHROME_PATH` override is invalid instead of falling back to system Chromium (CR-19).
- Cube compatibility package 1.1.49-cube.13 rebuilds the AgentEnv envd from
  main `91ce7a8` (adding `/v1/run-capabilities` for the AgentEnv server),
  publishes the existing netmgmt `84cac9e` build as a digest-pinned AMD64
  registry image instead of the node-local `localhost` pin, pins the AgentEnv
  browser, envd and runtime images by digest, and uses the plain
  `main-91ce7a869b` AgentEnv tag. It keeps the Frontend (`fbdbaa4`) and Audit
  (`a1dd7d4`) pins from 1.1.49-cube.12 / 1.1.49-cube.11 and the other
  1.1.49-cube.10 pins. AgentEnv server and envd come from workspace main, which
  lacks the earlier WP5-only work-image, browser-draft and verification
  extensions; the old WP5 images remain in the registry for rollback.
- Cube compatibility package 1.1.49-cube.12 updates only the Frontend so the
  audit page summarizes the active query conditions and omits unset filters.
  All other image pins stay as in 1.1.49-cube.11.
- Cube compatibility package 1.1.49-cube.11 updates the Frontend and Audit images
  so an unfiltered audit page lists every permitted event and both sides agree
  on epoch-millisecond event times. All other image pins stay as in
  1.1.49-cube.10.
- Cube compatibility package 1.1.49-cube.10 refreshes every stale source-built
  image from current main: Frontend, AgentEnv server and tool exporter, Warden,
  Warden-init, Audit, WebConsole and CloudShell, and moves the AgentEnv tool
  runtime to `agentenv-runtime-ubuntu:cr-a656f3a1-amd64`. Cube and MCP stay at
  `main-ec242ee25d`; the existing envd, AgentEnv runtime/browser images and
  local netmgmt image are retained.
- Cube compatibility package 1.1.49-cube.9 updates Cube, MCP and Frontend,
  retains the WP5 AgentEnv image and aligns the MCP proxy and AgentSession schema.
- Cube compatibility package 1.1.49-cube.8 updates Frontend and AgentEnv
  for inheriting or choosing an AI working environment model and receiving
  task results through the local runtime proxy.
- Cube compatibility package 1.1.49-cube.7 expires pending read requests
  at their deadline and limits `validate_change` to eligible sandbox sessions.
- Cube compatibility package 1.1.49-cube.6 updates only the Cube image to
  exclude Secrets from resource group counts, matching the member list.

## Feature
- Chart 1.1.61 ships the optional AgentSession `spec.agentEnvGateway` field. The console proxy accepts 4 MiB MCP requests and allows five-minute environment commands to return their results.
- Cube compatibility package 1.1.49-cube.7 adds human-reviewed Deployment
  creation and deletion requests for tenant sessions. Before the Helm upgrade,
  run `hack/cube/upgrade-deployment-tools.py --apply` to extend the tool name
  enums in five existing CRDs. Follow the [Cube upgrade steps](README.md#upgrading-the-existing-cube-cluster).
- Chart 1.1.60 and Cube compatibility package 1.1.49-cube.5 support additional
  source workspaces for the managed AI pool via `agentenv.local.aiSourceNamespaces`.
  The list defaults to empty. The Cube overlay enables `mesh-runtime` alongside
  the local workspace. Each caller still needs deployment creation rights in
  the source workspace. The Cube package pairs the template selector with
  AgentEnv migration 0028. Back up the database before upgrading and check
  the runtime template choices in each configured workspace afterwards.
- Cube compatibility package 1.1.49-cube.4 keeps the revision 64 frontend
  alongside the scoped MCP resource reads introduced in 1.1.49-cube.3.
- Cube compatibility package 1.1.49-cube.3 updates Cube and MCP so tenant
  and project sessions can discover their scope and list selected resources
  within the caller's permissions. It retains the frontend, AgentEnv server,
  tool exporter and runtime images from revision 63.
- Chart 1.1.59 compares protocol grants for each external peer together so
  allowing all protocols after a policy deletion no longer warns of a loss
  of TCP access on the Parallels ARM64 test pivot.
- Chart 1.1.58 keeps long policy names visible when editing them on phones
  in both the wizard and the form on the Parallels ARM64 test pivot.
- Chart 1.1.57 updates the Parallels ARM64 network policy images to keep
  permission checks readable on phones and distinguish missing Calico APIs
  from denied access.
- Cube compatibility package 1.1.49-cube.2 pins Cube and MCP images that
  respect the session scope when discovering resource groups. Upgrade the
  Cube pivot with the matching `values/envs/cube.yaml` overlay.
- Chart 1.1.54 updates the Parallels ARM64 console to keep both endpoints
  of a policy port range visible on narrow screens.
- Chart 1.1.53 pins the compact network policy console on the Parallels
  ARM64 test pivot. The network management backend remains unchanged.
- Chart 1.1.52 adds a Parallels ARM64 environment overlay for the tested
  frontend and network management images. Keep it last in the values list
  when upgrading that test pivot. See the README for verification steps.
- Chart 1.1.51 uses transient hook identities for certificate staging and
  validating webhook registration. The member can bootstrap without any
  mounted operator kubeconfig. Certificate generation no longer traces keys.
- Chart 1.1.50 routes local AI sessions to the in-cluster MCP endpoint
  when no external endpoint is set. Only AI runtime Pods in the configured
  pool can use the additional path, restricted to TCP 8090.
- Chart 1.1.49 can bind a read-only, node-local archive volume for AgentEnv
  on a single-node offline install. Set `agentenv.toolImportNode` only for
  the bundled archive. External import claims remain supported.
- make the hotplug monitoring Alertmanager secret-hook image configurable:
  `global.images.kubectlTools` accepts a full repository:tag reference and the
  template splits it into the addon's repository and tag. The default stays the
  amd64 `docker.io/kubecube/kubectl-tools:1.21.0`; an offline arm64 bundle can
  point it at the project's arm64 kubectl-tools image without editing the chart.
- Chart 1.1.48 adds the local dedicated-namespace pool for `dedicated_ns` and AI
  working environments: `agentenv.local.namespacePool` defaults to
  `agentenv-isolated-0` and `agentenv-isolated-1`; each pool namespace gets its
  own namespaced Role/RoleBinding, ResourceQuota, LimitRange and optional
  isolation NetworkPolicy; the backend receives
  `AGENTENV_LOCAL_NAMESPACE_POOL` and a configured
  `AGENTENV_POOL_PROXY_SOURCE_CIDRS`. The pool is provisioned only in local mode,
  and the pool namespaces are retained while the Role/RoleBinding are revoked
  when local mode is disabled. This carries the rev19 pool work onto the
  current mainline identity, MCP and embedded tool-source chart.
- Chart 1.1.48 (Cube compatibility package `hack/cube/kubecube-1.1.48.tgz`) merges
  the Observer/Work deployment templates (`agentenv.delivery`,
  `agentenv.verification`, `agentenv.work`, `agentenv.archive`, guarded off when
  reusing legacy values), archive nginx upload limits, tool-source `nameOverride`
  and OCI pull-secret/egress updates, expanded AgentEnv shared-runtime Role
  rules, ChangeRequest approval/cancel/land RBAC split, and updated CRDs on top
  of the Cube 1.1.47 compatibility base. `values/envs/cube.yaml` enables
  `agentenv.work` with fail-closed `draftURLs: []`; set
  `global.images.agentenvRuntimeWork` and updated `linux/amd64` image tags
  before upgrading Cube.
- Chart 1.1.41 selects frontend v1.3.9-multi for the separate LLM configuration page.
  For offline upgrades, mirror `docker-hub.gitee.work/gitee-test/frontend:v1.3.9-multi`
  before running `helm upgrade`. Verify that 智能体环境 includes LLM配置.

## Fix
- Chart 1.1.56 updates the default frontend to v1.3.17-multi, AgentEnv to
  v0.1.16, and envd and the Ubuntu runtime to v0.1.5. The Cube overlay keeps
  its verified digests and compatibility package.
- Grant the AgentEnv shared-runtime Role the minimal permissions for Services,
  ConfigMaps, Secrets, PVCs, Pods, `pods/proxy`, workloads (Deployments,
  StatefulSets, DaemonSets, Jobs), NetworkPolicies, Ingresses,
  AgentEnvironments and ResourceGroup reads across
  `agentenv.cubeServiceAccount.sharedNamespaces`
- Chart 1.1.42 merges the AgentEnv local-orchestrator identity work with the
  Helm-provisioned identity and embedded tool source: with
  `agentenv.cubeServiceAccount.create` enabled and no supplied credentials the
  Helm-provisioned identity takes precedence; set it to false to select the
  local identity in `agentenv-workloads`.
- restore `create` on every AgentEnv local-orchestrator resource the client
  creates with server-side-apply PATCH: Kubernetes checks both `create` and
  `patch` when PATCH creates an absent object, so removing `create` made the
  first environment anchor fail with 403 (observed on env-10e0c831). Keep
  `get`/`patch`/`delete` plus that required `create`, no `update` except
  `pods/proxy` (PUT seed/env sync), and no wildcard; the regression check now
  asserts this SSA `create` requirement explicitly.
- align the AgentEnv local orchestrator Role with `platform/local_service.go`:
  ordinary workspace resources carry only get/patch/delete (GET/PATCH/DELETE),
  Pods are get/list only (no watch), and `pods/proxy` carries get/create/update so
  the PUT seed/env path is allowed; remove `agentenvironments` create/update and
  every other verb the local service never calls. Keep the workspace Namespace
  across Helm disable, mode switch and uninstall with
  `helm.sh/resource-policy: keep`, and mark it
  `kubecube.io/agentenv-workspace: "true"` so a later enable refuses to adopt an
  unrelated existing namespace. Preserve the platform-written tenant/project
  space labels unless workspace ownership is configured explicitly.
- add the AgentEnv local pivot-cluster service identity mode: when
  `agentenv.cubeServiceAccount.create` is false and no explicit
  `agentenv.cubeServiceAccount` AK/SK pair is configured, the `agentenv` backend
  runs as the dedicated `agentenv-orchestrator` ServiceAccount with its Projected, rotated token mounted only at the standard
  in-cluster path; the token is bound by a minimal namespaced Role in
  `agentenv-workloads` (no Namespace creation, no ClusterRole/RoleBinding, no
  wildcard, no platform-admin grant). Explicit AK/SK deployments keep the
  legacy key-exchange mode; the local mode accepts only local pivot-cluster
  `space_shared` placement, passes `AGENTENV_LOCAL_NAMESPACE` and
  `AGENTENV_LOCAL_CLUSTER` to the backend, and preserves a platform-written
  workspace ownership label set across upgrades. `agentenv.local.workspace`
  tenant/project labels make the workspace selectable as a real project space
  without sharing it across tenants.
- AgentEnv v0.1.4 limits automatic stream usage options to Chat Completions so Codex Responses requests pass through unchanged.
- Provision an AgentEnv orchestration identity with Helm and scope shared runtime
  permissions to the namespaces in `agentenv.cubeServiceAccount.sharedNamespaces`.
- Allow AgentEnv to load its KubeCube user key pair from a dedicated Secret.
  The Cube compatibility package and preflight require both keys for shared runtime creation.
- Chart 1.1.40 selects frontend v1.3.8-multi to keep tenant changes on the runtime template list.
- Chart 1.1.39 merges the workspace hotplug monitoring, Alertmanager/alertconfig
  and ingress Service fixes with Gitee's image updates (cube v1.8.3, frontend
  v1.3.7-multi, AgentEnv v0.1.2, Ubuntu runtime v0.1.2, netmgmt v0.1.1) and
  netmgmt policy profiles; both trees had independently reached 1.1.38 with
  different content, so the merged chart takes the next patch version.
- make the bundled ingress controller's Service type configurable through
  `global.ingressControllerServiceType` (default stays `LoadBalancer`), so an
  installation with no cloud load balancer can select `NodePort` instead of
  leaving the Service pending forever
- point the hotplug monitoring and logseer components at the project's
  published images: Alertmanager and Prometheus use
  `docker.io/kubecube/alertmanager:v0.21.0` and
  `docker.io/kubecube/prometheus:v2.26.1`, the Alertmanager pre-install secret
  hook uses the amd64 `docker.io/kubecube/kubectl-tools:1.21.0` instead of an
  arm64-specific tag, and logseer uses
  `docker.io/kubecube/logseer:v2.3.0` and `logseer-tools:v2.3.0`. The legacy
  bitnami tags and the `hub.c.163.com` images are no longer pullable
- render the logagent component with `containerRuntime: containerd`, so its
  DaemonSet mounts `/run/containerd/containerd.sock` instead of a Docker socket
  that is absent on the control-plane node; it tolerates every node, so the
  Docker default cannot start there
- grant the warden's chart-install role only the monitoring resources and
  dashboard objects the current monitoring chart actually creates (no wildcard,
  no list/watch, no unrelated quota-cleanup permission)
- use the project's patched kube-webhook-certgen image for the monitoring
  addon: the chart's jettech:v1.5.1 cannot find the Kubernetes 1.28
  admissionregistration webhook during its post-install patch hook
- rewrite the monitoring addon's default Alertmanager route from the newer
  root `matchers` form to a child `match` route accepted by the bundled
  Prometheus Operator 0.47 / Alertmanager v0.21; otherwise the operator
  rejects the generated Secret and never creates the StatefulSet
- own the Alertmanager runtime configuration in a Helm-rendered Secret of the
  main release and point the monitoring addon's Alertmanager CR at it with
  `useExistingSecret`/`configSecret`; this avoids the addon chart's
  pre-install-only Secret hook, so every Helm upgrade maintains the config
- allow the warden's alertconfig controller to watch and materialize
  `AlertmanagerConfig` objects (get/list/watch on the source, create/update/
  delete for space copies); without this the controller logged a continuous
  Forbidden informer error
- Chart 1.1.38 selects cube v1.8.3 to fix WebSocket upgrades through the cluster proxy, including noVNC.

## Feature
- Chart 1.1.37 selects frontend v1.3.7-multi for runtime template copying.
- Chart 1.1.36 uses AgentEnv and the Ubuntu runtime v0.1.2 with frontend v1.3.6-multi for provider-bound CLI catalogs, per-model Responses support and offline DSH profiles.
- Frontend v1.3.5-multi distinguishes runtime bootstrap failures from Pod readiness and refreshes provisioning status.
- Frontend v1.3.4-multi uses searchable workspace tenant lists for Multica and Mesh credentials.
- Frontend v1.3.3-multi validates runtime names and checks manually entered source namespaces before provisioning.
- Frontend v1.3.2-multi loads mock data only in mock mode so the login page can open on HTTP NodePorts without crypto.randomUUID.
- Chart 1.1.31 pairs AgentEnv v0.1.1 with frontend v1.3.1-multi for independent Multica and Mesh configuration in environment templates.
- Chart 1.1.30 selects netmgmt v0.1.1. Use `netmgmt.policyProfile` to verify
  Calico or Cilium or to explicitly disable writes. The VM overlay selects Calico.
- route the two MCP surfaces by exact path: `/mcp` stays on the optional
  resource MCP component, while `/mcp/platform` goes to cube and remains
  available when `global.componentsEnable.mcp` is off; the two credentials
  cannot cross surfaces through nginx.
- add the `ChangeApprovalPolicy` CRD and its validating webhook to the chart,
  and grant the platform ServiceAccount the object verbs it uses to read and
  manage the singleton change-order quorum policy.
- share an independent `KUBECUBE_MCP_ENVIRONMENT_SECRET` between cube and
  agentenv for the bounded internal environment grant: the chart generates the
  `kubecube-mcp-environment` Secret when missing, preserves it on upgrade, and
  references it only from those two Deployments. Cube receives the internal
  endpoint `http://agentenv.<namespace>.svc.cluster.local:8080/mcp/internal/environment`
  as `AGENTENV_MCP_INTERNAL_URL`; agentenv verifies grants with the shared key
  and receives no permission to mint resource MCP session tokens.
- document what the agentenv platform identity needs from KubeCube: `list
  resourcegroups` in group namespaces for the anchor template-policy checks and
  the explicit legacy-anchor migration, plus get and patch on the recorded
  environment resources the migration adopts.
- embed the session's modification-approval policy in the `AgentSession`
  itself (`spec.modificationApproval`): default action, timeout, allowed request
  tools and default-approved declared group members with tools; the session
  owner may configure it at creation or through the session policy endpoint,
  clearing it removes the policy, and it travels with the session (revoke keeps
  it inert; deleting the session removes it). Creating a terminal same-name
  session with `recreate: true` replaces the old record and inherits the old
  policy by default; cloning copies it to a new-name session. Tenant, project
  and platform `ModificationApprovalPolicy` objects are administrator guardrails
  only and reject session scope or default-approved members
- let the embedded session-policy default approval skip human consent and
  authority approval: matching requests start with the single execution claim,
  execute once as the session owner with the owner's live member RBAC checked at
  save and execution time, and record the session reference (not a standalone
  policy object) in `status.defaultApproval.policy`, `status.policies` and audit
  (`AgentSession.Create/Update/DeleteModificationApproval`, `AgentSession.Rebuild`)
- validate modification requests and their restrictive approval policies at
  admission, and wire both validating webhooks through the chart webhook
  configuration
- grant the cube service account full access to
  `modificationrequests` (including its status subresource) and
  `modificationapprovalpolicies`, so human decisions and the lease/deadline
  reconciler can record their results
- ship the `modificationapprovalpolicies.app.kubecube.io` and
  `modificationrequests.app.kubecube.io` CRDs so atomic, content-bound agent
  modification requests and their restrictive approval policies can be stored
  without a release upgrade recreating an existing definition from scratch
- note in `mcp.args.defaultSessionTTLSeconds` that the platform ceiling is now 24 hours (unless the group object sets a smaller `maxSessionTTL`), while an AI working environment can request an effectively unlimited lifetime through its own API
- carry the `agent_environment` tool in the app-group CRDs so an AI session can be granted its resource group's isolated agent environment, and add the optional `kubecube.env.agentenvGroupMCPURL` value (default derived from `agentenv.publicBaseURL` or the console OAuth host plus `/api/v1/agentenv/mcp/group`) for the endpoint the cube agent surface advertises
- add the layered values layout under `values/`: role profiles in
  `values/profiles/`, cluster topology overlays in `values/envs/`, and private
  `*.secret.yaml` / `*.secrets.yaml` credential overlays that are ignored by Git
  and chart packaging; replace the root `values-vm-full.yaml` with
  `values/envs/vm-local.yaml`
- add `global.imageRegistryOverride` for mirroring every chart image, including
  subchart and third-party images, extend `global.nodeSelector` and
  `global.tolerations` across platform workloads and hook Jobs, and add
  `global.storageClass` fallbacks for bundled agentenv storage
- derive preview DNS and ingress addresses from `global.nodeIP` when their
  dedicated values are empty, make the `agentenv-preview-dns` Service type and
  `hostPort` configurable, and support storage class overrides for bundled
  agentenv storage
- generate and preserve `kubecube-jwt-secret`, preserve `kubeconfigs` and
  `agentenv-secrets` data through upgrade `lookup`, and support
  `global.existingJwtSecret` and `global.existingKubeconfigsSecret`
- add the `resourcegroups.ai` catalogue item (`resourcegroups/ai`) and grant it
  to the built-in platform, tenant and project administrator roles so the
  console's one-action AI working environment can open preset-bounded sessions
  without granting raw `agentsessions.manage`; `agentenv.mcpURL` names the cube
  MCP endpoint injected into an AI environment, defaulting to
  `agentenv.publicBaseURL/mcp` or the OAuth console host plus `/mcp`; when a
  persistent store is enabled and `agentenv.encKey` is empty, the chart now
  generates and preserves an encryption key instead of failing, and bundled
  PostgreSQL is enabled by default for the optional component.
- ship the `agentsandboxnetworkpolicies.app.kubecube.io` CRD and grant the
  platform service account and the built-in platform administrator the access
  the sandbox controller and console need to configure sandbox egress policy;
  the member credential can also update a sandbox's NetworkPolicy when that
  policy changes
- ship the agent MCP component behind `global.componentsEnable.mcp` (default
  `"false"`): the chart creates the `kubecube-mcp-token` Secret with
  `lookup`+`randAlphaNum` so the signing key survives upgrades and never appears
  in values, cube and the new `kubecube-mcp` Deployment both read it through
  `secretKeyRef`, the component runs with a token-less ServiceAccount and a
  NetworkPolicy that allows only the console's nginx in and cube's HTTPS port
  out, and the console's nginx exposes `/mcp` on the existing HTTPS NodePort.
  The app.kubecube.io CRDs and the platform side of the surface are not gated by
  this switch
- add the Ubuntu agent runtime image (`agentenv-runtime-ubuntu`) to
  `global.images` and `images.list`; the agentenv control plane seeds four
  ready-to-use environment templates for Claude Code, Codex, OpenCode and DSH,
  each starting the Multica daemon when `MULTICA_SERVER_URL` and
  `MULTICA_TOKEN` are supplied
- harden the optional `agentenv` chart manifests: remove duplicate `agentenv:`
  blocks from `values.yaml`, switch bundled PostgreSQL to official
  `postgres:16-alpine` with `pg_isready` probes, expose dedicated Pod-facing
  LLM proxy port `8081` alongside `:8080`, enforce non-placeholder `encKey`
  when a persistent DB is enabled, wire `SOCAT_IMAGE`/`PIVOT_CLUSTER`/conditional
  `AUDIT_URL`, harden container `securityContext`, and use nginx
  `$connection_upgrade` plus `client_max_body_size` for `/api/v1/agentenv/` and
  `/mcp`
- add the optional `agentenv` component (`kubecube-agentenv`, `envd`,
  `agentenv-browser`, and tiered `agentenv-runtime-{node-python,java,go}`
  images) behind `global.componentsEnable.agentenv`, including feature-config
  flag gating, nginx WebSocket/SSE reverse proxy locations (`/api/v1/agentenv/`
  and `/mcp`), and optional bundled PostgreSQL storage
- default `agentenv.preview.baseDomain` to `mesh.com`; operators must
  wildcard-resolve `mesh.com` to the reachable ingress endpoint
- add an optional standalone CoreDNS under `agentenv.preview.dns` that
  answers `*.<baseDomain>` with `ingressIP` and publishes DNS on `hostPort`
  of its node, so a client needs only a per-domain resolver entry pointing at
  `dnsIP`
- grant the platform the Cilium CRDs — network policies, cluster-wide network
  policies, endpoints, identities and nodes — beside the calico ones it already
  held. Cilium is the CNI the installer now installs by default, and a member
  cluster is still free to run calico
- tolerate both `node-role.kubernetes.io/master` and
  `node-role.kubernetes.io/control-plane` taints on every platform deployment
  and the metrics-server subchart, so the chart schedules on kubeadm ≥1.25 and
  k0s ≥1.33 control-plane nodes without extra flags
- replace image pin to docker hub
- configurable sso identity providers, with the private half kept in a Secret
- enable api version conversion by default
- declare the vendored subcharts, so helm lint verifies them
- remove HNC. Tenancy is carried by kubecube.io/namespace-owner and its two
  derived labels instead of the HNC protocol, a project's AlertmanagerConfigs
  and the Secrets they reference are materialised by warden instead of being
  propagated, and a tenant's deletion cascades to its projects instead of being
  refused.
- member clusters can run the cloud shell: a shell that does not run in the pivot
  fetches the user's kubeconfig from the pivot's NodePort, and the member install
  example enables the component
- serve the console through the chart's nginx configuration with a `/healthz`
  endpoint and a `/` redirect to `/public/`, and split its cache policy: the
  entry `index.html` is never cached while the content-hashed files under
  `public/assets/` are cached as immutable. The deployment probes `/healthz`
  instead of the SPA entry
- allow `frontend.image` to override the console image with a full reference,
  so the console can be published to a different registry than the platform
  images without moving the other components. This fork publishes it to
  `ghcr.io/bjgym/kubecube-front` because the Docker Hub `kubecube/frontend`
  repository is not writable from this workspace; the default is pinned to a
  `sha-<commit>` tag, not `latest`. The pinned tag tracks the console release that
  contains the density, responsive table, single-source policy, lazy-loading and
  root-layout changes
- allow `cloudshell.image` to override the CloudShell image with a full
  reference. The multi-arch image is built and published from
  `kubecube-webconsole` by the `publish-cloudshell-image` workflow, pinned to a
  `sha-<commit>` tag, so CloudShell no longer depends on an image built only on
  the verification host
- run the single-replica `webconsole` Deployment with the `Recreate` strategy.
  Its readiness probe reports ready only while the pod holds the leader-election
  lease, so a default rolling update deadlocks with the new pod waiting for a
  lease the old pod still holds
- grant the webconsole ServiceAccount `pods/exec` in the platform namespace
  through a namespaced Role and RoleBinding. The pivot CloudShell is a pod in
  that namespace and the webconsole reaches it with its own identity; without
  this rule the session opens and immediately closes with a 403
- add the network management component behind
  `global.componentsEnable.netmgmt`, off by default. Its ServiceAccount,
  Deployment and Service render only when both `netmgmt` and `kubecube` are
  enabled, so a member cluster never gets them even if its values turn the
  component on. The pod gets no Kubernetes identity: the ServiceAccount and the
  pod disable token automounting, no Role/RoleBinding/ClusterRole/ClusterRoleBinding
  or Secret is created, and the only mount is cube's `ca.crt` at
  `/etc/cube-tls/ca.crt` (never `tls.key`, never a kubeconfig). It talks to cube
  over verified HTTPS (`CUBE_URL`, `CUBE_CA_FILE`, `CUBE_TLS_SERVER_NAME`) and
  its Service is cluster-internal only
- add the console nginx route `^~ /api/v1/netmgmt/` with the full
  `netmgmt.<namespace>.svc.cluster.local:8080` upstream, a per-request
  `kube-dns` resolver, `proxy_pass $upstream$request_uri` and
  `Host`/`X-Forwarded-Host`/`X-Forwarded-Proto` from the browser request. The
  upstream is a variable, so nginx starts, passes `nginx -t` and serves every
  other route while the component's Service does not exist
- terminate browser TLS in the console nginx: `frontend.tls.enabled`,
  `frontend.tls.secretName` and `frontend.tls.httpsNodePort` (30444; 30443 is
  already `kubecube-nodeport`'s HTTPS port) render an HTTPS server and an HTTP
  80 redirect that keeps `location = /healthz` served directly, so the HTTP
  liveness/readiness probes keep working. On the HTTPS server both
  `/api/v1/cube/` and `/api/v1/netmgmt/` force `Secure` on the `Authorization`
  `Set-Cookie` while leaving its `HttpOnly`/`SameSite` attributes as sent, so
  alternating between the console and the component cannot downgrade the
  session cookie
- publish `data.netmgmt` in `kubecube-feature-config`, so the console hides the
  component's tab and page when it is off, and add a `checksum/nginx-config`
  annotation to the frontend Deployment because the nginx ConfigMap is mounted
  with `subPath` and would otherwise never reach a running pod

## BugFix
- the onboarding identity is no longer a chart-owned `kubecube-onboard`
  ServiceAccount and create-only ClusterRole. The platform creates one
  `kubecube-onboard-<hash>` ServiceAccount per member, bound to this chart's
  `warden-role` plus a ClusterRole that allows `get`/`patch` only the `Cluster`
  named for it. Removing the static account also avoids Helm being unable to
  adopt an object the platform had created on an earlier version
- `kubecube.env.memberImageRegistry`, `memberImageProject` and `memberImageTag`
  (rendered as `KUBECUBE_IMAGE_REGISTRY`, `KUBECUBE_IMAGE_PROJECT` and
  `KUBECUBE_IMAGE_TAG` on the cube deployment) tell the generated onboarding
  command where a member pulls platform images; point them at the pivot's
  built-in registry so an online member needs no hand-edited `install.conf`
- give the netmgmt Cube URL a trailing dot and strip it from the TLS server name, so a
  pod resolver search suffix cannot rewrite the internal FQDN to a proxy IP
- use `docker-hub.gitee.work/gitee-test` for the 27 manifest images, including the local-path helper and MCP smoke images. Before upgrading, mirror the updated `images.list`, review full image overrides and the sandbox registry allowlist, then check `helm template` with your environment values
- clean up the pre-upgrade Job and its ConfigMap before recreating them, so a
  failed or timed-out upgrade can be retried
- route the preview DNS templates through `kubecube.valueEnabled`, so boolean
  and string component switches render the same resources
- let the platform administrator declare group members. `aggregate-to-platform-admin`
  now carries `resourcegroups/members`, and `resourcegroups.scope` is grantable
  at the platform level, so the account that creates a group can perform the
  human act that moves it from `Pending` to `Ready`. Reviewing a permission
  request (`agentpermissions.review`) stays at the tenant and project levels
- keep nginx redirects relative (`absolute_redirect off`) in the console server blocks. The
  console is published on NodePorts other than 80/443 (HTTP 30080, HTTPS 30444), and nginx's
  default absolute redirect drops the port: `GET /` answered `302 Location:
  https://<host>/public/`, which the browser cannot reach, so opening the console root failed.
  The redirect to `/public/` and the HTTPS-upgrade redirect (which spells out the external
  port) both work after the change
- pin `frontend.image` (and the matching `images.list` line) to the console image
  the publish workflow produced for the host-adapter commit
  `sha-f1f4be1c00056e902eab2fa06f206795f0603909`, so a deployed console actually
  carries the network-management tab and loader instead of the previous console
  build
- grant the platform admin and the reviewer read-only (`get`/`list`/`watch`)
  access to `ciliumnodeconfigs.cilium.io`. The netmgmt component can only
  verify the live Cilium write profile - and therefore only enable writes -
  when the caller can read `CiliumNodeConfig` and rule out a per-node override
  of `enable-policy`/`enable-k8s-networkpolicy`. With the narrower Cilium grant
  the profile reads `unknown` and every write stays disabled, which is the
  plan's conservative rule but not what the built-in administrator is supposed
  to hit. The rule is read-only because the platform verifies this cluster
  configuration instead of changing it; netmgmt itself still creates no RBAC
- make `hack/verify-images.sh` resolve a component's full-reference image
  override before comparing against `images.list`. `frontend.image` and
  `cloudshell.image` name a ghcr reference, so the check compared the unused
  `global.images` fallbacks against the list and reported both images missing on
  a correct chart; it now checks the reference the chart actually deploys
- serialize consecutive workspace scope changes. A cluster switch commits its
  URL before the new namespace list is available; a following namespace change
  now waits for that scope to finish applying and the selectors stay disabled
  during the transition, instead of computing the next target from stale state
- make workspace scope changes transactional. The console now navigates to the
  target scope first and commits URL and store only after the router guard
  accepts, so cancelling a dirty-editor prompt leaves both the edit target and
  the current scope unchanged; details return to the same resource list.
  CloudShell labels are pinned to the scope captured when the session opened,
  and `/namespace` is labelled 空间总览 while the selector is 当前工作空间
- remove the duplicate area-switch action from the header. 空间总览, 资源控制台
  and 运维管理 are owned by the sidebar; the header now carries only the current
  area title and account actions
- make the three console areas explicit in the sidebar: 空间总览, 资源控制台 and,
  for manager roles, 运维管理. The space overview and resource pages now have
  distinct titles, returning from platform administration lands on 空间总览, and
  the resource-console landing follows the monitoring feature flag
- keep the resource-console sidebar on the space overview. Switching
  from 运维管理 to 资源控制台 starts at `/namespace`, which used to be the one
  console route without navigation; the page now renders the same sidebar as the
  rest of the console
- fix the CloudShell session end to end. The pivot fallback now uses the
  in-cluster REST config, the webconsole accepts the current account from the
  frontend, the chart grants the webconsole `pods/exec` on the platform
  namespace, and the chroot script resolves the jail user to numeric ids before
  entering it. The frontend and CloudShell image pins move to the commits that
  carry these fixes
- name the metrics-server image after the upstream it is: `metrics-server:v0.7.2`.
  `rancher-metrics-server:v0.4.1-m` publishes only amd64, so on an arm64 node the
  kubelet cannot resolve the manifest list, takes the image for absent, tries to
  pull it, and the pod stays in ImagePullBackOff for the life of the cluster —
  with every usage figure in the console reading zero. The subchart's arguments
  and probes are upstream's own flags, so the upstream image is a drop-in. It has
  to be published as `docker.io/kubecube/metrics-server:v0.7.2` for the online
  path; the offline bundle retags it under its own tag
- grant `nodes/metrics` to the metrics-server ClusterRole. v0.7.x scrapes
  `/metrics/resource`, which the kubelet authorizes as `nodes/metrics`; 0.4.1 read
  `/stats/summary`, so `nodes/stats` was enough. Without it every scrape returns
  403, the pod stays `0/1`, and an install that waits for the release times out —
  the image move above is only complete with this rule
- address the project and tenant webhooks from the release namespace
- scope the resource quota webhook to platform namespaces
- honour global.namespaceOverride
- remove the unused frontend image values
- run the webconsole and audit deployments under the platform service account,
  so webconsole leader election and the audit service's Hotplug watch are
  authorized instead of running as `default`
- grant the platform `bind` and `escalate` on roles and clusterroles: without
  them the API server refuses every binding the platform writes — starting with
  the built-in admin's own, which left the platform with no administrator and no
  way to appoint one
- sync the User CRD in `crds/crds.yaml` with its source in `KubeCube/config/crd/bases`:
  it was missing `spec.scopeBindings` and `status.belongProjectInfos`, so the API
  server pruned every scope binding on write and no user could ever be recorded
  as a platform administrator
- read the custom certificate from the values `values.yaml` documents.
  `tls-secret.yaml` read `global.certs.tls.*` and `global.certs.ca.*`, which
  nothing sets, so `certs.mode: custom` rendered a Secret with no data in it and
  the failure surfaced later as a TLS error somewhere else. The values are PEM
  and a Secret's data is base64, so they are encoded the way the pre-install
  job's "auto" path encodes them, and an unset value now fails at render time
  and names itself instead of rendering an empty Secret

## Fix

- the `pre-upgrade` hook now applies the CRDs the chart bundles in `crds/`.
  Helm installs that directory once and never again, so a cluster that upgraded
  from an earlier chart never received a type a later chart added - and the
  upgrade reported success while the objects using it never appeared. The hook
  applies the same snapshot the first install used, read from the file at
  render time, and its ClusterRole gained `customresourcedefinitions` with
  `create` because on a cluster that never had the type there is nothing to
  patch. `hack/check-upgrade-applies-crds.sh` keeps the two in step.
- every `global.componentsEnable.<name>` comparison in the templates goes
  through `kubecube.valueEnabled`. Comparing the value to the string `"true"`
  directly failed the render outright for `--set ...=true` (a boolean) and
  silently ignored `--set-string ...=enabled` in half the templates, which
  turned the console's page on while the Deployment and the nginx route stayed
  absent. `hack/check-switch-spellings.sh` renders each switch six ways and
  fails when they disagree.
- resolve the bundled agentenv postgres from the full reference
  `agentenv.db.image` verbatim, like `gitImage` and `socatImage`, instead of
  composing it with `global.hub`: the composed fallback pointed at
  `docker.io/kubecube/postgres:16-alpine`, a namespace that does not publish
  postgres, and `verify-images` failed because the reference images.list
  carries is `docker.io/library/postgres:16-alpine`. The unused
  `global.images.agentenvPostgres` key is gone.

## Upgrade
- the network management component is opt-in. Enabling it is one step -
  `global.componentsEnable.netmgmt: "true"` and an image in
  `global.images.netmgmt`/`images.list` - but turning it off is only the
  component rollback: NetworkPolicies it created, updated or deleted stay in
  effect, because v1 does not version policies on the server and offers no
  automatic undo. Treat "disable the component" and "restore the policies" as
  two separate steps, using `writeResultUID`/`writeResultResourceVersion` from
  the write responses.
- install scope in v1: an online install pre-pulls every line of `images.list`,
  so the netmgmt image is pulled even while the component is off and an image
  that cannot be pulled fails the installation. An offline bundle does not pick
  the chart's `images.list` up automatically, so enabling the component offline
  is out of scope until the image is added to the offline packaging flow.
- the console's HTTP NodePort 30080 is development/experimental only. For a
  production install set `frontend.tls.enabled: true` and
  `frontend.tls.secretName` to a Secret in the release namespace carrying a
  browser-trusted `tls.crt`/`tls.key`; the browser then uses
  `https://<nodeIP>:30444`. The HTTP port still answers `/healthz` for the
  probes and redirects every other path.
- Existing HNC installations require a manual migration. Follow the
  [upgrade runbook](README.md#upgrading-from-a-release-that-installed-hnc)
  to verify dependencies and backups, detach admission hooks, and allow
  the controller to finish CRD cleanup before removing its namespace and
  cluster RBAC. Confirm namespace writes and ownership after migration.

# v1.8.2

## Feature
- pin kubecube to v1.8.2
