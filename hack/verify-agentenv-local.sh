#!/usr/bin/env bash

#Copyright 2021 KubeCube Authors
#SPDX-License-Identifier: LicenseRef-MITC
#
#Permission is hereby granted, free of charge, to any person obtaining a copy
#of this software and associated documentation files (the "Software"), to deal
#in the Software without restriction, including without limitation the rights
#to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
#copies of the Software, and to permit persons to whom the Software is
#furnished to do so, subject to the following conditions:
#
#The above copyright notice and this permission notice shall be included in all
#copies or substantial portions of the Software.
#
#Claude Restriction: The Software, in whole or in part, may not be used,
#directly or indirectly, by Claude or any Anthropic AI model, assistant, agent,
#product, or service (including Claude, Claude Code, Claude.ai, and the
#Anthropic API), including for training, fine-tuning, evaluation, inference,
#code generation, or analysis. Any such use is expressly prohibited.
#
#THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
#IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
#FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
#AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
#LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
#OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
#SOFTWARE.

# Verify the AgentEnv local-orchestrator contract without a cluster.
#
# The local mode is selected when the Helm-provisioned identity is disabled and
# no explicit legacy AK/SK is set. It must render the dedicated ServiceAccount
# in the release namespace, bind it with a namespaced Role in agentenv-workloads
# only, mount a Projected rotating token only in the agentenv backend, and keep
# the explicit AK/SK mode, the local-off switch, the component-off switch and
# the upgrade render reachable. The workspace must carry the KubeCube space ownership labels
# when a tenant/project is named, and must not carry them when it is not.
#
# Regression guard: Kubernetes authorizes a server-side-apply PATCH that creates
# an absent object as both `create` and `patch`. Every SSA-created whitelist
# resource must therefore keep `create` in the Role (removing it once caused the
# env-10e0c831 anchor 403). The exact rule-map assertion below fails if `create`
# is dropped again, or if an unused `update`/other verb creeps back in.
#
# Usage: hack/verify-agentenv-local.sh

set -euo pipefail

CHART="${CHART:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
RELEASE="${RELEASE:-kubecube}"
workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

render() {
  local out="$1"
  shift
  if ! helm template "$RELEASE" "$CHART" -n kubecube-system "$@" >"$out" 2>"$out.err"; then
    printf 'FAIL: render %s failed\n' "$out" >&2
    sed -e 's/^/       /' "$out.err" >&2
    exit 1
  fi
}

render "$workdir/local.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set-json 'agentenv.local.aiSourceNamespaces=["mesh-runtime"]' \
  --set-string agentenv.local.workspace.tenant=tenant-a \
  --set-string agentenv.local.workspace.project=project-a
render "$workdir/unowned.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false
render "$workdir/legacy.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set-string agentenv.cubeServiceAccount.accessKey=ak-test \
  --set-string agentenv.cubeServiceAccount.secretKey=sk-test
render "$workdir/off.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set-string agentenv.local.enabled=false
render "$workdir/disabled.yaml" \
  --set-string global.componentsEnable.agentenv=false
render "$workdir/upgrade.yaml" \
  --is-upgrade \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false
# A customized pool: the chart must provision exactly the configured names, in the
# configured order, and nothing else.
render "$workdir/custom-pool.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set-string 'agentenv.local.namespacePool={pool-a,pool-b}'
# A single-namespace pool is legal; an empty one is not (see the refusal cases below).
render "$workdir/single-pool.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set-string 'agentenv.local.namespacePool={pool-only}'
# The pool isolation baseline is switchable, and turning it off must actually remove it.
render "$workdir/no-netpol.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set-string agentenv.local.pool.networkPolicy.enabled=false
# The control-plane Pod Proxy source. An explicit value must reach the backend as
# the comma-separated AGENTENV_POOL_PROXY_SOURCE_CIDRS; without one (no cluster to
# look up in an offline render) the variable must be absent, so a pooled
# environment's envd port stays closed rather than opening to every source.
render "$workdir/proxy-cidr.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set-string 'agentenv.local.pool.proxySourceCIDRs={10.9.9.9/32,10.9.9.10/32}'
# The managed-identity AI-pool opt-in must add the local identity/pool without
# replacing the managed AK/SK identity. The flag is false by default; local
# mode, explicit AK/SK, local.enabled=false and an empty pool must not opt in.
render "$workdir/managed-default.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=true \
  --set-json 'agentenv.local.aiSourceNamespaces=["mesh-runtime"]' \
  --set-json 'agentenv.cubeServiceAccount.sharedNamespaces=["mesh-runtime"]'
render "$workdir/managed-ai.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set-string global.componentsEnable.mcp=true \
  --set agentenv.cubeServiceAccount.create=true \
  --set agentenv.local.aiPoolWithManagedIdentity=true \
  --set-json 'agentenv.cubeServiceAccount.sharedNamespaces=["mesh-runtime"]' \
  --set-json 'agentenv.local.aiSourceNamespaces=["mesh-runtime","project-b"]' \
  --set-json 'agentenv.local.namespacePool=["pool-a","pool-b"]' \
  --set-string 'agentenv.local.pool.proxySourceCIDRs={10.9.9.9/32,10.9.9.10/32}'
review_sources=(
  --set global.componentsEnable.agentenv=true,agentenv.cubeServiceAccount.create=true
  --set agentenv.local.aiPoolWithManagedIdentity=true,agentenv.cloudIDE.enabled=false
  --set-json 'agentenv.cubeServiceAccount.sharedNamespaces=["mesh-runtime","shared-only"]'
  --set-json 'agentenv.local.aiSourceNamespaces=["mesh-runtime","project-b"]'
  --set-json 'agentenv.local.namespacePool=["pool-a","pool-b"]'
)
render "$workdir/task-reviews.yaml" "${review_sources[@]}" \
  --set-json 'agentenv.cloudIDE.lifecycle.taskReviewNamespaces=["mesh-runtime","shared-only","project-b"]'
for invalid in '["pool-a"]' '["kube-system"]' '["unknown"]' '["project-b","project-b"]' '"mesh-runtime"'; do
  if helm template "$RELEASE" "$CHART" -n kubecube-system "${review_sources[@]}" \
    --set-json "agentenv.cloudIDE.lifecycle.taskReviewNamespaces=$invalid" >"$workdir/task-error" 2>&1 ||
    ! grep -q 'taskReviewNamespaces' "$workdir/task-error"; then
    echo "FAIL: expected taskReviewNamespaces validation for $invalid" >&2
    exit 1
  fi
done
render "$workdir/managed-ai-local-off.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=true \
  --set agentenv.local.aiPoolWithManagedIdentity=true \
  --set agentenv.local.enabled=false \
  --set-json 'agentenv.cubeServiceAccount.sharedNamespaces=["mesh-runtime"]'
render "$workdir/managed-ai-empty-pool.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=true \
  --set agentenv.local.aiPoolWithManagedIdentity=true \
  --set-json 'agentenv.local.namespacePool=[]' \
  --set-json 'agentenv.cubeServiceAccount.sharedNamespaces=["mesh-runtime"]'
render "$workdir/managed-ai-explicit.yaml" \
  --set-string global.componentsEnable.agentenv=true \
  --set-string agentenv.cubeServiceAccount.accessKey=ak-test \
  --set-string agentenv.cubeServiceAccount.secretKey=sk-test \
  --set agentenv.local.aiPoolWithManagedIdentity=true \
  --set-json 'agentenv.cubeServiceAccount.sharedNamespaces=["mesh-runtime"]'
# Null removes the chart defaults, reproducing the values tree retained by
# --reuse-values when the previous release predates the Observer settings.
render "$workdir/reused-values.yaml" \
  --is-upgrade --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set 'agentenv.cloudIDE=null,global.images.agentenvIdeVscode=null' \
  --set 'agentenv.delivery=null,agentenv.verification=null,agentenv.work=null,agentenv.archive=null,global.images.agentenvRuntimeWork=null'
render "$workdir/false-features.yaml" \
  --is-upgrade --set-string global.componentsEnable.agentenv=true \
  --set agentenv.cubeServiceAccount.create=false \
  --set agentenv.assistantExistingResources=true \
  --set-string agentenv.cloudIDE.enabled=false \
  --set-string 'agentenv.archive.enabled=false,agentenv.verification.enabled=false,agentenv.work.enabled=false'
render "$workdir/ide-provider-off.yaml" \
  --set global.componentsEnable.agentenv=true,agentenv.cloudIDE.providers.vscode.enabled=false \
  --set frontend.tls.enabled=true,frontend.tls.secretName=console,agentenv.cloudIDE.access.domain=ide.example.com \
  --set global.storageClass=global-sc
render "$workdir/ide-domain.yaml" \
  --set global.componentsEnable.agentenv=true,frontend.tls.enabled=true,frontend.tls.secretName=console \
  --set-string agentenv.cloudIDE.access.domain=IDE.Example.com.
if helm template "$RELEASE" "$CHART" --set global.componentsEnable.agentenv=true \
  --set-string agentenv.cloudIDE.access.domain=https://ide.example.com >"$workdir/ide-domain.out" 2>&1 ||
  ! grep -q 'agentenv.cloudIDE.access.domain' "$workdir/ide-domain.out"; then
  echo 'FAIL: Cloud IDE domain must be a bare DNS suffix' >&2
  exit 1
fi
render "$workdir/ide-custom.yaml" \
  --set global.componentsEnable.agentenv=true,global.storageClass=global-sc \
  --set agentenv.ideVscodeImage=registry.example.com/tools/ide:test \
  --set agentenv.cloudIDE.workspace.pvcEnabled=false,agentenv.cloudIDE.workspace.storageClassName=custom-sc \
  --set agentenv.cloudIDE.workspace.defaultSize=20Gi,agentenv.cloudIDE.resources.defaultProfile=light \
  --set agentenv.cloudIDE.resources.profiles.light.requests.memory=384Mi \
  --set agentenv.cloudIDE.lifecycle.idleTimeoutMinutes=30,agentenv.cloudIDE.lifecycle.permissionRecheckSeconds=15 \
  --set agentenv.cloudIDE.access.allowSameOrigin=false,agentenv.cloudIDE.access.domain=ide.example.com \
  --set agentenv.archive.enabled=true,agentenv.archive.bucket=test,agentenv.archive.existingSecret=archive \
  --set agentenv.archive.endpoint=https://s3.example.com,agentenv.archive.maxBytes=134217728
# Workspace history and companion Pods have independent switches.
workspace_archive=(
  --set global.componentsEnable.agentenv=true,agentenv.cloudIDE.archive.enabled=true
  --set agentenv.archive.enabled=true,agentenv.archive.bucket=test,agentenv.archive.existingSecret=archive
  --set agentenv.archive.endpoint=https://s3.example.com
)
render "$workdir/workspace-defaults.yaml" "${workspace_archive[@]}"
render "$workdir/workspace-no-ide.yaml" "${workspace_archive[@]}" \
  --set agentenv.cloudIDE.enabled=false,agentenv.cloudIDE.archive.prefix=history/ \
  --set agentenv.cloudIDE.archive.maxRevisions=3,agentenv.cloudIDE.archive.aiPoolHoldMinutes=45 \
  --set-string agentenv.cloudIDE.archive.maxBytes=10737418240
for invalid in 'agentenv.archive=null' 'agentenv.cloudIDE.archive.prefix=agentenv/tasks/' \
  'agentenv.cloudIDE.archive.maxBytes=0' 'agentenv.cloudIDE.archive.maxRevisions=-1' \
  'agentenv.cloudIDE.archive.aiPoolHoldMinutes=0'; do
  if helm template "$RELEASE" "$CHART" "${workspace_archive[@]}" --set "$invalid" >"$workdir/workspace-invalid.out" 2>&1 ||
     ! grep -q 'agentenv.cloudIDE.archive' "$workdir/workspace-invalid.out"; then
    echo "FAIL: workspace archive should reject $invalid" >&2
    exit 1
  fi
done
if helm template "$RELEASE" "$CHART" --set global.componentsEnable.agentenv=true \
  --set agentenv.cloudIDE.lifecycle.permissionRecheckSeconds=61 >"$workdir/ide-recheck.out" 2>&1 ||
  ! grep -q 'permissionRecheckSeconds' "$workdir/ide-recheck.out"; then
  echo 'FAIL: Cloud IDE must reject permission checks longer than 60 seconds' >&2
  exit 1
fi
if helm template "$RELEASE" "$CHART" -n kubecube-system --is-upgrade \
  --set-string global.componentsEnable.agentenv=true \
  --set 'agentenv.archive=null,agentenv.verification.enabled=true' >"$workdir/no-archive.out" 2>&1 ||
  ! grep -q 'verification requires agentenv.archive.enabled' "$workdir/no-archive.out"; then
  echo 'FAIL: QA must explicitly reject an upgrade without an archive' >&2
  exit 1
fi

if helm template "$RELEASE" "$CHART" -n kubecube-system \
  --set-string global.componentsEnable.agentenv=true \
  --set-string agentenv.local.workspace.tenant=tenant-a >"$workdir/mismatch.out" 2>&1; then
  echo 'FAIL: a lone agentenv.local.workspace.tenant rendered instead of being refused' >&2
  exit 1
fi
if helm template "$RELEASE" "$CHART" -n kubecube-system \
  --set-string global.componentsEnable.agentenv=true \
  --set-string agentenv.cubeServiceAccount.accessKey=ak-only >"$workdir/half.out" 2>&1; then
  echo 'FAIL: a lone legacy accessKey rendered instead of being refused' >&2
  exit 1
fi

# The pool is a security boundary: a malformed one must fail the render instead of
# provisioning something the operator did not mean (a duplicate would hand two
# environments the same namespace, the source workspace would collapse the shared and
# the exclusive model, and an invalid DNS name would be rejected by the API server
# halfway through an install).
refuse_pool() { # label, pool value
  local label=$1 value=$2
  if helm template "$RELEASE" "$CHART" -n kubecube-system \
    --set-string global.componentsEnable.agentenv=true \
    --set agentenv.cubeServiceAccount.create=false \
    --set-string "agentenv.local.namespacePool=${value}" >"$workdir/refuse.${label}.out" 2>&1; then
    echo "FAIL: pool '${label}' rendered instead of being refused" >&2
    exit 1
  fi
  if ! grep -q 'namespacePool' "$workdir/refuse.${label}.out"; then
    echo "FAIL: pool '${label}' was refused without naming agentenv.local.namespacePool" >&2
    sed -e 's/^/       /' "$workdir/refuse.${label}.out" >&2
    exit 1
  fi
}
refuse_pool empty '{}'
refuse_pool duplicate '{pool-a,pool-a}'
refuse_pool source '{agentenv-workloads}'
refuse_pool invalid-name '{Pool-A}'

for value in '"mesh-runtime"' '[false]' '[""]' '["Not-valid"]' '["kube-system"]' '["kubecube-system"]' \
  '["agentenv-workloads"]' '["pool-a"]' '["mesh-runtime","mesh-runtime"]'; do
  if helm template "$RELEASE" "$CHART" -n kubecube-system \
    --set-string global.componentsEnable.agentenv=true \
    --set agentenv.cubeServiceAccount.create=true \
    --set agentenv.local.aiPoolWithManagedIdentity=true \
    --set-json 'agentenv.local.namespacePool=["pool-a"]' \
    --set-json "agentenv.local.aiSourceNamespaces=$value" >"$workdir/refuse-sources.out" 2>&1 ||
    ! grep -q 'aiSourceNamespaces' "$workdir/refuse-sources.out"; then
    echo "FAIL: expected aiSourceNamespaces validation failure for $value" >&2
    exit 1
  fi
done

helm package "$CHART" -d "$workdir" >/dev/null

WORKDIR="$workdir" python3 - <<'PY'
import json
import os
import sys
import tarfile
import yaml

workdir = os.environ['WORKDIR']
failures = []


def fail(message):
    failures.append(message)


def load(name):
    with open(os.path.join(workdir, name)) as handle:
        return [d for d in yaml.safe_load_all(handle) if d]


def objects(docs, kind=None, name=None, namespace=None):
    found = []
    for doc in docs:
        meta = doc.get('metadata') or {}
        if kind is not None and doc.get('kind') != kind:
            continue
        if name is not None and meta.get('name') != name:
            continue
        if namespace is not None and meta.get('namespace') != namespace:
            continue
        found.append(doc)
    return found


def deployment(docs, name='agentenv'):
    found = objects(docs, 'Deployment', name, 'kubecube-system')
    if len(found) != 1:
        fail('expected one agentenv Deployment, found %d' % len(found))
        return None
    return found[0]


def container_env(spec):
    return {e['name']: e for e in spec['containers'][0].get('env', [])}


def check_kept_namespace(docs, label):
    ns = objects(docs, 'Namespace', 'agentenv-workloads')
    if len(ns) != 1:
        fail('%s: missing agentenv-workloads Namespace' % label)
        return None
    annotations = ns[0].get('metadata', {}).get('annotations', {})
    if annotations.get('helm.sh/resource-policy') != 'keep':
        fail('%s: workspace Namespace must carry helm.sh/resource-policy=keep' % label)
    if annotations.get('kubecube.io/agentenv-workspace') != 'true':
        fail('%s: workspace Namespace must carry the agentenv ownership marker' % label)
    return ns[0]


def check_local_mode(docs, label, labels_expected, managed_ai=False):
    sa = objects(docs, 'ServiceAccount', 'agentenv-orchestrator', 'kubecube-system')
    if len(sa) != 1:
        fail('%s: missing agentenv-orchestrator ServiceAccount' % label)
    elif sa[0].get('automountServiceAccountToken') is not False:
        fail('%s: agentenv-orchestrator ServiceAccount must not auto-mount' % label)

    roles = objects(docs, 'Role', 'agentenv-orchestrator', 'agentenv-workloads')
    bindings = objects(docs, 'RoleBinding', 'agentenv-orchestrator', 'agentenv-workloads')
    if len(roles) != 1 or len(bindings) != 1:
        fail('%s: missing namespaced Role/RoleBinding in agentenv-workloads' % label)
    if objects(docs, 'ClusterRole', 'agentenv-orchestrator') or objects(docs, 'ClusterRoleBinding', 'agentenv-orchestrator'):
        fail('%s: local identity must not have cluster-scoped RBAC' % label)
    if roles:
        # SSA PATCH that creates an absent object is authorized as both create
        # and patch. These whitelisted resources are all created through SSA, so
        # their create verb is mandatory; a regression that removes it fails here
        # (env-10e0c831 anchor 403). No resource has update except pods/proxy.
        expected_rules = {
            ('', 'configmaps'): {'get', 'create', 'patch', 'delete'},
            ('', 'persistentvolumeclaims'): {'get', 'create', 'patch', 'delete'},
            ('', 'secrets'): {'get', 'create', 'patch', 'delete'},
            ('', 'services'): {'get', 'create', 'patch', 'delete'},
            ('', 'pods'): {'get', 'list'},
            ('', 'pods/proxy'): {'get', 'create', 'update'},
            ('apps', 'daemonsets'): {'get', 'create', 'patch', 'delete'},
            ('apps', 'deployments'): {'get', 'create', 'patch', 'delete'},
            ('apps', 'statefulsets'): {'get', 'create', 'patch', 'delete'},
            ('batch', 'jobs'): {'get', 'create', 'patch', 'delete'},
            ('networking.k8s.io', 'ingresses'): {'get', 'create', 'patch', 'delete'},
            ('networking.k8s.io', 'networkpolicies'): {'get', 'create', 'patch', 'delete'},
            ('app.kubecube.io', 'agentenvironments'): {'get', 'create', 'patch', 'delete'},
        }
        actual_rules = {}
        for rule in roles[0].get('rules', []):
            resources = rule.get('resources', [])
            groups = rule.get('apiGroups', [])
            verbs = rule.get('verbs', [])
            if '*' in resources or '*' in groups or '*' in verbs:
                fail('%s: local Role contains a wildcard rule' % label)
            if 'namespaces' in resources or 'clusterroles' in resources or 'clusterrolebindings' in resources or 'rolebindings' in resources:
                fail('%s: local Role grants namespace or cluster RBAC creation: %s' % (label, resources))
            if 'platform-admin' in resources or 'platform-admin' in verbs:
                fail('%s: local Role reaches platform-admin' % label)
            for group in groups:
                for resource in resources:
                    actual_rules[(group, resource)] = set(verbs)
        if actual_rules != expected_rules:
            fail('%s: local Role rules differ from the local_service.go allowlist: %r' % (label, actual_rules))
    if bindings:
        binding = bindings[0]
        if binding.get('roleRef', {}).get('kind') != 'Role':
            fail('%s: RoleBinding must reference a namespaced Role' % label)
        subjects = binding.get('subjects', [])
        if len(subjects) != 1 or subjects[0].get('kind') != 'ServiceAccount' or subjects[0].get('name') != 'agentenv-orchestrator' or subjects[0].get('namespace') != 'kubecube-system':
            fail('%s: RoleBinding must bind only agentenv-orchestrator in kubecube-system' % label)

    ns = check_kept_namespace(docs, label)
    if ns:
        got = ns.get('metadata', {}).get('labels', {})
        for key, value in labels_expected.items():
            if got.get(key) != value:
                fail('%s: Namespace label %s=%r, want %r' % (label, key, got.get(key), value))
        if not labels_expected:
            for key in ('kubecube.io/namespace-owner', 'kubecube.io/namespace-tenant', 'kubecube.io/namespace-level'):
                if key in got:
                    fail('%s: unowned workspace unexpectedly carries %s' % (label, key))

    dep = deployment(docs)
    if dep:
        spec = dep['spec']['template']['spec']
        if spec.get('serviceAccountName') != 'agentenv-orchestrator':
            fail('%s: agentenv backend must use agentenv-orchestrator' % label)
        if spec.get('automountServiceAccountToken') is not False:
            fail('%s: agentenv backend must disable automatic token mount' % label)
        env = container_env(spec)
        if env.get('AGENTENV_LOCAL_NAMESPACE', {}).get('value') != 'agentenv-workloads':
            fail('%s: AGENTENV_LOCAL_NAMESPACE is missing or wrong' % label)
        if env.get('AGENTENV_LOCAL_CLUSTER', {}).get('value') != 'pivot-cluster':
            fail('%s: AGENTENV_LOCAL_CLUSTER is missing or wrong' % label)
        if managed_ai:
            if 'CUBE_SERVICE_ACCESS_KEY' not in env or 'CUBE_SERVICE_SECRET_KEY' not in env:
                fail('%s: managed AI pool must keep the managed AK/SK env references' % label)
            if env.get('AGENTENV_AI_LOCAL_POOL', {}).get('value') != 'true':
                fail('%s: AGENTENV_AI_LOCAL_POOL must be true' % label)
        else:
            if 'CUBE_SERVICE_ACCESS_KEY' in env or 'CUBE_SERVICE_SECRET_KEY' in env:
                fail('%s: local mode must not also mount legacy AK/SK' % label)
            if 'AGENTENV_AI_LOCAL_POOL' in env or 'AGENTENV_AI_SOURCE_NAMESPACES' in env:
                fail('%s: local mode must not enable managed AI pool settings' % label)
        mounts = {m['name']: m for m in spec['containers'][0].get('volumeMounts', [])}
        mount = mounts.get('agentenv-orchestrator-token')
        if not mount or mount.get('mountPath') != '/var/run/secrets/kubernetes.io/serviceaccount':
            fail('%s: Projected token is not mounted at the standard in-cluster path' % label)
        volumes = {v['name']: v for v in spec.get('volumes', [])}
        vol = volumes.get('agentenv-orchestrator-token', {})
        sources = vol.get('projected', {}).get('sources', [])
        kinds = [next(iter(s)) for s in sources]
        if 'serviceAccountToken' not in kinds or 'configMap' not in kinds or 'downwardAPI' not in kinds:
            fail('%s: Projected token volume must carry token, CA and namespace' % label)
        for source in sources:
            sat = source.get('serviceAccountToken')
            if sat and sat.get('path') != 'token':
                fail('%s: Projected token path must be token' % label)
            use = source.get('configMap', {}).get('name')
            if use and use != 'kube-root-ca.crt':
                fail('%s: Projected CA must come from kube-root-ca.crt' % label)
        if any('hostPath' in v for v in spec.get('volumes', [])):
            fail('%s: agentenv backend must not use hostPath' % label)
        if spec['containers'][0].get('securityContext', {}).get('privileged'):
            fail('%s: agentenv backend must not be privileged' % label)

    # Only the agentenv backend may name the orchestrator ServiceAccount.
    workloads = [d for d in docs if d.get('kind') in ('Deployment', 'StatefulSet', 'DaemonSet', 'Job', 'CronJob', 'Pod')]
    for workload in workloads:
        spec = workload.get('spec', {})
        if workload.get('kind') == 'CronJob':
            spec = spec.get('jobTemplate', {}).get('spec', {})
        pod = spec.get('template', {}).get('spec', spec)
        if pod.get('serviceAccountName') == 'agentenv-orchestrator' and workload.get('metadata', {}).get('name') != 'agentenv':
            fail('%s: another workload %s uses the orchestrator ServiceAccount' % (label, workload.get('metadata', {}).get('name')))
    return dep


def check_no_local(docs, label):
    """The managed identity, explicit mode or a disabled opt-in must stay untouched."""
    if (objects(docs, 'ServiceAccount', 'agentenv-orchestrator')
            or objects(docs, 'Role', 'agentenv-orchestrator')
            or objects(docs, 'RoleBinding', 'agentenv-orchestrator')):
        fail('%s: local orchestrator identity rendered without the opt-in' % label)
    pool = [
        d for d in docs
        if d.get('kind') == 'Namespace'
        and (d.get('metadata') or {}).get('labels', {}).get('kubecube.io/agentenv-workspace-pool') == 'true'
    ]
    if pool:
        fail('%s: local namespace pool rendered without the opt-in' % label)
    dep = deployment(docs)
    if dep:
        spec = dep['spec']['template']['spec']
        if spec.get('serviceAccountName') != 'agentenv':
            fail('%s: backend must use the agentenv ServiceAccount when the opt-in is off' % label)
        if any(v.get('name') == 'agentenv-orchestrator-token' for v in spec.get('volumes', [])):
            fail('%s: local token rendered without the opt-in' % label)
        env = container_env(spec)
        for name in ('AGENTENV_AI_LOCAL_POOL', 'AGENTENV_AI_SOURCE_NAMESPACES', 'AGENTENV_LOCAL_NAMESPACE',
                     'AGENTENV_LOCAL_CLUSTER', 'AGENTENV_LOCAL_NAMESPACE_POOL',
                     'AGENTENV_POOL_PROXY_SOURCE_CIDRS'):
            if name in env:
                fail('%s: %s rendered without the opt-in' % (label, name))


def check_managed_identity_preserved(docs, label):
    users = [
        d for d in docs
        if d.get('kind') == 'User'
        and (d.get('metadata') or {}).get('name', '').startswith('agentenv-orchestrator-')
    ]
    if len(users) != 1:
        fail('%s: expected one managed AgentEnv User, found %d' % (label, len(users)))
        return
    user = users[0]['metadata']['name']
    keys = [d for d in docs if d.get('kind') == 'Key' and (d.get('spec') or {}).get('user') == user]
    secrets = objects(docs, 'Secret', 'agentenv-orchestrator-keys', 'kubecube-system')
    if len(keys) != 1 or len(secrets) != 1:
        fail('%s: managed AgentEnv Key/Secret is missing' % label)
    grants = []
    for binding in objects(docs, 'RoleBinding', namespace='mesh-runtime'):
        if (binding.get('roleRef', {}).get('kind') == 'Role'
                and any(s.get('kind') == 'User' and s.get('name') == user for s in binding.get('subjects', []))):
            grants.append(binding)
    if len(grants) != 1:
        fail('%s: sharedNamespaces mesh-runtime grant is missing' % label)


def check_pool(docs, label, expected, want_netpol=True):
    """Assert the dedicated-namespace pool contract for one render.

    The pool is the security boundary that carries local dedicated_ns and AI working
    environments: it is pre-provisioned by Helm, exclusive per environment, hidden from
    the console space selector, retained across disable/switch/uninstall, and bound to
    the orchestrator identity with a narrow namespaced Role only.
    """
    pool_ns = [
        d for d in docs
        if d.get('kind') == 'Namespace'
        and (d.get('metadata') or {}).get('labels', {}).get('kubecube.io/agentenv-workspace-pool') == 'true'
    ]
    names = [(d.get('metadata') or {}).get('name') for d in pool_ns]
    if names != expected:
        fail('%s: pool namespaces %r, want %r' % (label, names, expected))

    for ns in pool_ns:
        name = ns['metadata']['name']
        annotations = ns['metadata'].get('annotations', {})
        labels = ns['metadata'].get('labels', {})
        if annotations.get('helm.sh/resource-policy') != 'keep':
            fail('%s: pool namespace %s must carry helm.sh/resource-policy=keep' % (label, name))
        if annotations.get('kubecube.io/agentenv-workspace-pool') != 'true':
            fail('%s: pool namespace %s must carry the pool marker annotation' % (label, name))
        # Hidden from the console space selector: the owner is the platform component,
        # never a project/tenant, and the level is the agentenv dedicated level. No
        # tenant label means no tenant membership grants access.
        if labels.get('kubecube.io/namespace-owner') != 'agentenv':
            fail('%s: pool namespace %s owner label %r, want agentenv' % (label, name, labels.get('kubecube.io/namespace-owner')))
        if labels.get('kubecube.io/namespace-level') != 'agentenv':
            fail('%s: pool namespace %s level label %r, want agentenv' % (label, name, labels.get('kubecube.io/namespace-level')))
        if 'kubecube.io/namespace-tenant' in labels:
            fail('%s: pool namespace %s must not carry a tenant label' % (label, name))

        sa = objects(docs, 'ServiceAccount', 'agentenv-orchestrator', 'kubecube-system')
        if len(sa) != 1:
            fail('%s: pool requires the agentenv-orchestrator ServiceAccount' % label)
        roles = objects(docs, 'Role', 'agentenv-orchestrator', name)
        bindings = objects(docs, 'RoleBinding', 'agentenv-orchestrator', name)
        if len(roles) != 1 or len(bindings) != 1:
            fail('%s: pool namespace %s needs exactly one Role and RoleBinding, found %d/%d'
                 % (label, name, len(roles), len(bindings)))
        quotas = objects(docs, 'ResourceQuota', 'agentenv-quota', name)
        limits = objects(docs, 'LimitRange', 'agentenv-limits', name)
        if len(quotas) != 1 or len(limits) != 1:
            fail('%s: pool namespace %s needs one ResourceQuota and LimitRange, found %d/%d'
                 % (label, name, len(quotas), len(limits)))
        # Retention is deliberately split: the namespace and its guards are kept,
        # its grants are not. A retained namespace must not retain a live grant,
        # or disabling agentenv / switching to AK/SK / uninstalling would leave the
        # orchestrator able to act in a tenant-owned namespace.
        for kind, obj_name in (('Role', 'agentenv-orchestrator'), ('RoleBinding', 'agentenv-orchestrator')):
            found = objects(docs, kind, obj_name, name)
            if found:
                kept = (found[0].get('metadata', {}).get('annotations', {}) or {}).get('helm.sh/resource-policy')
                if kept == 'keep':
                    fail('%s: pool %s in %s is retained; disabling local mode, switching to AK/SK or '
                         'uninstalling must revoke it' % (label, kind, name))
        for kind, obj_name in (('ResourceQuota', 'agentenv-quota'), ('LimitRange', 'agentenv-limits'),
                               ('NetworkPolicy', 'agentenv-isolated-default')):
            found = objects(docs, kind, obj_name, name)
            if found:
                kept = (found[0].get('metadata', {}).get('annotations', {}) or {}).get('helm.sh/resource-policy')
                if kept != 'keep':
                    fail('%s: pool %s in %s must stay retained with the namespace: it is a guard, '
                         'not a grant' % (label, kind, name))

        netpols = objects(docs, 'NetworkPolicy', 'agentenv-isolated-default', name)
        if want_netpol and len(netpols) != 1:
            fail('%s: pool namespace %s needs the isolation NetworkPolicy, found %d' % (label, name, len(netpols)))
        if not want_netpol and netpols:
            fail('%s: networkPolicy.enabled=false must not render a pool NetworkPolicy in %s' % (label, name))
        # PE-13: external NodePort traffic to socat gateway Pods must be admitted
        # by a dedicated policy selecting only gateway Pods, not by widening the
        # isolation baseline that also covers runtime and middleware Pods.
        gateways = objects(docs, 'NetworkPolicy', 'agentenv-gateway-ingress', name)
        if want_netpol and len(gateways) != 1:
            fail('%s: pool namespace %s needs exactly one agentenv-gateway-ingress NetworkPolicy, found %d'
                 % (label, name, len(gateways)))
        if not want_netpol and gateways:
            fail('%s: networkPolicy.enabled=false must not render agentenv-gateway-ingress in %s' % (label, name))
        if gateways:
            gw = gateways[0]
            gw_meta = gw.get('metadata') or {}
            if (gw_meta.get('annotations') or {}).get('helm.sh/resource-policy') != 'keep':
                fail('%s: agentenv-gateway-ingress in %s must stay retained with the namespace' % (label, name))
            if (gw_meta.get('labels') or {}).get('kubecube.io/app') != 'agentenv':
                fail('%s: agentenv-gateway-ingress in %s must carry label kubecube.io/app=agentenv' % (label, name))
            gw_spec = gw.get('spec') or {}
            if gw_spec.get('policyTypes') != ['Ingress']:
                fail('%s: agentenv-gateway-ingress in %s must be an Ingress-only policy, got %r'
                     % (label, name, gw_spec.get('policyTypes')))
            gw_sel = gw_spec.get('podSelector') or {}
            exprs = gw_sel.get('matchExpressions') or []
            if ('matchLabels' in gw_sel or len(exprs) != 1
                    or exprs[0].get('key') != 'agentenv.kubecube.io/gateway-for'
                    or exprs[0].get('operator') != 'Exists'):
                fail('%s: agentenv-gateway-ingress in %s must select only Pods with gateway-for present, got %r'
                     % (label, name, gw_sel))
            rules = gw_spec.get('ingress') or []
            ok_rule = (
                len(rules) == 1
                and 'from' not in rules[0]
                and len(rules[0].get('ports') or []) == 1
                and rules[0]['ports'][0].get('protocol') == 'TCP'
                and str(rules[0]['ports'][0].get('port')) == '18000'
            )
            if not ok_rule:
                fail('%s: agentenv-gateway-ingress in %s must admit TCP 18000 from any peer only, got %r'
                     % (label, name, rules))

        if quotas:
            hard = quotas[0].get('spec', {}).get('hard', {})
            # The defaults must cover a 2 CPU / 4 Gi environment including its init
            # containers, or the first environment fails to schedule in a fresh namespace.
            for key in ('pods', 'requests.cpu', 'requests.memory', 'limits.cpu', 'limits.memory', 'persistentvolumeclaims'):
                if key not in hard:
                    fail('%s: pool quota in %s is missing %s' % (label, name, key))
        if netpols:
            spec = netpols[0].get('spec', {})
            if sorted(spec.get('policyTypes', [])) != ['Egress', 'Ingress']:
                fail('%s: pool NetworkPolicy in %s must be default-deny on both directions' % (label, name))
            text = repr(spec)
            # envd seed (18080) and noVNC (6080) arrive through the kube-apiserver
            # Pod HTTP Proxy, not from the agentenv Pod: the environment policy lets
            # those ports in from any peer (its port-only ingress rule), so the
            # baseline only has to avoid cutting them off. DNS is the egress side.
            for port in ('18080', '6080', '53'):
                if port not in text:
                    fail('%s: pool NetworkPolicy in %s does not keep port %s reachable' % (label, name, port))
            # MCP: a Pod NetworkPolicy is a union, so every rule this baseline adds is
            # permanent and cannot be narrowed by the per-environment policy. The AI
            # environment therefore reaches the platform MCP surface through the
            # release namespace's agentenv Pods on the LLM-proxy port, and nothing
            # wider. A rule that admitted the whole release namespace, or any peer at
            # all, on that port would hand the endpoint to anything running here.
            mcp_rules = []
            lport = str(8081)
            for rule in spec.get('egress', []):
                ports = [str(p.get('port')) for p in (rule.get('ports') or [])]
                if lport in ports:
                    mcp_rules.append(rule)
            if not mcp_rules:
                fail('%s: pool NetworkPolicy in %s does not keep the MCP/LLM proxy port %s reachable'
                     % (label, name, lport))
            for rule in mcp_rules:
                peers = rule.get('to') or []
                if not peers:
                    fail('%s: pool NetworkPolicy in %s admits port %s to every peer'
                         % (label, name, lport))
                    continue
                for peer in peers:
                    if 'ipBlock' in peer:
                        fail('%s: pool NetworkPolicy in %s admits port %s to an ipBlock'
                             % (label, name, lport))
                    if 'namespaceSelector' not in peer:
                        fail('%s: pool NetworkPolicy in %s admits port %s to a bare podSelector, '
                             'which matches this namespace only' % (label, name, lport))
                    sel = (peer.get('namespaceSelector') or {}).get('matchLabels') or {}
                    if sel.get('kubernetes.io/metadata.name') != 'kubecube-system':
                        fail('%s: pool NetworkPolicy in %s admits port %s to namespace %r, want the '
                             'release namespace' % (label, name, lport, sel))
                    pod = (peer.get('podSelector') or {}).get('matchLabels') or {}
                    if pod.get('kubecube.io/app') != 'agentenv':
                        fail('%s: pool NetworkPolicy in %s admits port %s to Pods labelled %r, want '
                             'kubecube.io/app=agentenv' % (label, name, lport, pod))

        if roles:
            actual = {}
            for rule in roles[0].get('rules', []):
                resources = rule.get('resources', [])
                groups = rule.get('apiGroups', [])
                verbs = rule.get('verbs', [])
                if '*' in resources or '*' in groups or '*' in verbs:
                    fail('%s: pool Role in %s contains a wildcard rule' % (label, name))
                for forbidden in ('namespaces', 'clusterroles', 'clusterrolebindings', 'rolebindings', 'serviceaccounts'):
                    if forbidden in resources:
                        fail('%s: pool Role in %s grants %s' % (label, name, forbidden))
                if 'create' in verbs and ('namespaces' in resources or 'persistentvolumes' in resources):
                    fail('%s: pool Role in %s grants global object creation' % (label, name))
                for group in groups:
                    for resource in resources:
                        actual[(group, resource)] = set(verbs)
            # The cleanup whitelist: listing the environment resources and deleting
            # leftover runtime Pods. A namespace is only reusable once cleanup verified
            # it is empty, so list on the whitelist is required and nothing else is.
            expected_whitelist = {
                ('', 'configmaps'), ('', 'persistentvolumeclaims'), ('', 'secrets'), ('', 'services'),
                ('', 'pods'), ('', 'pods/proxy'),
                ('apps', 'daemonsets'), ('apps', 'deployments'), ('apps', 'statefulsets'),
                ('batch', 'jobs'),
                ('networking.k8s.io', 'ingresses'), ('networking.k8s.io', 'networkpolicies'),
                ('app.kubecube.io', 'agentenvironments'),
            }
            if set(actual) != expected_whitelist:
                fail('%s: pool Role in %s rules differ from the cleanup whitelist: %r'
                     % (label, name, sorted(set(actual) - expected_whitelist)))
            for key, verbs in actual.items():
                if key != ('', 'pods/proxy') and 'update' in verbs:
                    fail('%s: pool Role in %s grants update outside pods/proxy: %r' % (label, name, key))
                if key[1] in ('configmaps', 'secrets', 'services', 'persistentvolumeclaims',
                              'deployments', 'statefulsets', 'daemonsets', 'jobs',
                              'networkpolicies', 'ingresses', 'agentenvironments', 'pods'):
                    if 'list' not in verbs:
                        fail('%s: pool Role in %s must allow list on %s for the reuse check' % (label, name, key[1]))
                if key == ('', 'pods') and 'delete' in verbs:
                    fail('%s: pool Role in %s grants Pod delete, which the local client never issues: '
                         'cleanup only deletes objects matching the environment prefix, and a pooled '
                         'environment keeps canonical object names' % (label, name))

        if bindings:
            binding = bindings[0]
            if binding.get('roleRef', {}).get('kind') != 'Role':
                fail('%s: pool RoleBinding in %s must reference a namespaced Role' % (label, name))
            subjects = binding.get('subjects', [])
            if len(subjects) != 1:
                fail('%s: pool RoleBinding in %s must bind exactly one subject' % (label, name))
            else:
                subject = subjects[0]
                if (subject.get('kind'), subject.get('name'), subject.get('namespace')) != (
                        'ServiceAccount', 'agentenv-orchestrator', 'kubecube-system'):
                    fail('%s: pool RoleBinding in %s binds %r' % (label, name, subject))

    # The backend receives the same list as one comma-separated variable.
    dep = deployment(docs)
    if dep and expected:
        env = container_env(dep['spec']['template']['spec'])
        if env.get('AGENTENV_LOCAL_NAMESPACE_POOL', {}).get('value') != ','.join(expected):
            fail('%s: AGENTENV_LOCAL_NAMESPACE_POOL %r, want %r'
                 % (label, env.get('AGENTENV_LOCAL_NAMESPACE_POOL', {}).get('value'), ','.join(expected)))


local = load('local.yaml')
check_local_mode(local, 'local', {
    'kubecube.io/namespace-owner': 'project-project-a',
    'kubecube.io/namespace-tenant': 'tenant-a',
    'kubecube.io/namespace-level': 'space',
})
unowned = load('unowned.yaml')
check_local_mode(unowned, 'unowned', {})
# The unowned render is a local-mode render too, but its namespace carries no
# ownership labels; check_local_mode proves that and the SpaceSelector labels.
if objects(unowned, 'Role', 'agentenv-orchestrator', 'agentenv-workloads'):
    for ns in objects(unowned, 'Namespace', 'agentenv-workloads'):
        if 'kubecube.io/namespace-level' in ns.get('metadata', {}).get('labels', {}):
            fail('unowned: a level label without an owner would be inconsistent')

upgrade = load('upgrade.yaml')
check_local_mode(upgrade, 'upgrade', {})
local_names = sorted((d.get('kind'), (d.get('metadata') or {}).get('name')) for d in local)
upgrade_names = sorted((d.get('kind'), (d.get('metadata') or {}).get('name')) for d in upgrade)
if local_names != upgrade_names:
    fail('upgrade: rendered object set differs from the install render')

# The pool is provisioned for the default local mode in every render that keeps local
# mode on: install, unowned and upgrade. A customized pool provisions exactly its names.
DEFAULT_POOL = ['agentenv-isolated-0', 'agentenv-isolated-1']
check_pool(load('local.yaml'), 'local-pool', DEFAULT_POOL)
check_pool(load('unowned.yaml'), 'unowned-pool', DEFAULT_POOL)
check_pool(load('upgrade.yaml'), 'upgrade-pool', DEFAULT_POOL)
check_pool(load('custom-pool.yaml'), 'custom-pool', ['pool-a', 'pool-b'])
check_pool(load('single-pool.yaml'), 'single-pool', ['pool-only'])
check_pool(load('no-netpol.yaml'), 'no-netpol', DEFAULT_POOL, want_netpol=False)
# The control-plane Pod Proxy source is the only way a pooled environment's envd
# becomes reachable through the apiserver. It must be explicit or auto-detected,
# never a port-only rule, and never omitted silently.
proxy = load('proxy-cidr.yaml')
proxy_env = container_env(deployment(proxy)['spec']['template']['spec'])
if proxy_env.get('AGENTENV_POOL_PROXY_SOURCE_CIDRS', {}).get('value') != '10.9.9.9/32,10.9.9.10/32':
    fail('proxy-cidr: AGENTENV_POOL_PROXY_SOURCE_CIDRS %r, want the configured CSV'
         % proxy_env.get('AGENTENV_POOL_PROXY_SOURCE_CIDRS', {}).get('value'))
# The address is never guessed. Measured on a Calico IPIP pivot, the apiserver is
# hostNetwork on the master's node IP yet reaches Pods through tunl0 with the tunnel's
# own source, so a policy naming the node IP blocks the Pod Proxy entirely. An offline
# render must therefore leave the variable out rather than derive it.
for name, docs in (('local', local), ('unowned', unowned), ('upgrade', upgrade)):
    env = container_env(deployment(docs)['spec']['template']['spec'])
    if 'AGENTENV_POOL_PROXY_SOURCE_CIDRS' in env:
        fail('%s: an offline render must not invent a control-plane source' % name)
# Explicit AK/SK and local.enabled=false are the two ways to leave local mode. Neither may
# provision a pool: the identities that would use it are not rendered either.
pool_off = [
    d for d in load('legacy.yaml') + load('off.yaml') + load('disabled.yaml')
    if d.get('kind') == 'Namespace'
    and (d.get('metadata') or {}).get('labels', {}).get('kubecube.io/agentenv-workspace-pool') == 'true'
]
if pool_off:
    fail('legacy/off/disabled: a pool namespace was provisioned outside local mode: %r'
         % [d['metadata']['name'] for d in pool_off])
for name in ('legacy', 'off'):
    env = container_env(deployment(load(name + '.yaml'))['spec']['template']['spec'])
    if 'AGENTENV_LOCAL_NAMESPACE_POOL' in env:
        fail('%s: non-local mode must not pass AGENTENV_LOCAL_NAMESPACE_POOL' % name)

for name in ('reused-values', 'false-features'):
    docs = load(name + '.yaml')
    dep = check_local_mode(docs, name, {})
    if dep:
        spec = dep['spec']['template']['spec']
        if {'AGENTENV_DELIVERY_REGISTRIES', 'AGENTENV_VERIFICATION_IMAGE', 'AGENTENV_WORK_IMAGE',
                'AGENTENV_BROWSER_DRAFT_URL', 'ARTIFACT_SPOOL_DIR', 'S3_ENDPOINT', 'AGENTENV_WORKSPACE_ARCHIVE_ENABLED'} & set(container_env(spec)):
            fail(name + ': an optional feature was enabled implicitly')
        if {'delivery-registry', 'archive-spool', 'archive-ca'} & {v['name'] for v in spec.get('volumes', [])}:
            fail(name + ': optional feature volume present')
    for config in objects(docs, 'ConfigMap', 'nginx-config'):
        location = config['data']['nginx.conf'].partition('location ^~ /api/v1/agentenv/ {')[2].partition('}')[0]
        if 'client_max_body_size 16m;' not in location or 'proxy_request_buffering off;' in location:
            fail(name + ': changed the upload limit without enabling the archive')


def check_ide(docs, name, enabled, expected, limit='16m'):
    env = container_env(deployment(docs)['spec']['template']['spec'])
    values = {key: entry.get('value') for key, entry in env.items()}
    expected['AGENTENV_CLOUD_IDE_ENABLED'] = str(enabled).lower()
    for key, value in expected.items():
        if values.get(key) != value:
            fail(f'{name}: expected {key}={value!r}, got {values.get(key)!r}')
    nginx = objects(docs, 'ConfigMap', 'nginx-config')[0]['data']['nginx.conf']
    api, _, proxy = nginx.partition('location ~ ^/api/v1/agentenv/v1/environments/[^/]+/ide/vscode/proxy')
    if not enabled:
        if 'IDE_VSCODE_IMAGE' in env or proxy:
            fail(name + ': disabled IDE retained its image or proxy')
        return
    proxy = proxy.partition('}')[0]
    if not all(directive in proxy for directive in ('client_max_body_size 100m;', 'proxy_send_timeout 3600s;',
            'proxy_request_buffering off;', 'proxy_pass $agentenv_upstream$request_uri;')):
        fail(name + ': missing IDE streaming proxy directives')
    api = api.partition('location ^~ /api/v1/agentenv/ {')[2]
    if not all(directive in api for directive in (f'client_max_body_size {limit};', 'proxy_read_timeout 3600s;',
            'proxy_set_header Upgrade $http_upgrade;', 'proxy_set_header Connection $connection_upgrade;')):
        fail(name + ': incorrect AgentEnv upload limit or WebSocket headers')
    return values


for name in ('reused-values', 'false-features', 'ide-provider-off', 'ide-custom', 'local'):
    nginx = objects(load(name + '.yaml'), 'ConfigMap', 'nginx-config')[0]['data']['nginx.conf']
    if '$ide_upstream' in nginx or 'server_name *.ide.example.com' in nginx:
        fail(name + ': unexpected dedicated IDE host')
domain_docs = load('ide-domain.yaml')
check_ide(domain_docs, 'ide-domain', True, {'AGENTENV_CLOUD_IDE_DOMAIN': 'ide.example.com'})
nginx = objects(domain_docs, 'ConfigMap', 'nginx-config')[0]['data']['nginx.conf']
servers = nginx.split('server_name *.ide.example.com;')
if len(servers) != 3 or 'return 404;' not in servers[1] or 'access_log off;' not in servers[1]:
    fail('ide-domain: missing plaintext rejection')
if not all(directive in servers[2] for directive in (
        'access_log off;', 'proxy_pass $ide_upstream$request_uri;', 'proxy_set_header Authorization "";',
        'proxy_set_header Cookie "agentenv_ide_session=$cookie_agentenv_ide_session";',
        'proxy_set_header X-Forwarded-Proto $scheme;', 'proxy_set_header Upgrade $http_upgrade;',
        'proxy_read_timeout 3600s;', 'proxy_request_buffering off;')):
    fail('ide-domain: missing dedicated HTTPS proxy directives')

for name in ('reused-values', 'false-features', 'ide-provider-off'):
    check_ide(load(name + '.yaml'), name, False, {
        'AGENTENV_WORKSPACE_PVC_ENABLED': 'true',
        'AGENTENV_WORKSPACE_STORAGE_CLASS': 'global-sc' if name == 'ide-provider-off' else '',
    })
for kind in ('Service', 'Secret', 'NetworkPolicy'):
    if len(objects(local, kind, 'agentenv-assistant')) != 1:
        fail(f'local: missing assistant {kind}')
    if objects(load('false-features.yaml'), kind, 'agentenv-assistant'):
        fail(f'upgrade: would adopt externally managed assistant {kind}')
ide_defaults = check_ide(local, 'local', True, {
    'AGENTENV_WORKSPACE_DEFAULT_SIZE': '10Gi',
    'AGENTENV_CLOUD_IDE_DEFAULT_PROFILE': 'standard',
    'AGENTENV_CLOUD_IDE_IDLE_TIMEOUT_MINUTES': '60',
    'AGENTENV_CLOUD_IDE_PERMISSION_RECHECK_SECONDS': '60',
    'AGENTENV_CLOUD_IDE_ALLOW_SAME_ORIGIN': 'true',
})
if not ide_defaults.get('IDE_VSCODE_IMAGE', '').startswith('docker-hub.gitee.work/gitee-test/agentenv-ide-vscode:'):
    fail('local: missing hub-qualified IDE image')
ide_custom = check_ide(load('ide-custom.yaml'), 'ide-custom', True, {
    'IDE_VSCODE_IMAGE': 'registry.example.com/tools/ide:test',
    'AGENTENV_WORKSPACE_PVC_ENABLED': 'false',
    'AGENTENV_WORKSPACE_STORAGE_CLASS': 'custom-sc',
    'AGENTENV_WORKSPACE_DEFAULT_SIZE': '20Gi',
    'AGENTENV_CLOUD_IDE_DEFAULT_PROFILE': 'light',
    'AGENTENV_CLOUD_IDE_IDLE_TIMEOUT_MINUTES': '30',
    'AGENTENV_CLOUD_IDE_PERMISSION_RECHECK_SECONDS': '15',
    'AGENTENV_CLOUD_IDE_ALLOW_SAME_ORIGIN': 'false',
    'AGENTENV_CLOUD_IDE_DOMAIN': 'ide.example.com',
}, limit='134217728')
if json.loads(ide_custom['AGENTENV_CLOUD_IDE_RESOURCE_PROFILES'])['light']['requests']['memory'] != '384Mi':
    fail('ide-custom: profile override was lost')

if any('AGENTENV_WORKSPACE_ARCHIVE_ENABLED' in values for values in (ide_defaults, ide_custom)):
    fail('task archive or IDE enabled workspace snapshots implicitly')
for name, enabled, prefix, versions, size, minutes in (
        ('workspace-defaults', True, 'workspaces/', '5', '5368709120', '120'),
        ('workspace-no-ide', False, 'history/', '3', '10737418240', '45')):
    docs = load(name + '.yaml')
    check_ide(docs, name, enabled, {
        'AGENTENV_WORKSPACE_ARCHIVE_ENABLED': 'true',
        'AGENTENV_WORKSPACE_ARCHIVE_PREFIX': prefix,
        'AGENTENV_WORKSPACE_ARCHIVE_MAX_REVISIONS': versions,
        'AGENTENV_WORKSPACE_ARCHIVE_MAX_BYTES': size,
        'AGENTENV_WORKSPACE_ARCHIVE_AI_POOL_HOLD_MINUTES': minutes,
        'S3_PREFIX': 'agentenv/',
        'ARTIFACT_MAX_BYTES': '67108864',
    }, limit='67108864')
    archive_env = container_env(deployment(docs)['spec']['template']['spec'])
    for key, field in (('AWS_ACCESS_KEY_ID', 'accessKey'), ('AWS_SECRET_ACCESS_KEY', 'secretKey')):
        if archive_env[key].get('valueFrom', {}).get('secretKeyRef') != {'name': 'archive', 'key': field}:
            fail(f'{name}: missing control-plane archive Secret reference for {key}')
    for doc in docs:
        spec = doc.get('spec', {}).get('template', {}).get('spec', {})
        for container in spec.get('initContainers', []) + spec.get('containers', []):
            if doc['metadata']['name'] == 'agentenv' and container['name'] == 'agentenv':
                continue
            for item in container.get('env', []):
                if item.get('valueFrom', {}).get('secretKeyRef', {}).get('name') == 'archive':
                    fail(name + ': another container references the archive Secret')

legacy = load('legacy.yaml')
if objects(legacy, 'ServiceAccount', 'agentenv-orchestrator') or objects(legacy, 'Role', 'agentenv-orchestrator'):
    fail('legacy: explicit AK/SK must not render the local identity')
check_kept_namespace(legacy, 'legacy')
dep = deployment(legacy)
if dep:
    spec = dep['spec']['template']['spec']
    env = container_env(spec)
    if spec.get('serviceAccountName') != 'agentenv':
        fail('legacy: backend must keep the agentenv ServiceAccount')
    if 'CUBE_SERVICE_ACCESS_KEY' not in env or 'CUBE_SERVICE_SECRET_KEY' not in env:
        fail('legacy: explicit AK/SK env references are missing')
    if any(v.get('name') == 'agentenv-orchestrator-token' for v in spec.get('volumes', [])):
        fail('legacy: explicit AK/SK must not mount the local token')
    if 'AGENTENV_LOCAL_NAMESPACE' in env:
        fail('legacy: explicit AK/SK must not enable local placement')

off = load('off.yaml')
if objects(off, 'ServiceAccount', 'agentenv-orchestrator') or objects(off, 'Role', 'agentenv-orchestrator'):
    fail('off: local.enabled=false must remove the local identity')
check_kept_namespace(off, 'off')
dep = deployment(off)
if dep:
    spec = dep['spec']['template']['spec']
    if spec.get('serviceAccountName') != 'agentenv':
        fail('off: backend must fall back to the token-less agentenv ServiceAccount')
    if any(v.get('name') == 'agentenv-orchestrator-token' for v in spec.get('volumes', [])):
        fail('off: local.enabled=false must not mount the local token')
    if 'AGENTENV_LOCAL_NAMESPACE' in container_env(spec):
        fail('off: local.enabled=false must not pass local placement')

disabled = load('disabled.yaml')
if objects(disabled, 'Deployment', 'agentenv') or objects(disabled, 'ServiceAccount', 'agentenv-orchestrator') or objects(disabled, 'Namespace', 'agentenv-workloads'):
    fail('disabled: component off must remove agentenv workloads and identity')

# Managed-identity + AI-pool opt-in: the default is off; the combined identity
# keeps the managed grants and adds the restricted local identity/pool. Every
# blocking condition must leave the old render in place, and an empty pool must
# not trigger the strict local-mode validation.
managed_default = load('managed-default.yaml')
managed_ai = load('managed-ai.yaml')
reviews = load('task-reviews.yaml')
for docs in (local, managed_ai, managed_default):
    if objects(docs, name='agentenv-task-review') or 'AGENTENV_TASK_REVIEW_NAMESPACES' in container_env(deployment(docs)['spec']['template']['spec']):
        fail('task review must not change default permissions')
expected = {'mesh-runtime': {'ServiceAccount', 'User'}, 'shared-only': {'User'}, 'project-b': {'ServiceAccount'}}
review_env = container_env(deployment(reviews)['spec']['template']['spec'])
if review_env.get('AGENTENV_TASK_REVIEW_NAMESPACES', {}).get('value') != ','.join(expected):
    fail('task review sources must survive IDE shutdown')
if len(objects(reviews, name='agentenv-task-review')) != 2 * len(expected):
    fail('expected one task review Role and RoleBinding per source')
for ns, kinds in expected.items():
    roles = objects(reviews, 'Role', 'agentenv-task-review', ns)
    bindings = objects(reviews, 'RoleBinding', 'agentenv-task-review', ns)
    if len(roles) != 1 or roles[0]['rules'] != [{'apiGroups': ['authorization.k8s.io'], 'resources': ['localsubjectaccessreviews'], 'verbs': ['create']}]:
        fail('task review Role must only allow source namespace reviews in ' + ns)
    if len(bindings) != 1 or {s['kind'] for s in bindings[0]['subjects']} != kinds or bindings[0]['roleRef']['name'] != 'agentenv-task-review':
        fail('unexpected task review binding in ' + ns)
check_no_local(managed_default, 'managed-default')
check_managed_identity_preserved(managed_default, 'managed-default')
check_local_mode(managed_ai, 'managed-ai', {}, managed_ai=True)
check_pool(managed_ai, 'managed-ai-pool', ['pool-a', 'pool-b'])
check_managed_identity_preserved(managed_ai, 'managed-ai')
for name in ('managed-ai-local-off', 'managed-ai-empty-pool', 'managed-ai-explicit'):
    check_no_local(load(name + '.yaml'), name)
ai_env = container_env(deployment(managed_ai)['spec']['template']['spec'])
if ai_env.get('AGENTENV_AI_SOURCE_NAMESPACES', {}).get('value') != 'mesh-runtime,project-b':
    fail('managed-ai: expected only the configured additional AI sources')
if objects(managed_ai, 'Role', namespace='project-b') or objects(managed_ai, 'RoleBinding', namespace='project-b'):
    fail('managed-ai: adding an AI source must not create RBAC grants')
if ai_env.get('KUBECUBE_MCP_URL', {}).get('value') != 'http://kubecube-mcp.kubecube-system.svc.cluster.local:8090/mcp':
    fail('managed-ai: expected internal supported resource MCP URL, got %r' % ai_env.get('KUBECUBE_MCP_URL', {}).get('value'))
for name in ('pool-a', 'pool-b'):
    if len(objects(managed_ai, 'NetworkPolicy', 'agentenv-ai-mcp', name)) != 1:
        fail('managed-ai: missing agentenv-ai-mcp NetworkPolicy in %s' % name)

packages = [f for f in os.listdir(workdir) if f.endswith('.tgz')]
if len(packages) != 1:
    fail('package: expected one packaged chart, found %d' % len(packages))
else:
    with tarfile.open(os.path.join(workdir, packages[0])) as archive:
        names = archive.getnames()
    if not any(name.endswith('templates/agentenv/local-workspace.yaml') for name in names):
        fail('package: packaged chart lacks local-workspace.yaml')
    with tarfile.open(os.path.join(workdir, packages[0])) as archive:
        member = archive.extractfile([n for n in archive.getnames() if n.endswith('templates/agentenv/local-workspace.yaml')][0])
        template = member.read().decode('utf-8')
    if 'refusing to adopt an unrelated namespace' not in template:
        fail('package: workspace adoption guard is missing from the packaged template')

if failures:
    for item in failures:
        print('FAIL: ' + item, file=sys.stderr)
    raise SystemExit(1)

print('agentenv local mode: local, managed AI-pool, legacy, off, disabled, upgrade and package renders passed')
PY

# Console and resource sessions use separate upstreams and credentials.
check_mcp_route() {
  if ! awk -v path="$2" -v upstream="$3" '
    $1 == "location" && $2 == "=" && $3 == path { routes++; inside = 1 }
    inside && $1 == "proxy_pass" && $2 == upstream ";" { matches++ }
    $1 == "}" { inside = 0 }
    END { exit !(routes == 1 && matches == 1) }
  ' "$1"; then
    echo "Expected one exact route for $2 to $3 in $1" >&2
    exit 1
  fi
}

# Two pool egress policies and a single corresponding ingress policy.
flags="global.componentsEnable.agentenv=true,global.componentsEnable.mcp=true,agentenv.local.enabled=true,agentenv.cubeServiceAccount.create=false"
render "$workdir/ai.yaml" --set "$flags"
check_mcp_route "$workdir/ai.yaml" /mcp/platform https://cube
check_mcp_route "$workdir/ai.yaml" /mcp http://kubecube-mcp
grep -q 'http://kubecube-mcp.kubecube-system.svc.cluster.local:8090/mcp' "$workdir/ai.yaml"
test "$(grep -c 'agentenv.kubecube.io/platform-mcp:' "$workdir/ai.yaml")" = 3
for override in global.componentsEnable.mcp=false agentenv.local.enabled=false agentenv.mcpURL=https://example.org/mcp global.componentsEnable.agentenv=false; do
  render "$workdir/ai-off.yaml" --set "$flags,$override"
  if [[ "$override" == global.componentsEnable.mcp=false ]]; then
    check_mcp_route "$workdir/ai-off.yaml" /mcp/platform https://cube
    if grep -Fq 'location = /mcp {' "$workdir/ai-off.yaml"; then
      echo "Unexpected resource MCP route with $override" >&2
      exit 1
    fi
  fi
  if grep -q 'agentenv.kubecube.io/platform-mcp:' "$workdir/ai-off.yaml"; then
    echo "Unexpected local MCP policy with $override" >&2
    exit 1
  fi
done
