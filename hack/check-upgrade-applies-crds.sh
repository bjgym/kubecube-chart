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

# Fail when an upgrade cannot create the object types the release depends on.
#
# Helm applies a chart's `crds/` only on install and never again. A cluster that
# installed an earlier chart and then upgrades does not get a type a later chart
# added, and `helm upgrade` reports success while the objects that would use it
# never appear. The agent CRDs were exposed to exactly this: the plan required a
# pre-upgrade hook to apply them, the hook applied webhook configurations only,
# and its own comment said the CRDs were not handled.
#
# What this checks, against a rendered chart rather than the template source:
#
#   1. every CRD the chart bundles in `crds/` is carried by an upgrade hook,
#   2. that hook's identity may create and update custom resource definitions,
#   3. the hook carries nothing the chart does not bundle, so an upgrade cannot
#      create a type a fresh install would lack.
#
# It needs no cluster: `helm template --is-upgrade` renders the hook. PyYAML is
# used rather than line matching because the hook's payload is whole YAML
# documents embedded as text, and the indentation that makes them readable is
# exactly what a line matcher gets wrong.
#
# Usage: hack/check-upgrade-applies-crds.sh
#        CHART=../some-chart hack/check-upgrade-applies-crds.sh

set -euo pipefail

CHART="${CHART:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
RELEASE="${RELEASE:-kubecube}"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

if ! helm template "$RELEASE" "$CHART" --is-upgrade >"$workdir/upgrade.yaml" 2>"$workdir/err"; then
  printf 'FAIL: the chart does not render as an upgrade\n' >&2
  sed -e 's/^/       /' "$workdir/err" >&2
  exit 1
fi

CHART="$CHART" WORKDIR="$workdir" python3 - <<'PY'
import os
import sys

import yaml

chart = os.environ['CHART']
workdir = os.environ['WORKDIR']
failures = 0

# 1. What the chart ships for a fresh install.
bundled = {}
with open(os.path.join(chart, 'crds', 'crds.yaml')) as handle:
    for document in yaml.safe_load_all(handle):
        if not document or document.get('kind') != 'CustomResourceDefinition':
            continue
        name = document.get('metadata', {}).get('name')
        if name:
            bundled[name] = document

# 2. What the upgrade hook carries.
hook_crds = {}
hook_role = None
with open(os.path.join(workdir, 'upgrade.yaml')) as handle:
    for document in yaml.safe_load_all(handle):
        if not document:
            continue
        kind = document.get('kind')
        name = document.get('metadata', {}).get('name')

        if kind == 'ConfigMap' and name == 'upgrade-config':
            for key, value in (document.get('data') or {}).items():
                if not isinstance(value, str):
                    continue
                # A webhook payload carries the pre-install job's CA placeholder
                # (`caBundle: {{ ca_crt }}`) until the job's init container
                # substitutes it, so it is not YAML here. The check is about CRDs,
                # and a payload it cannot parse simply carries none.
                try:
                    embedded = list(yaml.safe_load_all(value))
                except yaml.YAMLError:
                    continue
                for item in embedded:
                    if item and item.get('kind') == 'CustomResourceDefinition':
                        crd_name = item.get('metadata', {}).get('name')
                        if crd_name:
                            hook_crds[crd_name] = key

        if kind == 'ClusterRole' and name == 'kubecube-pre-upgrade' or (
            kind == 'ClusterRole' and name and name.endswith('pre-upgrade')
        ):
            hook_role = document

# 3. Every bundled type has to be carried by the hook.
missing = sorted(set(bundled) - set(hook_crds))
if missing:
    print('FAIL: an upgrade does not carry these CRDs, so they exist only on a fresh install:', file=sys.stderr)
    for crd in missing:
        print(f'       {crd}', file=sys.stderr)
    failures += 1

# 4. The identity applying them has to be allowed to.
if hook_role is None:
    print('FAIL: the chart renders no ClusterRole for the upgrade hook', file=sys.stderr)
    failures += 1
else:
    rules = hook_role.get('rules') or []
    verbs = set()
    for rule in rules:
        resources = rule.get('resources') or []
        if 'customresourcedefinitions' in resources:
            verbs.update(rule.get('verbs') or [])
    if not verbs:
        print('FAIL: the upgrade hook may not write customresourcedefinitions', file=sys.stderr)
        failures += 1
    else:
        for verb in ('create', 'patch', 'update'):
            if verb not in verbs:
                print(f'FAIL: the upgrade hook may not {verb} customresourcedefinitions', file=sys.stderr)
                failures += 1

# 5. Nothing extra: a type created only at upgrade is one no install receives.
extra = sorted(set(hook_crds) - set(bundled))
if extra:
    print('FAIL: an upgrade applies CRDs the chart does not bundle:', file=sys.stderr)
    for crd in extra:
        print(f'       {crd} (in {hook_crds[crd]})', file=sys.stderr)
    failures += 1

if failures:
    print(f'{failures} upgrade-path problem(s)', file=sys.stderr)
    sys.exit(1)

print('every bundled CRD is carried by the upgrade hook, whose identity may write them')
PY
