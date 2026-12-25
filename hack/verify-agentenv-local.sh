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

helm package "$CHART" -d "$workdir" >/dev/null

WORKDIR="$workdir" python3 - <<'PY'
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


def check_local_mode(docs, label, labels_expected):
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
        if 'CUBE_SERVICE_ACCESS_KEY' in env or 'CUBE_SERVICE_SECRET_KEY' in env:
            fail('%s: local mode must not also mount legacy AK/SK' % label)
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

print('agentenv local mode: local, legacy, off, disabled, upgrade and package renders passed')
PY
