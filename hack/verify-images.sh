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

# Fail when images.list disagrees with the image tags declared in values.yaml.
#
# Two files describe the same images and two different consumers read them: the
# chart deploys the tags from global.images, and the installer pre-pulls every
# line of images.list (kubecube-installer/install_k8s.sh). A tag bumped in one
# file and not the other leaves the pre-pull fetching an image the cluster never
# runs, which is the one failure an air-gapped install cannot absorb: the pull
# succeeds and the pod still cannot start.
#
# The check is one-directional by design. images.list also carries images that
# no values.yaml key describes - subchart and hotplug images, and older ingress
# controller tags kept for clusters on older releases - so requiring every line
# to be derivable would fail on the current, correct file. What is checked is
# the direction that breaks a deployment: nothing values.yaml declares may be
# absent from the list. A component that overrides its image with a full
# reference (frontend.image, cloudshell.image) is checked against that
# reference, because that is the image the chart deploys and the installer has
# to pre-pull; the global.images entry it supersedes is not pulled at all.
#
# Usage: hack/verify-images.sh [chart-dir]

set -euo pipefail

chart_dir="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
values="${chart_dir}/values.yaml"
list="${chart_dir}/images.list"

if [ ! -f "${values}" ]; then
  echo "verify-images: missing ${values}" >&2
  exit 2
fi
if [ ! -f "${list}" ]; then
  echo "verify-images: missing ${list}" >&2
  exit 2
fi

# read_scalar FILE BLOCK KEY - the value of "    KEY: value" inside "  BLOCK:"
read_scalar() {
  local file="$1" block="$2" key="$3" in_block=0 line
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "${line}" in
      "  ${block}:") in_block=1; continue ;;
    esac
    if [ "${in_block}" = 1 ]; then
      case "${line}" in
        "    ${key}:"*) printf '%s' "${line#*: }"; return 0 ;;
        "  "*) ;;
        *) return 1 ;;
      esac
    fi
  done < "${file}"
  return 1
}

# read_block_key FILE BLOCK KEY - the value of "  KEY: ..." inside a top-level "BLOCK:"
# A component with a full-reference image override (frontend.image, cloudshell.image)
# deploys that reference instead of global.hub + global.images, so the override is what
# images.list has to contain, not the unused global.images fallback.
read_block_key() {
  local file="$1" block="$2" key="$3" in_block=0 line
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "${line}" in
      "${block}:") in_block=1; continue ;;
    esac
    if [ "${in_block}" = 1 ]; then
      case "${line}" in
        "  ${key}:"*)
          local value="${line#*: }"
          value="${value%\"}"
          value="${value#\"}"
          printf '%s' "${value}"
          return 0
          ;;
        "  "*) ;;
        *) return 1 ;;
      esac
    fi
  done < "${file}"
  return 1
}

# image_entries FILE - every "key: value" line of the "  images:" block
image_entries() {
  local file="$1" in_block=0 line
  while IFS= read -r line; do
    line="${line%$'\r'}"
    case "${line}" in
      "  images:") in_block=1; continue ;;
    esac
    if [ "${in_block}" = 1 ]; then
      case "${line}" in
        "    "*) printf '%s\n' "${line#"    "}" ;;
        "  "*) ;;
        *) return 0 ;;
      esac
    fi
  done < "${file}"
}

registry="$(read_scalar "${values}" hub registry)"
project="$(read_scalar "${values}" hub project)"
if [ -z "${registry}" ] || [ -z "${project}" ]; then
  echo "verify-images: global.hub.registry and global.hub.project must both be set in ${values}" >&2
  exit 2
fi

listed=()
while IFS= read -r line; do
  line="${line%$'\r'}"
  case "${line}" in
    ""|\#*) ;;
    *) listed+=("${line}") ;;
  esac
done < "${list}"

status=0
resolved=()
build_targets=()
while IFS= read -r entry; do
  case "${entry}" in
    ""|\#*) continue ;;
  esac
  key="${entry%%:*}"
  value="${entry#*: }"
  # A full-reference override on the component supersedes global.hub/global.images.
  if [ "${key}" = agentenvIdeVscode ]; then
    override="$(read_block_key "${values}" agentenv ideVscodeImage || true)"
  else
    override="$(read_block_key "${values}" "${key}" image || true)"
  fi
  if [ -n "${override}" ]; then
    ref="${override}"
  elif [[ "${value}" == */* ]]; then
    ref="${value}"
  else
    ref="${registry}/${project}/${value}"
  fi
  resolved+=("${ref}")
  # The optional Work runtime and external monitoring hook image are pre-pulled
  # but are not part of the default Gitee build.
  case "${key}" in
    agentenvRuntimeWork|kubectlTools) ;;
    *) build_targets+=("${ref}") ;;
  esac

  found=0
  for candidate in "${listed[@]}"; do
    if [ "${candidate}" = "${ref}" ]; then
      found=1
      break
    fi
  done

  if [ "${found}" = 0 ]; then
    echo "MISSING  global.images.${key} resolves to ${ref}, which images.list does not contain" >&2
    status=1
  fi
done < <(image_entries "${values}")

if [ "${status}" != 0 ]; then
  echo "verify-images: images.list is out of date; the installer would pre-pull an image the chart does not deploy" >&2
  exit 1
fi

echo "verify-images: ${#resolved[@]} image(s) declared in global.images are present in images.list"

# The workspace manifest lists the build targets in column four. A packaged
# chart can still verify its own pre-pull list without the workspace docs.
manifest="${chart_dir}/../doc/mesh-image-build-manifest-zh_CN.md"
if [ -f "${manifest}" ]; then
  printf '%s\n' "${build_targets[@]}" | awk -F '|' '
    NR == FNR { images[$0] = 1; next }
    $2 ~ /^ *[0-9]+ *$/ {
      gsub(/[ `]/, "", $5)
      count++
      if (!($5 in images)) {
        print "UNEXPECTED  unknown or duplicate manifest target " $5 > "/dev/stderr"
        missing++
      }
      delete images[$5]
    }
    END {
      for (image in images) {
        print "MISSING  build target " image " is absent from the manifest" > "/dev/stderr"
        missing++
      }
      if (!count || missing) exit 1
      print "verify-images: " count " manifest targets match global.images"
    }
  ' - "${manifest}"
fi
