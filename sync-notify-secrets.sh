#!/usr/bin/env bash
# Push the DEFAULT alert settings (SMTP / Slack) into caller repos' Actions secrets.
#
# Why: a reusable workflow only sees the caller repo's own secrets, and a personal GitHub account
# has no shared secrets, so a "central default" has to be copied into each repo. Keep the values
# in ONE local file and run this script; a repo that already has its own value for a name is
# left alone (that is the per-repo override). Use --force to overwrite (e.g. to rotate).
#
# Usage:  ./sync-notify-secrets.sh [--force] [--dry-run] [owner/repo ...]
#   No repos given -> read them from ~/.majidev-security/repos.txt (one owner/repo per line).
#   Defaults file  -> ~/.majidev-security/notify.env (KEY=VALUE lines, chmod 600), never in a repo:
#       SMTP_SERVER=smtp.example.com
#       SMTP_PORT=465
#       ALERT_RECIPIENTS=a@example.com,b@example.com
#       SMTP_USERNAME=...        (optional)
#       SMTP_PASSWORD=...        (optional)
#       SLACK_WEBHOOK_URL=...    (optional)
# Needs `gh` logged in as the account that owns the repos.
set -euo pipefail

CONF_DIR="${MAJIDEV_SECURITY_DIR:-$HOME/.majidev-security}"
ENV_FILE="$CONF_DIR/notify.env"
REPOS_FILE="$CONF_DIR/repos.txt"
NAMES=(SMTP_SERVER SMTP_PORT ALERT_RECIPIENTS SMTP_USERNAME SMTP_PASSWORD SLACK_WEBHOOK_URL)

force=0; dry=0; repos=()
for a in "$@"; do
  case "$a" in
    --force) force=1 ;;
    --dry-run) dry=1 ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    */*) repos+=("$a") ;;
    *) echo "unknown argument: $a" >&2; exit 2 ;;
  esac
done

[[ -f "$ENV_FILE" ]] || { echo "missing $ENV_FILE (see header of this script)" >&2; exit 1; }
[[ "$(stat -c %a "$ENV_FILE")" == "600" ]] || { echo "chmod 600 $ENV_FILE first" >&2; exit 1; }
if [[ ${#repos[@]} -eq 0 ]]; then
  [[ -f "$REPOS_FILE" ]] || { echo "no repos given and $REPOS_FILE is missing" >&2; exit 1; }
  mapfile -t repos < <(grep -v -E '^\s*(#|$)' "$REPOS_FILE")
fi

# Parse KEY=VALUE without sourcing the file (values are never executed).
declare -A val
while IFS= read -r line || [[ -n "$line" ]]; do
  [[ "$line" =~ ^[[:space:]]*(#|$) ]] && continue
  k="${line%%=*}"; v="${line#*=}"
  val["$k"]="$v"
done < "$ENV_FILE"

for repo in "${repos[@]}"; do
  echo "== $repo"
  existing="$(gh secret list -R "$repo" --json name -q '.[].name')" || { echo "  cannot list secrets, skipping" >&2; continue; }
  for n in "${NAMES[@]}"; do
    [[ -n "${val[$n]:-}" ]] || continue
    if grep -qx "$n" <<<"$existing" && [[ $force -eq 0 ]]; then
      echo "  $n: repo has its own, kept"; continue
    fi
    if [[ $dry -eq 1 ]]; then echo "  $n: would set"; continue; fi
    printf %s "${val[$n]}" | gh secret set "$n" -R "$repo" >/dev/null && echo "  $n: set"
  done
done
