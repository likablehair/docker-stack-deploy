#!/bin/bash
# Content-addressed names for swarm configs.
#
#   stack-names.sh generate <stack> <output> [-c file ...]
#   stack-names.sh history  <stack>
#   stack-names.sh prune    <stack> <keep>
set -eo pipefail

LABEL_PREFIX="docker-stack-deploy"
LABEL_KEY="${LABEL_PREFIX}.key"
LABEL_HASH="${LABEL_PREFIX}.content-hash"
LABEL_GIT_SHA="${LABEL_PREFIX}.git-sha"
LABEL_RUN="${LABEL_PREFIX}.run"
NAMESPACE_LABEL="com.docker.stack.namespace"
HASH_LENGTH=10

usage() {
  sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'
  exit 1
}

existing_origin() {
  local name=$1
  docker config inspect \
    --format "{{index .Spec.Labels \"${LABEL_GIT_SHA}\"}}	{{index .Spec.Labels \"${LABEL_RUN}\"}}" \
    "${name}" 2>/dev/null || true
}

managed_entries() {
  local rendered=$1
  yq -r '
    .configs // {} | to_entries[]
    | select(.value.file != null and .value.name == null and .value.external != true)
    | [.key, .value.file] | @tsv
  ' "${rendered}"
}

add_entry() {
  local output=$1 rendered=$2 key=$3 file=$4 stack=$5
  local hash name git_sha run

  hash=$(sha256sum "${file}" | cut -d' ' -f1)
  name="${stack}_${key}-${hash:0:${HASH_LENGTH}}"

  IFS=$'\t' read -r git_sha run < <(existing_origin "${name}") || true
  [ -z "${git_sha}" ] && git_sha="${GITHUB_SHA:-unknown}"
  [ -z "${run}" ] && run="${GITHUB_RUN_NUMBER:-unknown}"

  # The override must repeat the full entry: docker stack config replaces
  # label maps instead of merging them and mangles a missing file path.
  # Values are already interpolated, so `$` is escaped to survive a second pass.
  KEY="${key}" NAME="${name}" RENDERED="${rendered}" \
    HASH="${hash}" GIT_SHA="${git_sha}" RUN="${run}" \
    LABEL_KEY="${LABEL_KEY}" LABEL_HASH="${LABEL_HASH}" \
    LABEL_GIT_SHA="${LABEL_GIT_SHA}" LABEL_RUN="${LABEL_RUN}" \
    yq -i '
      .configs[strenv(KEY)] = (load(strenv(RENDERED)) | .configs[strenv(KEY)])
      | .configs[strenv(KEY)].name = strenv(NAME)
      | .configs[strenv(KEY)].labels[strenv(LABEL_KEY)] = strenv(KEY)
      | .configs[strenv(KEY)].labels[strenv(LABEL_HASH)] = strenv(HASH)
      | .configs[strenv(KEY)].labels[strenv(LABEL_GIT_SHA)] = strenv(GIT_SHA)
      | .configs[strenv(KEY)].labels[strenv(LABEL_RUN)] = strenv(RUN)
      | (.configs[strenv(KEY)] | .. | select(tag == "!!str")) |= sub("\$", "$$$$")
    ' "${output}"

  echo "config ${key} -> ${name}" >&2
}

generate() {
  local stack=$1 output=$2
  shift 2
  local rendered
  rendered=$(mktemp)

  docker stack config "$@" > "${rendered}"
  # Every merged file must declare the same compose version as the stack files.
  yq 'pick(["version"])' "${rendered}" > "${output}"

  local key file
  while IFS=$'\t' read -r key file; do
    [ -z "${key}" ] && continue
    add_entry "${output}" "${rendered}" "${key}" "${file}" "${stack}"
  done < <(managed_entries "${rendered}")

  rm -f "${rendered}"
}

managed_ids() {
  local stack=$1
  docker config ls -q \
    --filter "label=${NAMESPACE_LABEL}=${stack}" \
    --filter "label=${LABEL_KEY}"
}

inspect_sorted() {
  local stack=$1
  local ids
  ids=$(managed_ids "${stack}")
  [ -z "${ids}" ] && return 0
  # shellcheck disable=SC2086
  docker config inspect --format "{{index .Spec.Labels \"${LABEL_KEY}\"}}	{{.CreatedAt.UnixNano}}	{{.CreatedAt.UTC.Format \"2006-01-02T15:04:05Z\"}}	{{.Spec.Name}}	{{index .Spec.Labels \"${LABEL_GIT_SHA}\"}}	{{index .Spec.Labels \"${LABEL_RUN}\"}}" ${ids} \
    | sort -t$'\t' -k1,1 -k2,2n
}

history() {
  local stack=$1
  echo "History of configs in stack ${stack} (oldest first):"
  inspect_sorted "${stack}" \
    | awk -F'\t' 'BEGIN { printf "%-24s %-20s %-48s %-12s %s\n", "KEY", "CREATED", "NAME", "GIT SHA", "RUN" }
        { printf "%-24s %-20s %-48s %-12s %s\n", $1, $3, $4, substr($5, 1, 12), $6 }'
}

prune() {
  local stack=$1 keep=$2
  local key name
  inspect_sorted "${stack}" \
    | sort -t$'\t' -k1,1 -k2,2nr \
    | awk -F'\t' -v keep="${keep}" '{ if (++seen[$1] > keep) print $1 "\t" $4 }' \
    | while IFS=$'\t' read -r key name; do
        if docker config rm "${name}" > /dev/null 2>&1; then
          echo "Pruned config ${name}"
        else
          echo "Kept config ${name} (still in use)"
        fi
      done
}

command=${1:-}
[ $# -gt 0 ] && shift
case "${command}" in
  generate) [ $# -ge 2 ] || usage; generate "$@" ;;
  history) [ $# -eq 1 ] || usage; history "$@" ;;
  prune) [ $# -eq 2 ] || usage; prune "$@" ;;
  *) usage ;;
esac
