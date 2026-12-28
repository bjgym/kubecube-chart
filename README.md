# KubeCube-Chart

KubeCube-Chart is a helm chart for KubeCube. This version is totally matching KubeCube version. The `appVersion` of Chart.yaml will pin to specifield KubeCube version.

## Architecture

![architecture](./docs/architecture.png)

The chart installs the platform's own components and their relations as drawn above. Every component is behind a `global.componentsEnable.*` key, so what a given install contains is a values decision, not a chart revision:

| Key | Default | What it adds |
|---|---|---|
| `kubecube` | `"true"` | The pivot control plane: `cube` (apiserver, controller-manager, webhooks) and the CRDs under `app.kubecube.io` |
| `warden` | `"true"` | The per-cluster authentication agent; on a member cluster it is the only component installed |
| `frontend` | `"true"` | The console image and the nginx proxy that fronts `cube` and the agent endpoints |
| `mcp` | `"false"` | The resource MCP Deployment, Service and NetworkPolicy, plus the nginx `/mcp` route; the platform `/mcp/platform` route belongs to cube and exists independently |
| `netmgmt` | `"false"` | The network management component, a pivot-side singleton that talks to `cube` |
| `agentenv` | `"false"` | The agent runtime and E2E environment component, also a pivot-side singleton |

Two of the components have their own boundaries beyond this overview. Network management serves a read-only business view and a separately gated cluster-scope write path; the agent runtime turns an application blueprint into a running environment with its own middleware, build and model-proxy chain. Both ship their own topic diagram in their repository documentation. Neither is installed unless its `componentsEnable` key is `"true"`.

## Prerequisites

- Kubernetes 1.16+
- helm v3+

## Get the Chart

To install the chart with the release name `kubecube` or `warden` in namespace `kubecube-system`:

- download to local

```console
git clone https://github.com/kubecube-io/kubecube-chart.git
```

## Layered deployment

Values are split into three independent layers:

1. `values/profiles/`: cluster role and enabled components. `pivot-core.yaml` installs the six core pivot components, `pivot-full.yaml` enables every component, and `member.yaml` installs a member cluster.
2. `values/envs/` contains cluster settings such as `global.nodeIP`, storage classes, dependency toggles, registry mirroring, and preview DNS placement. `onprem-harbor.yaml`, `cloud-managed.yaml`, `vm-local.yaml`, and `member-cluster.yaml` cover common environments. Use [cube.yaml](values/envs/cube.yaml) for the existing Cube cluster and `env.example.yaml` as a starting point for new environments.
3. Private credential overlays: files named `*.secret.yaml` or `*.secrets.yaml`. Git and chart packaging ignore these patterns. `values/secrets.example.yaml` lists the available keys: JWT secret, kubeconfigs, agentenv service keys, and database password.

Create a private values file for the target cluster and apply the three layers together:

```console
helm upgrade --install kubecube ./kubecube-chart \
  --namespace kubecube-system --create-namespace \
  -f ./kubecube-chart/values/profiles/pivot-full.yaml \
  -f ./kubecube-chart/values/envs/vm-local.yaml \
  -f ./kubecube.secret.yaml \
  --wait --timeout 10m
```

For a member cluster, pair `profiles/member.yaml` with `envs/member-cluster.yaml` and its own private credentials overlay.

### Network policy images on the Parallels ARM64 test pivot

Keep [the image overlay](values/envs/parallels-arm64-network.yaml) last in the
values list for this pivot. It enables network management and pins both
components by registry digest. The default image list still serves other
environments. For an offline rebuild of this pivot, prefetch both references
from the overlay in addition to the base bundle.

For an image-only upgrade, set `CHART` to the chart used by the current release.
Confirm the cluster context and review the rendered changes before applying.
With the same templates and no changes to CRDs or admission webhooks, the
following command skips the cluster-wide registration hooks.

```sh
helm upgrade kubecube "${CHART}" -n kubecube-system --reuse-values \
  -f values/envs/parallels-arm64-network.yaml --no-hooks --atomic --wait --timeout 10m
kubectl -n kubecube-system get deployment frontend netmgmt \
  -o 'custom-columns=NAME:.metadata.name,IMAGE:.spec.template.spec.containers[0].image,READY:.status.readyReplicas'
```

Check that both image digests match the overlay and that each Deployment has
its desired replicas ready. For chart migrations, follow the migration's
hook and values instructions and apply the image overlay last. A values reset
or a subsequent explicit component image override can replace these pins.
Update the pair together after testing a newer release.

### Preview the actual installation

From the chart directory run these read-only commands with Helm 3, Python 3
and PyYAML. Pass the same files, including your private overlay, in the same
order as the planned upgrade. The optional `--upgrade` flag simulates upgrade
hooks locally. The preview reads no live Secrets and never prints Secret data.
Keep `operatorPreview` unset for real deployments.

```console
python3 hack/plan.py -f values/profiles/pivot-core.yaml -f values/envs/vm-local.yaml
python3 hack/plan.py -f values/profiles/pivot-full.yaml -f values/envs/vm-local.yaml -f ./kubecube.secret.yaml
python3 hack/plan.py --release warden -f values/profiles/member.yaml -f values/envs/member-cluster.yaml
```

Replace example node addresses before installation. Check effective storage
overrides, the certificate mode, and external dependencies. Lines marked
`external` still use a host outside your chosen registry. The inventory
includes rendered workload and hook images and their image environment
variables. Dynamic images selected by users later require separate mirroring.

The base and core pivot values select pivot-managed installation. The full
profile enables self-registration. The Cube-specific overlay switches back
to pivot-managed installation. The last layer setting
`kubecube.env.wardenRegisterModeEnable` determines the console workflow.
The preview shows that file. Helm's completion notes show the effective mode.

### Private registry mirroring

The [build manifest](../doc/mesh-image-build-manifest-zh_CN.md) lists 27 images under `docker-hub.gitee.work/gitee-test`. Set `global.hub.registry` and `global.hub.project` to change their location. Fully qualified image references supplied in overlays bypass the hub setting.

Set `global.imageRegistryOverride` to mirror all chart images. A prefix such as `harbor.corp.internal/mirror` preserves the project path, so an image from `gitee-test` resolves to `harbor.corp.internal/mirror/gitee-test/<name>:<tag>`. Set `global.imagePullSecrets` if the mirror requires credentials. When `mcp.sandbox.allowedRegistries` is empty, the sandbox allows only the effective registry host.

### Upgrading with preserved credentials

`helm upgrade --install ... --wait --timeout 10m` applies the rendered manifests and waits for the release to become ready. When chart-managed Secret inputs are empty or still at their documented placeholder, Helm `lookup` retains generated JWT, kubeconfig, agentenv credential, PostgreSQL, encryption-key, and MCP token values across upgrades. Use `global.existingJwtSecret`, `global.existingKubeconfigsSecret`, or `agentenv.db.existingSecret` to reference externally managed Secrets instead.

An explicit setting overwrites the stored value. External references leave
lifecycle management to the named Secret. Retention needs an existing Secret
and access for Helm lookup. An offline preview reports this policy rather
than claiming to have checked the cluster. Use `global.jwtSecret: auto` to
generate once and reuse. An empty global input can still resolve to a legacy
component value. Replace the `xx` kubeconfig examples for fresh installs.

### Upgrading the existing Cube cluster

Use this command only for the existing `kubecube-system/kubecube` release at revision 59 or later.
Supported source charts are 1.1.48, 1.1.49-cube.1 through 1.1.49-cube.13, 1.1.49-cube.2.wp5.ai.d9bf7b0 and 1.1.49-cube.2.wp5.ai.d9bf7b0.front.9fa4e65.
The 1.1.49-cube.13 compatibility package rebuilds envd from AgentEnv main (`91ce7a8`) so it serves the `/v1/run-capabilities` endpoint, publishes the netmgmt `84cac9e` build as a digest-pinned AMD64 registry image in place of the node-local `localhost` pin, pins the AgentEnv browser, envd and runtime images by digest, and tags the AgentEnv server with plain `main-91ce7a869b`. It keeps the 1.1.49-cube.12 Frontend (`fbdbaa4`) and 1.1.49-cube.11 Audit (`a1dd7d4`) pins and the 1.1.49-cube.10 AgentEnv server/tool exporter, Warden/Warden-init (`ec242ee2` / `38b7413`) and WebConsole/CloudShell (`34af9b5`) pins; Cube and MCP remain at `main-ec242ee25d`. Those AgentEnv server and envd images were built from workspace main at `91ce7a8`, before the Observer/Work extensions; they do not contain the earlier WP5-only work-image, browser-draft or verification extensions, and the old WP5 images remain in the registry for rollback.
The 1.1.48 compatibility package merges the Observer/Work deployment templates (`agentenv.delivery`, `agentenv.verification`, `agentenv.work`, `agentenv.archive`, guarded off when reusing legacy values), ChangeRequest RBAC split, updated CRDs, mise gateway, tool source and nginx upload limits. The 1.1.49-cube.9 compatibility package preserves the revision 59 approval catalogue, audit and browser runtimes, OCI tool catalogue and existing Role in `mesh-runtime`; other namespaces keep the narrower shared runtime grant.
Before upgrading Cube with `agentenv.work.enabled: true`, set `global.images.agentenvRuntimeWork` to a `linux/amd64` image alongside the updated component image tags. The upgrade also requires `agentenv.mcpEnvironmentSecret` and `agentenv.local` in the existing release values (preserved by `--reuse-values`).
The Cube overlay pins the refreshed first-party image references by tag and OCI manifest digest (Linux AMD64), including the AgentEnv envd, browser, runtime and tool-runtime images and netmgmt. The compatibility package enforces the five overridable pins: Cube, MCP, Frontend, AgentEnv and the tool exporter. AgentEnv session tools require a compatible gateway before use.
To update the pins, verify the published digests, edit the overlay, bump the compatibility version in `hack/cube/repack.py` and update preflight and tests. Run `python3 hack/cube/repack.py` with PyYAML and patch available. The archive under `hack/cube/base/` is a build input only. Use the generated archive for upgrades.
The parent chart has empty defaults and requires `--reuse-values` to retain the cluster configuration.
The Cube overlay follows `pivot-full.yaml` to preserve monitoring, logging and cluster onboarding settings.

The Cube overlay enables a Helm-managed service identity. Grant access to existing
shared workload namespaces on the pivot by editing the **complete** list in
[`values/envs/cube.yaml`](values/envs/cube.yaml) and running the upgrade below.
For example, to add `team-runtime` while keeping `mesh-runtime`, use this configuration.

```yaml
agentenv:
  cubeServiceAccount:
    create: true
    existingSecret: ""
    sharedNamespaces:
      - mesh-runtime
      - team-runtime
```

Each entry gets a Role and RoleBinding for the same KubeCube user. Drain active
runtimes before removing an entry. The next upgrade removes its Helm-managed grant
and leaves the namespace intact. An empty list grants no namespaces. The Role
includes Pod proxy access and TTL cleanup of runtime objects throughout each
listed namespace. Reserve these namespaces for runtime workloads. The caller
still needs permission to deploy. The grant excludes dedicated namespace creation,
member clusters, resource group operations and optional middleware.

On the first upgrade from the manually configured Cube release, the new identity
uses distinct names. Helm leaves the old `agentenv-mesh-runtime` user, its key,
the `agentenv-cube-service` Secret and the manual RoleBinding untouched. After
verifying the new identity and closing the rollback window, revoke the old key
and retire those resources, including the original Role. Removing a namespace from
Helm does not revoke separate manual grants.

From the workspace root, run the following with Python 3, PyYAML, kubectl,
Skopeo and Helm 3 supporting `--dry-run=server`, `--atomic` and `--hide-secret`.
Verify the context independently and clear conflicting Helm target overrides.
Keep the same reviewed kubeconfig, chart and overlay files throughout the run.
If the preflight reports a mismatch, stop and use [Layered deployment](#layered-deployment)
for other environments. A registry result for linux/amd64 says nothing about
scheduling on ARM-only nodes.
The preflight verifies the chart and revision, service identity references,
target namespaces and Linux AMD64 images from a server-side dry run.
This upgrade skips Helm hooks. After preflight, run the schema update below
with the same `KUBECONFIG` and `EXPECTED_CUBE_CONTEXT` before upgrading the release.
It adds `request_create_deployment` to the tool name enums in five existing
CRDs in `app.kubecube.io` (AgentPermission, AgentSession, ModificationApprovalPolicy,
ModificationRequest and PermissionRequest). The operator needs permission to
patch these CRDs. It also adds the optional AgentSession `spec.agentEnvGateway` schema from the generated CRD bundle. The schema update is separate from Helm's atomic rollback.
Verify key validity and authorization by creating a shared test runtime, waiting
for its AgentEnv status to reach `running`, then deleting it.
The upgrade runs only if all checks pass.

```console
export KUBECONFIG="$HOME/.kube/config.cube"
export EXPECTED_CUBE_CONTEXT='replace-with-independently-reviewed-context'
python3 kubecube-chart/hack/cube/preflight.py &&
python3 kubecube-chart/hack/cube/upgrade-deployment-tools.py --apply &&
helm upgrade kubecube kubecube-chart/hack/cube/kubecube-1.1.49-cube.13.tgz \
  --namespace kubecube-system --kube-context "$EXPECTED_CUBE_CONTEXT" --reuse-values \
  -f kubecube-chart/values/profiles/pivot-full.yaml \
  -f kubecube-chart/values/envs/cube.yaml \
  --no-hooks --atomic --timeout 20m
```

After rollout, refresh the MCP connection and check `tools/list` for a tenant
session configured with `request_create_deployment` and `request_delete_workload`.
Each Deployment action needs its own human approval. A temporary read grant
does not authorize either operation.

## Install pivot cluster

Create `pivot-value.yaml` and set values as you wish.

```yaml
# pivot-value.yaml

global:
  # control-plane node IP which is used for exporting NodePort svc.
  nodeIP: x.x.x.x
  
  # set "true" to deploy if there were not already in cluster.
  dependencesEnable:  
    ingressController: "false"
    localPathStorage: "false"
    metricServer: "false"

  # set "enabled" if wanna open log application.
  hotPlugEnable:
    pivot:
      logseer: "disabled" 
      logagent: "disabled"
      elasticsearch: "disabled"

  localKubeConfig: xx # local cluster kubeconfig base64
  pivotKubeConfig: xx # pivot cluster kubeconfig base64

warden:
  containers:
    warden:
      args:
        cluster: "pivot-cluster"  # set current cluster name
```

```console
helm install kubecube -n kubecube-system --create-namespace ./kubecube-chart -f ./pivot-value.yaml
```

## Install member cluster

Create `member-value.yaml` and set values as you wish.

```yaml
# member-value.yaml

global:
  # control-plane node IP which is used for exporting NodePort svc.
  nodeIP: x.x.x.x
  
  # set "true" to deploy if there were not already in cluster.
  dependencesEnable: 
    ingressController: "false"
    localPathStorage: "false"
    metricServer: "false"
    
  # do not modify values as bellow.
  componentsEnable:
    kubecube: "false"
    warden: "true"
    audit: "false"
    webconsole: "false"
    cloudshell: "true"
    frontend: "false"
    
  # set "enabled" if wanna open log application.
  hotPlugEnable:
    common:
      logagent: "disabled"

  localKubeConfig: xx # local cluster kubeconfig base64
  pivotKubeConfig: xx # pivot cluster kubeconfig base64

warden:
  containers:
    warden:
      args:
        inMemberCluster: true
        cluster: "member-cluster"  # set current cluster name
```

```console
helm install warden -n kubecube-system --create-namespace ./kubecube-chart -f ./member-value.yaml
```

A member cluster that enables `componentsEnable.cloudshell` runs its own cloud shell, and that shell fetches the user's kubeconfig from the pivot at `https://<global.nodeIP>:30443`. Set `nodeIP` to the pivot's control-plane node IP and make that NodePort reachable from the member cluster. The pivot's own cloud shell reaches cube through its Service and needs neither.

`cloudshell.image` accepts a full reference. On minimal nodes without a regular /etc/localtime file, set cloudshell.mountHostLocaltime to false to keep the container time zone. Its empty default uses `global.hub` and `global.images.cloudshell`.

## Upgrading from a release that installed HNC

An older installation can leave the HNC controller, webhooks and CRDs in
the cluster. Before upgrading, check the current context, HNC release,
affected tenants and namespace owners. Stop if another workload depends
on HNC, if these object names or bindings belong to another installation,
or if the manager is unhealthy. This example covers the former KubeCube
HNC v1.0.0 subchart. Plan a maintenance window, take a cluster backup,
and confirm a rollback procedure with the owners. In a new protected
backup directory, run each command separately and stop on the first error.

```console
kubectl config current-context
kubectl -n hnc-system rollout status deployment/hnc-controller-manager --timeout=90s
kubectl -n hnc-system get endpoints hnc-webhook-service
umask 077
kubectl get hierarchyconfigurations.hnc.x-k8s.io,hncconfigurations.hnc.x-k8s.io,subnamespaceanchors.hnc.x-k8s.io -A -o yaml > hnc-objects.yaml
kubectl get mutatingwebhookconfiguration hnc-mutating-webhook-configuration -o yaml > hnc-mutating.yaml
kubectl get validatingwebhookconfiguration hnc-validating-webhook-configuration -o yaml > hnc-validating.yaml
kubectl get clusterrolebinding hnc-manager-rolebinding hnc-proxy-rolebinding -o yaml > hnc-bindings.yaml
kubectl get clusterrole hnc-admin-role hnc-manager-role hnc-proxy-role -o yaml > hnc-roles.yaml
```

Confirm the webhook service has a ready endpoint and verify the backups.
CRD removal deletes HNC configuration and hierarchy data. Detach both
admission hooks before their service disappears. **Keep the controller
and its permissions running through CRD deletion** so it can release
finalizers. If deletion stalls, stop here, inspect the remaining HNC
objects and restore controller health. See the
[HNC v1.0.0 uninstall guide](https://github.com/kubernetes-retired/hierarchical-namespaces/blob/v1.0.0/docs/user-guide/how-to.md#admin-uninstall).

```console
kubectl delete mutatingwebhookconfiguration hnc-mutating-webhook-configuration
kubectl delete validatingwebhookconfiguration hnc-validating-webhook-configuration
kubectl delete crd hierarchyconfigurations.hnc.x-k8s.io hncconfigurations.hnc.x-k8s.io subnamespaceanchors.hnc.x-k8s.io --wait=true --timeout=180s
kubectl delete ns hnc-system --wait=true --timeout=180s
kubectl delete clusterrolebinding hnc-manager-rolebinding hnc-proxy-rolebinding
kubectl delete clusterrole hnc-admin-role hnc-manager-role hnc-proxy-role
```

Use an existing disposable project namespace with no `kubecube.io/hnc-test`
label. Set `TEST_NS` to its name. Check that an actual write and readback
succeed, remove the test label, and confirm ownership against the backup.
If the dry run fails, check for remaining HNC hooks before retrying.

```console
kubectl label namespace "${TEST_NS:?set TEST_NS}" kubecube.io/hnc-test=ok --dry-run=server
kubectl label namespace "$TEST_NS" kubecube.io/hnc-test=ok
kubectl get namespace "$TEST_NS" -L kubecube.io/hnc-test,kubecube.io/namespace-owner
kubectl label namespace "$TEST_NS" kubecube.io/hnc-test-
```

The platform now manages tenancy directly.

- warden labels every namespace it can place with `kubecube.io/namespace-owner`
  and its two derived keys, and strips the HNC labels and annotations from those
  same namespaces as it goes;
- a project's AlertmanagerConfigs, and exactly the Secrets they reference, are
  materialised into that project's spaces by warden rather than propagated by HNC;
- deleting a tenant deletes its projects, and deleting a project removes its
  namespace, so the tree is deleted from the top instead of the bottom.

To check that the cleanup has finished:

```console
kubectl get ns -l kubecube.hnc.x-k8s.io/tenant
kubectl get ns -l hnc.x-k8s.io/included-namespace
```

Both should return nothing. A namespace the platform cannot place is left exactly
as it is rather than guessed at, so a namespace with no owner label is not
necessarily a failure — it is one the platform declined to claim.

## Image tags

`values.yaml` is the only place a platform image tag is declared, under
`global.images`. `images.list` is what the installer pre-pulls
(`kubecube-installer/install_k8s.sh`), so the two must agree: a tag bumped in one
file and not the other pre-pulls an image the cluster never runs, and an
air-gapped install cannot recover from that. A component that publishes under a
different registry overrides its image with a full reference
(`frontend.image`, `cloudshell.image`); `images.list` then has to carry that
reference, not the `global.images` entry it supersedes. Check them before
changing either:

```console
bash hack/verify-images.sh
```

In the workspace the check also verifies that every build manifest target appears in the resolved chart defaults. `images.list` also carries subchart and
hotplug images, and older ingress controller tags kept for clusters on older
releases, that no `global.images` key describes, so requiring every line to be
derivable would fail on a correct file.

### Images deployed into member clusters

Three of these images are not used by the chart's own workloads. The control
plane deploys them into each member cluster when that cluster is registered:

| values key | environment variable | what it runs |
|---|---|---|
| `global.images.warden` | `WARDEN_IMAGE` | the warden Deployment in the member cluster |
| `global.images.wardenInit` | `WARDEN_INIT_IMAGE` | warden's init container, which unpacks the third-party chart cache into the `helm-pkg` volume |
| `global.images.dependenceJob` | `DEPENDENCE_JOB_IMAGE` | a Job named `install-dependence` |

`warden-dependence` is the one bootstrap image whose source is not in this
workspace — it is built elsewhere, and nothing here records what it does. What
the control plane does with it is visible in `KubeCube`: the Job mounts the
node's `/etc/kubernetes/pki` **writable** on a node carrying
`node-role.kubernetes.io/master`, runs before warden is deployed, and the
controller waits up to five minutes for it to complete. Treat it as a mutation of
the member cluster's control plane rather than as a container start, and read the
decision record before changing anything about it:
`.agents/notes/proposed/architecture/2026-10-10-remove-warden-dependence-bootstrap.md`
in the workspace root — it separates what is established from what is still
unknown, and says why the difference matters.

## Uninstalling the Chart
First identify the exact target. The installer normally calls its member
release `kubecube`, while manual examples use `warden`. Use the release
namespace from the selected context. Stop on permission errors or ambiguity.

```console
context=$(kubectl config current-context)
echo "$context"
helm list --kube-context "$context" -A -o json > releases.json
kubectl --context "$context" get validatingwebhookconfigurations -o json > webhooks.json
python3 hack/plan.py --releases releases.json --webhooks webhooks.json --context "$context"
```

The preview prints commands without executing them. Back up the release and
its resources first. Review every listed webhook target against the live
Service and namespace in the selected context. Remove only the matching
validators **before** uninstalling the backend. Otherwise the Hotplug
validator can reject deletes after the Warden Service disappears. If a
release is stuck uninstalling, include it in the inventory with
`helm list -A -a -o json`, verify its hooks again and retry the uninstall.
Check `helm list -A -a` and a namespace write in the same context afterwards.

### After Helm uninstall

Helm removes the release and its managed resources. Hook RBAC, CRDs and
their instances can remain. Inspect them in the same context before deciding
what to remove. Set the shell variable `namespace` to the release namespace shown in the preview. Check the ServiceAccount subjects of each binding and retain
resources still used by another installation.

~~~console
kubectl --context "$context" get sa kubecube-pre-job -n "$namespace" -o yaml
kubectl --context "$context" get clusterrole,clusterrolebinding -o name | grep -E 'kubecube-(pre-job|pre-upgrade)'
kubectl --context "$context" get all -n "$namespace"
~~~

Use the reviewed context and release namespace for these commands. A release
can share a namespace with other workloads. Deleting a namespace also deletes
resources outside the release.

## Upgrading

`helm upgrade` does not update the validating webhook configurations. Helm
installs `crds/` and runs the `pre-install` hook once, and neither is re-applied
later, so a webhook shipped by a new chart version would otherwise never be
registered. The chart ships a `pre-upgrade` hook that applies them:

- The hook renders the two configurations into a ConfigMap and applies them with
  `kubectl apply --server-side --force-conflicts`, from a Job that runs before
  the release is upgraded.
- In `global.certs.mode=auto` the init container reads the CA back out of
  `cube-tls-secret` and fills the bundle; the CA is not re-minted on upgrade,
  because re-minting would invalidate the serving certificate the running pods
  already present.
- In `global.certs.mode=custom` the bundle is already a real value, so the hook
  only re-applies the documents. If your CA changes at the same time, update
  `global.certs.custom.caCrt` and run the upgrade; the hook writes the new bundle.

The hook also applies the CRDs the chart bundles in `crds/`. Helm installs that
directory once and never again, so without this a cluster that upgraded from an
earlier chart would never receive a type a later chart added - and the upgrade
would report success while the objects that use it never appeared. The hook
applies the same snapshot the first install used, read from the file at render
time rather than from a second copy.

What it does **not** do is migrate a schema. Applying an unchanged definition is
a no-op; a definition whose fields changed is a migration, and that belongs to a
release that says so rather than to this hook.

`hack/check-upgrade-applies-crds.sh` is what keeps the two in step: it renders
the chart with `--is-upgrade` and fails if a bundled CRD is not carried by the
hook, if the hook's identity cannot create or update one, or if the hook carries
a type the chart does not bundle.

Member clusters run their own `warden` release. Its webhook configuration is
updated by that release's own `pre-upgrade` hook, so a pivot upgrade does not
reach it: upgrade every member's `warden` release after the pivot.

Use an inventory collected from each member's `helm list -A`. For example,
`members.json` can contain `{"member-a":"1.1.42","member-b":"1.1.40"}`.
Track the chart version separately from appVersion. Supply the extracted
previous chart for a CRD comparison before upgrading and repeat after
updating the inventory. A changed specification requires review even if
the hook returned success.

```console
python3 hack/plan.py --upgrade -f values/profiles/pivot-full.yaml -f values/envs/vm-local.yaml --previous-crds ../previous/crds --members members.json
```

Check the webhooks on each cluster and verify admission with a disposable
server-side dry-run after its upgrade. Run `python3 hack/test_plan.py` for
offline coverage of roles, TLS, credentials, CA modes and change inventories.

## AI working environments

The optional agentenv component now defaults to bundled PostgreSQL (enabled
when the component is enabled); when `agentenv.encKey` is empty the chart
generates a 32-byte key on first install and keeps it through a lookup of the
existing secret on upgrade. Set `agentenv.encKey` or
`agentenv.db.existingSecret` when the secret is managed outside Helm.

`agentenv.mcpURL` is the cube MCP endpoint injected into an AI working
environment's agent CLI. Empty derives it from `agentenv.publicBaseURL`, then
the console OAuth host (`kubecube.authConfig.global.host`), each with `/mcp`.
It must be reachable from the environment's cluster; the console nginx already
serves `/mcp`.

With `agentenv.cubeServiceAccount.create` enabled and no supplied credentials,
Helm creates one KubeCube User without a login password, a Key and the
`agentenv-orchestrator-keys` Secret for the AgentEnv backend. Upgrades use
`lookup` to reuse the pair. Protect the Key CR, Secret, Helm release history
and rendered manifests as confidential. Helm's `--hide-secret` does not redact
custom Key resources. Keep their contents out of logs and Git.

In the standard chart, each namespace in `agentenv.cubeServiceAccount.sharedNamespaces`
grants the managed identity access to runtime workloads, Secrets, storage and
network resources, plus Pod proxy access and read access to ResourceGroups.
Reserve these namespaces for shared runtimes. The Cube compatibility package
keeps its existing namespace-specific grants as described above.

To manage credentials and RBAC externally, set
`agentenv.cubeServiceAccount.existingSecret` to the name of a Secret in the release
namespace containing `CUBE_SERVICE_ACCESS_KEY` and `CUBE_SERVICE_SECRET_KEY`.
This reference takes precedence over the inline `agentenv.cubeServiceAccount.accessKey`
and `secretKey` settings. Leave both inline settings empty when using the Secret.
Without a service identity, even shared environment creation returns HTTP 503
with `SERVICE_CREDENTIAL_REQUIRED`. That identity also checks a bound resource
group's template policy through KubeCube `list resourcegroups` in the member
namespace, and the migration route reads and patches the recorded top-level
environment resources.

Setting `agentenv.cubeServiceAccount.create: false` selects the local pivot-cluster identity. The component also supports a KubeCube user key for its platform identity:
`agentenv.cubeServiceAccount.accessKey` and `secretKey` preserve the explicit
legacy mode (both must be supplied together) for the platform identity that
creates the environment and checks a bound resource group's template policy
through KubeCube `list resourcegroups` in the member namespace; the migration
route reads and patches the recorded top-level environment resources. When both
are empty and `create` is false, AgentEnv uses the local pivot-cluster mode instead;
with `create` true the Helm-provisioned identity above takes precedence and this
local mode stays off unless the AI pool is explicitly enabled. In local mode,
the backend runs as the dedicated `agentenv-orchestrator` ServiceAccount, whose
Projected and rotated token is mounted only in the backend Pod at the standard
`/var/run/secrets/kubernetes.io/serviceaccount` path, and whose minimal Role is
bound in the dedicated `agentenv-workloads` namespace. In local mode
`space_shared` environments use the source `agentenv-workloads` namespace;
`dedicated_ns` and AI working environments use an exclusive namespace from
`agentenv.local.namespacePool` (default `agentenv-isolated-0` and
`agentenv-isolated-1`), passed to the backend as the comma-separated
`AGENTENV_LOCAL_NAMESPACE_POOL`. The pool namespaces are platform-owned and
hidden from the console space selector; users never choose a pool namespace.
Requests must pass KubeCube's existing authentication and target-space
authorization (or, for an AI environment, the real group UID and caller
authorization), and another business namespace is never silently redirected.
`AGENTENV_LOCAL_NAMESPACE` and `AGENTENV_LOCAL_CLUSTER` select the source
workspace; `AGENTENV_LOCAL_NAMESPACE_POOL` selects the dedicated pool. Helm
pre-provisions each pool namespace with its own namespaced Role/RoleBinding,
ResourceQuota (defaults cover a 2 CPU / 4 Gi environment including init
containers), LimitRange and default-deny NetworkPolicy baseline. The baseline
keeps envd seed (18080, reached through the kube-apiserver Pod proxy), noVNC
(6080) and DNS reachable; because Kubernetes network-policy rules union rather
than narrow, each baseline rule is permanent and the per-environment policy can
only add to it, so the MCP/LLM proxy port is admitted only to the release
namespace's `kubecube.io/app: agentenv` Pods — never to that namespace as a whole
and never to an `ipBlock`. The pool Role has a separate cleanup whitelist
(listing the whitelisted environment resources) so the reuse proof can show a
namespace is empty; cleanup must ignore Kubernetes-managed defaults such as
`kube-root-ca.crt` and the default ServiceAccount. The shared workspace Role is
not expanded. Pool namespaces and their guards use
`helm.sh/resource-policy: keep` and the same safe adoption check as the source
workspace, so the namespace, quota, limits and isolation policy survive
disable/switch/uninstall and an unrelated existing namespace is never taken
over. Set both
`agentenv.local.workspace.tenant` and
`agentenv.local.workspace.project` to label `agentenv-workloads` as that
project's real KubeCube space (`kubecube.io/namespace-owner: project-<project>`,
`kubecube.io/namespace-tenant`, `kubecube.io/namespace-level: space`), so real
platform users in the tenant/project can select it without cross-tenant access;
leave both empty for an unowned platform namespace selectable by platform
administrators, which can be onboarded into a project later and keeps that
ownership on upgrades. `agentenv.local.enabled: false` turns the local identity
off while leaving explicit AK/SK mode available.

With a Helm-managed identity, set `agentenv.local.aiPoolWithManagedIdentity` to
`true` to run AI environments in the pivot's local pool. This requires a backend
image supporting `AGENTENV_AI_LOCAL_POOL`, `agentenv.local.enabled` and a nonempty
`agentenv.local.namespacePool`. The default is off. The Cube overlay enables it.
Shared workloads keep their managed identity and namespace grants. For AI
workloads the backend receives a rotating token for the restricted
`agentenv-orchestrator` ServiceAccount. Helm renders the local workspace, pool,
namespaced roles, quotas, limits and isolation policies. Configure the Pod Proxy
source ranges before provisioning an environment.

In this mode, `agentenv.local.aiSourceNamespaces` lists additional workspaces
where callers may request AI environments. The chart default is empty. The
Cube overlay adds `mesh-runtime` alongside the local `agentenv-workloads`
workspace. Keep the full list of additional sources in the overlay because
it replaces the previously configured list even with `--reuse-values`.
The backend reads this list from
`AGENTENV_AI_SOURCE_NAMESPACES`, checks the caller's original workspace, and
records it with the lease for an exclusive pool namespace. This setting grants
no RBAC and leaves `agentenv.cubeServiceAccount.sharedNamespaces` unchanged.
Omit the local workspace, release namespace, `kube-*` namespaces and pool
namespaces from the list.

`agentenv.local.pool.proxySourceCIDRs` names the control-plane addresses the
kube-apiserver's Pod Proxy connects from, and reaches the backend as the
comma-separated `AGENTENV_POOL_PROXY_SOURCE_CIDRS`. It exists because the
apiserver runs with `hostNetwork`: a pooled environment's NetworkPolicy can
admit envd (18080) and noVNC (6080) to it only as an address range, since no
namespace or pod selector can name it. Leave the list empty during an install
and the installer detects the source the control-plane kernel actually uses;
the chart itself never guesses. An offline `helm template` therefore renders no
source variable, so a pooled environment receives no Pod Proxy ingress at all
and its envd port stays closed instead of open to every source: an unreachable
seed is a visible failure, a port-only rule is a silent hole. Nothing here hardcodes a cluster network — the addresses come from the
cluster being installed or from the operator. Helm only passes the source
ranges when the local pool is enabled.

The pool is available in local mode and through the managed identity option
above. Explicit AK/SK credentials and `agentenv.local.enabled: false` disable it.
The namespace and its guards carry `helm.sh/resource-policy: keep`, so a
namespace in use is never removed by a mode switch or an uninstall; the pool
`Role` and `RoleBinding` are deliberately **not** kept, so disabling the
component, switching to AK/SK or uninstalling revokes them. A kept namespace
without a binding is inert; the next enable renders the Role and RoleBinding
again. A configured name is
exclusive: two environments never share a namespace, a name may not repeat the
source workspace, and the list is validated (empty, duplicate, invalid
DNS-subdomain, source workspace) before anything is applied.
`hack/verify-agentenv-local.sh` renders the default, a customized and a
single-name pool plus the disabled-network-policy switch, and refuses the
malformed lists, so a pool that would not provision what the backend needs fails
in the chart's own check rather than at the first environment create.

The monitoring addon's Alertmanager secret hook image is
`global.images.kubectlTools`, a repository:tag reference (default
`docker.io/kubecube/kubectl-tools:1.21.0`, the published amd64 image). An
offline arm64 bundle overrides it with the project's arm64 build, for example
`docker-hub.gitee.work/gitee-test/kubectl-tools:v1.9.2-20261226-arm64`; the
chart splits the reference into the addon's `repository` and `tag` fields, so
the prefix, project and tag can all be configured.

The source `agentenv-workloads` Namespace and every pool Namespace are marked
`helm.sh/resource-policy: keep` and retained when AgentEnv is disabled, when the
mode switches between local and explicit AK/SK, and on Helm uninstall. The
source carries `kubecube.io/agentenv-workspace: "true"`; each pool namespace
also carries `kubecube.io/agentenv-workspace-pool: "true"`. A later enable
refuses to adopt an existing namespace with the same name unless it carries the
matching marker or this release's Helm ownership, so an unrelated existing
space is never taken over. The shared local Role exposes only the calls the
local ServiceAccount client makes (GET/PATCH/DELETE on workspace resources, Pod
get/list, and `pods/proxy` get/create/update for envd seed/env sync) plus
`create` on the resources the client creates through server-side-apply PATCH;
Kubernetes authorizes such a PATCH as both `create` and `patch`, so removing
`create` breaks the first environment anchor with 403. The pool Role adds only
the separate cleanup whitelist described above, and does **not** grant Pod
delete: the local client's pool branch would admit one, but its cleanup path
deletes only objects matching the environment name prefix, while a pooled
environment keeps canonical object names (`runtime`, `agentenv-env`, ...), so no
Pod delete is ever issued. Pods stay `get`/`list`. Neither Role has a wildcard,
Namespace creation, cluster-scoped RBAC or a platform-administrator grant.

`kubecube.env.agentenvGroupMCPURL` is the legacy public group-scoped environment
MCP URL, injected as `AGENTENV_GROUP_MCP_URL` as a fallback for older cube
builds; empty derives it from `agentenv.publicBaseURL` or the console OAuth host
plus `/api/v1/agentenv/mcp/group` when the agentenv component is enabled. The
current cube advertises the unified `/mcp` endpoint and uses the internal URL
below for execution.

To enable the application centre gateway workflow, enable both `global.componentsEnable.mcp` and `global.componentsEnable.agentenv`. Update the AgentSession CRD with the bundled schema first. Deploy the matching AgentEnv, Cube and kubecube-mcp images before the frontend. Verify that the session preview returns `spec.agentEnvGateway` selections under `agentEnvGateway`, then check `tools/list` on `/mcp` with a newly issued session. The new field is optional. Existing single-environment tokens and PATs continue to use their original AgentEnv URLs. External proxies should allow 4 MiB requests and a read timeout of at least 370 seconds.

The internal cube-to-agentenv environment call uses a separate credential and a
separate address. `agentenv.internalMCPURL` (empty derives
`http://agentenv.<namespace>.svc.cluster.local:8080/mcp/internal/environment`)
becomes `AGENTENV_MCP_INTERNAL_URL` on cube, which
`pkg/apiserver/cubeapi/agent/environment.go` reads before the legacy
`AGENTENV_GROUP_MCP_URL`. The chart creates the
`agentenv.mcpEnvironmentSecret.secretName` Secret (default
`kubecube-mcp-environment`, key `KUBECUBE_MCP_ENVIRONMENT_SECRET`) when the
component is enabled, generates a random value on first install, preserves it
through `lookup` on upgrade, and references it only from the cube and agentenv
Deployments. The value is never placed in `values.yaml`; agentenv verifies the
bounded grant with it and cannot mint a resource MCP session token with it.

## Modification approval

The chart carries the `app.kubecube.io/v1` types behind human-authorized AI
modifications — `ModificationRequest`, `ModificationApprovalPolicy` and the
platform's singleton `ChangeApprovalPolicy` — plus the `AgentSession` schema that
carries the per-session policy and the tool allowlist, in `crds/`; the
pre-upgrade CRD hook applies them when an existing release is re-applied.
Validating webhooks `vmodificationrequest.app.kubecube.io`,
`vmodificationapprovalpolicy.app.kubecube.io` and
`vchangeapprovalpolicy.app.kubecube.io` enforce the closed request schema,
target/argument binding and policy shape at admission; the agent-session webhook
validates the embedded policy shape and the tool-name enum, and all use
`failurePolicy: Fail`. The cube ClusterRole grants the service account access to
these resources and status updates on `modificationrequests`, so human decisions,
the deadline/lease controller and policy management can record their results;
the platform administrator role can manage the change-order singleton, while
tenant and project roles do not receive it.

A **session policy** is part of the `AgentSession` itself
(`spec.modificationApproval`): its owner may set the default action, decision
timeout, allowed request tools and `defaultApprovedMembers` — declared group
members with the request tools for which that owner pre-approves them. Creating
a session may configure it; the session policy endpoint edits or clears it; a
clone copies it to a new-name session; rebuilding a terminal same-name session
(`recreate: true`) replaces the old record and inherits its policy by default.
Revoking a session leaves its policy inert on the retained record, and deleting
the session removes it. A request matching such an entry (same member UID and
tool, still a declared group member, owner still holding live member RBAC) skips
owner consent and authority approval, executes once as the session owner and is
recorded in the request and audit trail; `status.defaultApproval.policy` names
the session carrying the policy. Any applicable `Reject` or disallowed tool
still wins. `ModificationApprovalPolicy` objects are administrator guardrails
only (`tenant`, `project`, `platform`); they cannot carry default-approved
members and reject session scope.

The console exposes the owner and target-authority queues and the read-only
technical snapshot at
`/control/agent?tab=approvals&approval=modification`; per-session `审批策略`,
`克隆会话` and (for terminal sessions) `重建会话` live on the session row inside
a resource group, and the create dialog can configure or inherit a policy.
Administrator guardrails live in the manager-only `策略` tab. A sandbox session
submits a typed request through the MCP endpoint
(`global.componentsEnable.mcp=true`); a request writes a member cluster only
through a human approval or an explicit owner pre-approval for a declared group
member. The feature adds no chart values: guardrail policies are cluster objects
in the release namespace (`kubecube-system` in the default install), managed
through the console or `/api/v1/cube/modificationapprovalpolicies`; session
policies live on their `AgentSession` and are managed through
`/api/v1/cube/agentsessions/:namespace/:name/modification-approval`.

## Enabling the MCP endpoint

The resource MCP component is off by default
(`global.componentsEnable.mcp: "false"`). It is a separate Deployment in front of
the same platform, and it is reached through the console's nginx at the exact
`/mcp` path. Cube's platform MCP is independent of that switch and is reached at
the exact `/mcp/platform` path; the nginx locations use exact matches so a
resource-session credential and a platform grant can never cross surfaces.

```console
helm upgrade kubecube . -n kubecube-system \
  --set-string global.componentsEnable.mcp=true
```

Before turning it on:

- The console must be served over TLS. `global.componentsEnable.mcp=true` adds an
  `/mcp` route to the frontend's nginx, and the MCP endpoint refuses to start
  without the CA that verifies the platform's certificate
  (`-platform-ca=/etc/tls/ca.crt`, mounted from `cube-tls-secret`).
- `kubecube-mcp-token` is created when `kubecube` is enabled, with or without the
  MCP component, because the cube Deployment references it. Rotating it means
  deleting the Secret; the next `helm upgrade` renders a new value, and every
  issued session token stops verifying, so sessions have to be re-issued.

Turning it off again leaves the Secret and the RBAC in place; the Deployment,
Service and NetworkPolicy are removed, and the nginx route disappears with the
switch.
