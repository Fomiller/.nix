bucket="@bucket@"
profile="@profile@"

claude_dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
state_dir="${XDG_STATE_HOME:-$HOME/.local/state}/claude-memory-sync"
log="$state_dir/sync.log"

export AWS_REGION="${AWS_REGION:-us-east-1}"
if [[ -n "$profile" ]]; then
  export AWS_PROFILE="$profile"
fi

usage() {
  cat <<EOF
usage: claude-memory-sync <command> [dir]

  pull [dir]      download memory for dir (default: current dir)
  push [dir]      upload memory for dir, including deletes since the last sync
  pull-all        pull every known project dir
  push-all        push every known project dir that has memory
  where [dir]     print the local memory dir and the S3 path
  hook <pull|push|push-bg>
                  Claude Code hook entry point. Reads the hook JSON on stdin.
EOF
}

encode() {
  printf '%s' "$1" | sed 's/[^A-Za-z0-9]/-/g'
}

flatten() {
  printf '%s' "$1" | sed 's#/#--#g'
}

repo_slug() {
  local url
  url=$(git -C "$1" remote get-url origin 2>/dev/null) || return 1
  url="${url%.git}"
  url="${url%/}"
  url="${url//://}"
  printf '%s/%s' "$(basename "$(dirname "$url")")" "$(basename "$url")"
}

key_for() {
  local dir="$1" top slug sub
  if top=$(git -C "$dir" rev-parse --show-toplevel 2>/dev/null) && slug=$(repo_slug "$dir"); then
    sub="${dir#"$top"}"
    sub="${sub#/}"
    if [[ -z "$sub" ]]; then
      printf '%s' "$slug"
    else
      printf '%s--%s' "$slug" "$(flatten "$sub")"
    fi
  elif [[ "$dir" == "$HOME" ]]; then
    printf '_paths/home'
  elif [[ "$dir" == "$HOME"/* ]]; then
    printf '_paths/home--%s' "$(flatten "${dir#"$HOME"/}")"
  else
    printf '_paths/root--%s' "$(flatten "${dir#/}")"
  fi
}

local_dir_for() {
  printf '%s/projects/%s/memory' "$claude_dir" "$(encode "$1")"
}

remote_for() {
  printf 's3://%s/memory/%s/' "$bucket" "$(key_for "$1")"
}

state_file_for() {
  printf '%s/%s.files' "$state_dir" "$(encode "$1")"
}

list_local() {
  (cd "$1" && find . -type f | sed 's#^\./##' | LC_ALL=C sort)
}

with_lock() {
  local lock rc=0
  lock="$state_dir/$(encode "$1").lock"
  find "$lock" -maxdepth 0 -mmin +5 -exec rmdir {} \; 2>/dev/null || true
  if ! mkdir "$lock" 2>/dev/null; then
    echo "sync already running for $1, skipping"
    return 0
  fi
  "${@:2}" || rc=$?
  rmdir "$lock" 2>/dev/null || true
  return "$rc"
}

do_pull() {
  local dir="$1" local_dir remote
  local_dir=$(local_dir_for "$dir")
  remote=$(remote_for "$dir")
  mkdir -p "$local_dir"
  aws s3 sync --only-show-errors "$remote" "$local_dir/"
  list_local "$local_dir" >"$(state_file_for "$dir")"
}

do_push() {
  local dir="$1" local_dir remote state f
  local_dir=$(local_dir_for "$dir")
  remote=$(remote_for "$dir")
  state=$(state_file_for "$dir")
  [[ -d "$local_dir" ]] || return 0

  if [[ -f "$state" ]]; then
    LC_ALL=C comm -23 "$state" <(list_local "$local_dir") | while IFS= read -r f; do
      aws s3 rm --only-show-errors "$remote$f"
    done
  fi
  aws s3 sync --only-show-errors "$local_dir/" "$remote"
  list_local "$local_dir" >"$state"
}

known_dirs() {
  local d
  for d in "$HOME" "$HOME"/dev/*/* "$HOME"/dev/worktrees/*/*; do
    [[ -d "$d" ]] && printf '%s\n' "$d"
  done
}

resolve_dir() {
  local dir="${1:-$PWD}"
  (cd "$dir" && pwd -P)
}

main() {
  local cmd="${1:-}" dir
  if [[ -z "$bucket" ]]; then
    [[ "$cmd" == hook ]] && exit 0
    echo "claude-memory-sync is turned off on this machine" >&2
    exit 1
  fi
  mkdir -p "$state_dir"

  case "$cmd" in
    pull | push)
      dir=$(resolve_dir "${2:-}")
      with_lock "$dir" "do_$cmd" "$dir"
      ;;
    pull-all)
      while IFS= read -r dir; do
        echo "pull $dir -> $(key_for "$dir")"
        with_lock "$dir" do_pull "$dir"
      done < <(known_dirs)
      ;;
    push-all)
      while IFS= read -r dir; do
        [[ -d "$(local_dir_for "$dir")" ]] || continue
        echo "push $dir -> $(key_for "$dir")"
        with_lock "$dir" do_push "$dir"
      done < <(known_dirs)
      ;;
    where)
      dir=$(resolve_dir "${2:-}")
      printf 'local:  %s\nremote: %s\n' "$(local_dir_for "$dir")" "$(remote_for "$dir")"
      ;;
    hook)
      # Hooks must never fail or print to stdout: SessionStart stdout is
      # added to Claude's context.
      dir=$(jq -r '.cwd // empty' 2>/dev/null) || true
      dir=$(resolve_dir "${dir:-}" 2>/dev/null) || exit 0
      case "${2:-}" in
        pull | push)
          { echo "$(date -u +%FT%TZ) $2 $dir"; with_lock "$dir" "do_$2" "$dir"; } >>"$log" 2>&1 || true
          ;;
        push-bg)
          nohup "$0" push "$dir" >>"$log" 2>&1 </dev/null &
          ;;
      esac
      exit 0
      ;;
    *)
      usage
      [[ "$cmd" == -h || "$cmd" == --help ]] || exit 1
      ;;
  esac
}

main "$@"
