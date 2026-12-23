# v1.8.3

## Fix
- re-release 1.1.46: ships the console image `frontend:v1.8.2-20261224-amd64-db2c0a1`,
  built from the deployed nginx base with only the rebuilt `public/` tree copied in
  (old hashed assets, `dev-plugins/` and `nginx.conf` preserved). It carries the
  namespace-onboarding modal binding and the lazy mock-fixture import that stops the
  console blanking on a plain-HTTP private address. No template behaviour changes.

## Fix
- re-release 1.1.45: documents the measured Calico IPIP source in the values
  comment and ships the version bump needed to persist
  `agentenv.local.pool.proxySourceCIDRs` in the release. No template behaviour
  changes; the pool still renders `AGENTENV_POOL_PROXY_SOURCE_CIDRS` only from an
  explicit value, and an empty list keeps the pooled envd port closed.

## Fix
- re-release 1.1.44: the pool's Pod Proxy source now fails closed. The backend
  (agentenv c4920c4) drops a pooled environment's envd/noVNC ingress entirely when
  `AGENTENV_POOL_PROXY_SOURCE_CIDRS` is unset, instead of keeping the former
  port-only rule, so an unconfigured install cannot silently admit every source.
  The chart already rendered no variable in that case; this release ships the
  backend fix and the same values contract.

## Feature
- add the local dedicated-namespace pool for `dedicated_ns` and AI working
  environments: `agentenv.local.namespacePool` defaults to
  `agentenv-isolated-0` and `agentenv-isolated-1` and is passed to the backend as
  comma-separated `AGENTENV_LOCAL_NAMESPACE_POOL`. Helm pre-provisions each
  pool namespace with a separate namespaced Role/RoleBinding, a ResourceQuota
  sized for a 2 CPU / 4 Gi environment including init containers, a LimitRange
  and a default-deny NetworkPolicy baseline that keeps envd seed, DNS and the
  AgentEnv LLM proxy reachable. The pool Role carries a separate cleanup
  whitelist (list of environment resources and deletion of leftover runtime
  Pods) so a namespace cannot be reused while a previous tenant's resources
  remain; Kubernetes-managed defaults such as `kube-root-ca.crt` and the
  default ServiceAccount are not environment leftovers. The shared
  `agentenv-workloads` Role is not expanded, and users still authorize against
  that source space or the AI group UID; they cannot choose a pool namespace.
  Pool namespaces are hidden from the space selector and refused for adoption
  when an unrelated namespace with the same name already exists. Retention is
  split by what an object is: the Namespace, its ResourceQuota, LimitRange and
  isolation NetworkPolicy carry `helm.sh/resource-policy: keep` and survive
  disable/switch/uninstall, while the pool Role and RoleBinding are deliberately
  not kept, so disabling the component, switching to explicit AK/SK or
  uninstalling revokes them — a kept namespace without a grant is inert. The pool
  Role also stops at the operations the local client actually issues: `list` on
  the cleanup whitelist so the reuse proof can run, `create` for SSA, and no Pod
  `delete` (the cleanup path only deletes objects matching the environment name
  prefix, and a pooled environment keeps canonical object names, so that verb is
  unreachable). The baseline NetworkPolicy keeps envd seed through the
  kube-apiserver Pod proxy; because NetworkPolicy rules union, the MCP/LLM proxy
  port is admitted only to the release namespace's `kubecube.io/app: agentenv`
  Pods, and the check fails if it is widened to a namespace, an `ipBlock` or an
  unlabelled peer.
- name the control-plane Pod Proxy source explicitly:
  `agentenv.local.pool.proxySourceCIDRs` reaches the backend as the
  comma-separated `AGENTENV_POOL_PROXY_SOURCE_CIDRS`, and a pooled environment's
  per-environment policy admits envd (18080) and noVNC (6080) only from those
  addresses. The apiserver runs with `hostNetwork`, so it can only be named as an
  address range; a port-only rule is what let any Pod open a session on another
  environment's envd. Empty auto-detects every control-plane node's `InternalIP`
  as `/32` through `lookup`, an explicit list wins over detection for an offline
  render or an apiserver reached through another address, and when neither yields
  an address the variable is not rendered at all: the port stays closed rather
  than open to every source, so a misconfigured install fails at seed instead of
  silently widening the tenant boundary. A deployment without the pool renders
  no variable, and no cluster network is hardcoded. `hack/verify-agentenv-local.sh`
  asserts the explicit list propagates and that an offline render invents no
  source; a mutation that hardcodes `0.0.0.0/0` fails four checks. The pool is provisioned only in
  local mode; explicit AK/SK and `agentenv.local.enabled: false` render no pool
  at all, and an already-provisioned one is kept by its resource policy rather
  than deleted. `hack/verify-agentenv-local.sh` now also asserts the pool
  contract itself: exact configured names in order, the pool marker and retain
  annotation, the hidden platform labels, one Role/RoleBinding bound only to
  `agentenv-orchestrator`, the quota/LimitRange, the default-deny policy that
  still admits envd seed, noVNC, DNS and the LLM proxy, the cleanup whitelist
  (list on every whitelisted resource, delete on Pods) without wildcard or
  namespace/cluster RBAC, and the matching `AGENTENV_LOCAL_NAMESPACE_POOL`
  value. It covers the default, a customized pool, a single-name pool, the
  disabled-network-policy switch and the refused empty/duplicate/source/invalid
  lists, so the malformed-pool, AK/SK, local-off, component-off and upgrade
  renders can no longer drift silently.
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
- add the default AgentEnv local pivot-cluster service identity mode: when no
  explicit `agentenv.cubeServiceAccount` AK/SK pair is configured, the
  `agentenv` backend runs as the dedicated `agentenv-orchestrator`
  ServiceAccount with its Projected, rotated token mounted only at the standard
  in-cluster path; the token is bound by a minimal namespaced Role in
  `agentenv-workloads` (no Namespace creation, no ClusterRole/RoleBinding, no
  wildcard, no platform-admin grant). Explicit AK/SK deployments keep the
  legacy key-exchange mode; the local mode accepts only local pivot-cluster
  `space_shared` placement, passes `AGENTENV_LOCAL_NAMESPACE` and
  `AGENTENV_LOCAL_CLUSTER` to the backend, and preserves a platform-written
  workspace ownership label set across upgrades. `agentenv.local.workspace`
  tenant/project labels make the workspace selectable as a real project space
  without sharing it across tenants.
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

## Feature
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
- this release does not remove the HNC deployment an earlier release installed:
  helm only deletes what it still renders, so the old manager, its webhooks and
  its CRDs survive an upgrade and keep intercepting writes. Delete the
  `hnc-system` namespace and the `hnc.x-k8s.io` webhook configurations by hand
  before upgrading, then clean the tenancy labels HNC wrote off the existing
  namespaces.

# v1.8.2

## Feature
- pin kubecube to v1.8.2
