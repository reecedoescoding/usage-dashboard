#!/bin/bash
# ~/.local/bin/tokscale-gist.sh — publish tokscale exports as secret gists so the
# hosted Hermes sandbox can pick them up on its next refresh.
#
#   Mac            -> tokscale-graph.json      (dated)  + tokscale.json (all-time)
#   Windows PC     -> tokscale-graph-pc.json   (pulled over ssh, if reachable)
set -uo pipefail
PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:/usr/bin:/bin"
export PATH
LOG="$HOME/.local/state/tokscale-gist.log"
mkdir -p "$(dirname "$LOG")"

PC_ALIASES=("pc-llm-home" "pc-llm-anywhere")   # LAN first, then tailnet
export_toks() { npx -y tokscale@latest "$@" --no-spinner; }

publish() {   # publish <local file>
  local f="$1"
  [ -s "$f" ] || { echo "skip (missing/empty): $f"; return; }
  if ! head -c 1 "$f" | grep -q '[{[]'; then echo "skip (not JSON): $f"; return; fi
  local gid
  gid=$(gh gist list --limit 100 2>/dev/null | awk -v n="$(basename "$f")" '$0 ~ n {print $1; exit}')
  if [ -n "${gid:-}" ] && gh gist edit "$gid" "$f" >/dev/null 2>&1; then
    echo "updated gist $(basename "$f") ($gid)"
  else
    gh gist create "$f" >/dev/null 2>&1 && echo "created gist $(basename "$f")"
  fi
}

{
  echo "=== $(date '+%Y-%m-%d %H:%M:%S') ==="

  # ---- this Mac ----
  export_toks graph --output "$HOME/tokscale-graph.json" || echo "mac graph export failed"
  export_toks --json > "$HOME/tokscale.json" 2>/dev/null || echo "mac all-time export failed"
  publish "$HOME/tokscale-graph.json"
  publish "$HOME/tokscale.json"

  # ---- Windows PC over ssh (Mac has the aliases; sandbox cannot reach it) ----
  pc_ok=""
  for alias in "${PC_ALIASES[@]}"; do
    if ssh -o BatchMode=yes -o ConnectTimeout=6 "$alias" "exit" >/dev/null 2>&1; then pc_ok="$alias"; break; fi
  done
  if [ -z "$pc_ok" ]; then
    echo "pc: not reachable over ssh (tried ${PC_ALIASES[*]})"
  else
    echo "pc: using $pc_ok"
    mkdir -p "$HOME/.cache"
    if ssh -o BatchMode=yes "$pc_ok" 'npx -y tokscale@latest graph --no-spinner' > "$HOME/.cache/tokscale-graph-pc.json" 2>"$HOME/.cache/tokscale-pc.err"; then
      if head -c 1 "$HOME/.cache/tokscale-graph-pc.json" | grep -q '{'; then
        mv "$HOME/.cache/tokscale-graph-pc.json" "$HOME/tokscale-graph-pc.json"
        publish "$HOME/tokscale-graph-pc.json"
      else
        echo "pc: export was not JSON — is Node installed on the PC?"
        tail -c 200 "$HOME/.cache/tokscale-pc.err"
      fi
    else
      echo "pc: tokscale run failed over ssh"
    fi
  fi
  echo "done"
} >> "$LOG" 2>&1
