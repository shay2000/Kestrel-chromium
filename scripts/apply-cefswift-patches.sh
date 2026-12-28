#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHECKOUT="${1:-$ROOT/.build/checkouts/CefSwift}"
PIN=b18cceef8afaf6686147e19a9239f31c2dd81541
test "$(git -C "$CHECKOUT" rev-parse HEAD)" = "$PIN" || {
  echo "error: CefSwift lifecycle patch requires the reviewed pinned revision $PIN" >&2
  exit 1
}
# The command mapper touches a lifecycle symbol table hunk. Remove this
# exact layer before checking the lifecycle base in a cached checkout.
SAVE_PAGE="$ROOT/patches/cefswift-save-page.patch"
if git -C "$CHECKOUT" apply --reverse --check "$SAVE_PAGE" 2>/dev/null; then
  git -C "$CHECKOUT" apply --reverse "$SAVE_PAGE"
fi
MEDIA="$ROOT/patches/cefswift-media-policy.patch"
if git -C "$CHECKOUT" apply --reverse --check "$MEDIA" 2>/dev/null; then
  git -C "$CHECKOUT" apply --reverse "$MEDIA"
fi
# The privacy callbacks overlap the lifecycle patch. Peel this exact layer
# before verifying the pinned base and reapply it last on cached checkouts.
INCOGNITO="$ROOT/patches/cefswift-incognito.patch"
if git -C "$CHECKOUT" apply --reverse --check "$INCOGNITO" 2>/dev/null; then
  git -C "$CHECKOUT" apply --reverse "$INCOGNITO"
fi
PATCH="$ROOT/patches/cefswift-browser-lifecycle.patch"
if git -C "$CHECKOUT" apply --reverse --check "$PATCH" 2>/dev/null; then
  echo "CefSwift lifecycle patch is already applied."
else
  git -C "$CHECKOUT" apply --check "$PATCH"
  git -C "$CHECKOUT" apply "$PATCH"
  echo "Applied CefSwift browser lifecycle patch at $PIN"
fi

PRINT_PATCH="$ROOT/patches/cefswift-print.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$PRINT_PATCH" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$PRINT_PATCH"
  git -C "$CHECKOUT" apply "$PRINT_PATCH"
fi

PRIVATE_PATCH="$ROOT/patches/cefswift-private-context.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$PRIVATE_PATCH" 2>/dev/null; then
  # Existing development checkouts may already contain the earlier method.
  # Only accept that exact change or the clean pinned source.
  if ! git -C "$CHECKOUT" apply --check "$PRIVATE_PATCH" 2>/dev/null; then
    git -C "$CHECKOUT" apply "$ROOT/patches/cefswift-private-upgrade.patch"
  else
    git -C "$CHECKOUT" apply "$PRIVATE_PATCH"
  fi
  git -C "$CHECKOUT" apply --reverse --check "$PRIVATE_PATCH"
fi

git -C "$CHECKOUT" apply --check "$INCOGNITO"
git -C "$CHECKOUT" apply "$INCOGNITO"

git -C "$CHECKOUT" apply --check "$MEDIA"
git -C "$CHECKOUT" apply "$MEDIA"

POWER="$ROOT/patches/cefswift-power.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$POWER" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$POWER"
  git -C "$CHECKOUT" apply "$POWER"
fi

COMMAND="$ROOT/patches/cefswift-extension-command.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$COMMAND" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$COMMAND"
  git -C "$CHECKOUT" apply "$COMMAND"
fi

PINS="$ROOT/patches/cefswift-extension-pins.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$PINS" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$PINS"
  git -C "$CHECKOUT" apply "$PINS"
fi

FIND="$ROOT/patches/cefswift-find.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$FIND" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$FIND"
  git -C "$CHECKOUT" apply "$FIND"
fi

POLICY="$ROOT/patches/cefswift-policy-domain.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$POLICY" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$POLICY"
  git -C "$CHECKOUT" apply "$POLICY"
fi

# Distribution and generated headers from CefSwift 71fcf772f5b949bca66a8ededf2cb41d0ae4e0da.
# No changes to API hashes or the Swift wrapper on this patch line.
ENGINE="$ROOT/patches/cefswift-engine.patch"
if ! git -C "$CHECKOUT" apply --reverse --check "$ENGINE" 2>/dev/null; then
  git -C "$CHECKOUT" apply --check "$ENGINE"
  git -C "$CHECKOUT" apply "$ENGINE"
fi

git -C "$CHECKOUT" apply "$SAVE_PAGE"
