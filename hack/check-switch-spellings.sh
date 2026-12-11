#!/usr/bin/env bash

#Copyright 2021 KubeCube Authors
#
#Licensed under the Apache License, Version 2.0 (the "License");
#you may not use this file except in compliance with the License.
#You may obtain a copy of the License at
#
#    http://www.apache.org/licenses/LICENSE-2.0
#
#Unless required by applicable law or agreed to in writing, software
#distributed under the License is distributed on an "AS IS" BASIS,
#WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
#See the License for the specific language governing permissions and
#limitations under the License.

# Fail when one component switch means different things in different templates.
#
# `global.componentsEnable.<name>` reaches a template in several spellings: the
# values file's default, `--set` (a boolean and, with `--set-string` or an `=` in
# the values file, a string). Helm keeps them distinct, so a template that
# compares the value to "true" answers differently for each one. That is not a
# hypothetical: `--set global.componentsEnable.mcp=true` used to fail the render
# outright with "incompatible types for comparison", and `=enabled` turned the
# console's page on while the Deployment and the nginx location stayed absent -
# a page whose every click answered 404.
#
# The chart therefore asks the question one way, through `kubecube.valueEnabled`,
# which stringifies first. This script renders one switch in every spelling a
# template accepts and fails when the object sets disagree, or when a spelling
# does not render at all: "it errors" and "it renders nothing" are the same
# failure to an operator following the README.
#
# Usage: hack/check-switch-spellings.sh
#        CHART=../some-chart hack/check-switch-spellings.sh

set -euo pipefail

CHART="${CHART:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
RELEASE="${RELEASE:-kubecube}"
# The switches the console and the templates read. A component added later
# belongs in this list: the check is about the question, not about mcp.
SWITCHES="${SWITCHES:-kubecube warden audit webconsole cloudshell frontend netmgmt mcp agentenv}"

workdir="$(mktemp -d)"
trap 'rm -rf "$workdir"' EXIT

failures=0

# render writes one spelling's object set to a file. Its remaining arguments are
# the helm flags that spelling needs, already split into the words helm expects:
# a flag and its value are two arguments, not one string.
render() { # switch spelling [flags...]
  local switch="$1" spelling="$2"
  shift 2
  local out="$workdir/$switch.$spelling"

  if ! helm template "$RELEASE" "$CHART" "$@" >"$out.raw" 2>"$out.err"; then
    printf 'FAIL: %s=%s does not render\n' "$switch" "$spelling" >&2
    sed -e 's/^/       /' "$out.err" >&2
    failures=$((failures + 1))
    return 1
  fi

  # Document order follows the chart's file names, which every spelling shares,
  # so sorting by kind and name compares sets rather than text.
  grep -E '^  (name|kind):' "$out.raw" | paste - - | sed -e 's/[[:space:]]+/ /g' | sort >"$out"
}

for switch in $SWITCHES; do
  # The spellings: a boolean through --set (what a human types), a string
  # through --set-string, and "enabled" as a string, which the helper also
  # accepts.
  render "$switch" enabled --set-string "global.componentsEnable.${switch}=enabled" || continue
  render "$switch" boolean --set "global.componentsEnable.${switch}=true" || continue
  render "$switch" string --set-string "global.componentsEnable.${switch}=true" || continue

  for other in boolean string; do
    if ! diff -q "$workdir/$switch.enabled" "$workdir/$switch.$other" >/dev/null; then
      printf 'FAIL: %s=enabled and %s=%s render different objects\n' "$switch" "$switch" "$other" >&2
      diff -u "$workdir/$switch.enabled" "$workdir/$switch.$other" >&2 || true
      failures=$((failures + 1))
    fi
  done

  # Turning a switch off has to remove what it turned on, in every spelling an
  # operator might write, or editing the values file cannot be seen to work.
  for off in false disabled; do
    render "$switch" "off-$off" --set-string "global.componentsEnable.${switch}=${off}" || continue
    if diff -q "$workdir/$switch.off-$off" "$workdir/$switch.enabled" >/dev/null; then
      printf 'FAIL: %s=%s renders the same objects as %s=enabled\n' "$switch" "$off" "$switch" >&2
      failures=$((failures + 1))
    fi
  done
done

if [ "$failures" -ne 0 ]; then
  printf '%d switch spelling(s) disagree\n' "$failures" >&2
  exit 1
fi

printf 'every component switch renders one object set in every spelling\n'
