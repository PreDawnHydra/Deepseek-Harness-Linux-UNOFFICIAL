#!/usr/bin/env bash
# Re-anchor patches/*.patch on the upstream checkout in ./upstream with a three-way merge against the
# release they were made for (UPSTREAM_TAG in upstream.env). This absorbs upstream edits next to a
# patch's lines (moved code, changed context); an edit to the same lines a patch changes is a real
# conflict and still needs a person.
#   ./scripts/fetch-upstream.sh <new-tag> && ./scripts/rebase-patches.sh
# On success every patch is rewritten in place. On a conflict nothing is rewritten, the failing patch
# and files are printed, and the exit status is 1.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPSTREAM="$ROOT/upstream"
# shellcheck source=../upstream.env
source "$ROOT/upstream.env"
[[ -d "$UPSTREAM/.git" ]] || { echo "error: run scripts/fetch-upstream.sh <new-tag> first" >&2; exit 1; }
mapfile -t PATCHES < <(ls "$ROOT"/patches/*.patch | sort)

# The patches' index lines name blobs of the old release; a three-way merge needs those blobs.
for i in 1 2 3; do
  git -C "$UPSTREAM" fetch -q --depth 1 "$UPSTREAM_REPO" "refs/tags/$UPSTREAM_TAG:refs/tags/$UPSTREAM_TAG" && break
  [[ $i == 3 ]] && { echo "error: could not fetch $UPSTREAM_TAG" >&2; exit 1; }
  sleep $((i * 20))
done

tmp="$(mktemp -d)"; trap 'git -C "$UPSTREAM" worktree remove --force "$tmp/wt" 2>/dev/null || true; rm -rf "$tmp"' EXIT
git -C "$UPSTREAM" worktree add -q --detach "$tmp/wt" HEAD
wt=(git -C "$tmp/wt" -c user.name=rebase -c user.email=rebase@localhost)
for p in "${PATCHES[@]}"; do
  name="$(basename "$p")"
  if ! "${wt[@]}" apply --3way --index "$p" > "$tmp/apply.log" 2>&1; then
    cat "$tmp/apply.log"
    echo "CONFLICT $name in: $("${wt[@]}" diff --name-only --diff-filter=U | tr '\n' ' ')" >&2
    exit 1
  fi
  "${wt[@]}" diff --cached > "$tmp/$name"
  "${wt[@]}" commit -q --no-verify -m "$name"
  echo "ok   $name"
done
for p in "${PATCHES[@]}"; do cp "$tmp/$(basename "$p")" "$p"; done
echo "rebased ${#PATCHES[@]} patches onto $(git -C "$UPSTREAM" describe --tags --exact-match 2>/dev/null || git -C "$UPSTREAM" rev-parse HEAD)"
