#!/usr/bin/env bash
# Assembles the static website: the site/ sources and a changelog built from GitHub Releases.
#
# Usage: scripts/build-site.sh <output dir>
#
# Inside the repo the output dir must be under build/ and is emptied first. Outside the repo it must be missing or an
# empty directory and is never emptied. Anything else is refused before anything is created.
#
# Read from the environment:
#   GITHUB_REPOSITORY         owner/repo for the release data (default: gh repo view in this checkout).
#   GH_TOKEN                  Token for gh in CI; locally gh uses its own login.
#   SITE_REQUIRE_CHANGELOG=1  Fail when the releases cannot be fetched instead of publishing a stub changelog.
#   SITE_SOURCE_DIR           Site sources (default site/); lets tests point the script at a fixture.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd -P)"
BUILD_DIR_NAME="build"

SITE_SOURCE_DIR="${SITE_SOURCE_DIR:-$REPO_ROOT/site}"
SITE_REQUIRE_CHANGELOG="${SITE_REQUIRE_CHANGELOG:-0}"
# Used for the stub's link when neither GITHUB_REPOSITORY nor gh can name the repo; matches release.sh.
FALLBACK_GITHUB_REPO="semiherdogan/piboard"
CHANGELOG_DIR="changelog"
CHANGELOG_TEMPLATE="$CHANGELOG_DIR/template.html"
CHANGELOG_PAGE="$CHANGELOG_DIR/index.html"
RELEASES_MARKER="<!-- RELEASES -->"
RELEASES_ACCEPT_HEADER="Accept: application/vnd.github.html+json"
PRERELEASE_LABEL="beta"
EMPTY_RELEASE_BODY="<p>No release notes.</p>"
# Owned by the release pipeline on gh-pages; the site must never ship files with these names.
PROTECTED_NAMES=(appcast.xml .nojekyll)

usage() {
    awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "${BASH_SOURCE[0]}"
}

fail() {
    echo "error: $*" >&2
    exit 1
}

warn() {
    echo "warning: $*" >&2
}

case "${1:-}" in
    -h|--help) usage; exit 0 ;;
esac
[[ $# -eq 1 && -n "$1" ]] || { usage >&2; fail "expected exactly one argument: the output dir"; }

[[ -d "$SITE_SOURCE_DIR" ]] || fail "site sources not found at $SITE_SOURCE_DIR"
SITE_SOURCE_DIR="$(cd "$SITE_SOURCE_DIR" && pwd -P)"
[[ -f "$SITE_SOURCE_DIR/$CHANGELOG_TEMPLATE" ]] || fail "changelog template not found at $SITE_SOURCE_DIR/$CHANGELOG_TEMPLATE"

# Physical absolute path of a possibly missing path, resolved through its deepest existing ancestor; creates nothing.
resolve_path() {
    local path="$1" suffix=""
    [[ "$path" == /* ]] || path="$PWD/$path"
    [[ ! -e "$path" || -d "$path" ]] || fail "refusing $1: it exists and is not a directory"
    while [[ ! -e "$path" ]]; do
        suffix="/$(basename "$path")$suffix"
        path="$(dirname "$path")"
    done
    case "$suffix/" in
        */../*) fail "refusing an output path with '..' below an existing folder: $1" ;;
    esac
    echo "$(cd "$path" && pwd -P)$suffix"
}

OUTPUT_DIR="$(resolve_path "$1")"
EMPTY_OUTPUT_DIR=0
case "$OUTPUT_DIR/" in
    "$REPO_ROOT/") fail "refusing to use the repo root as the output dir" ;;
    "$SITE_SOURCE_DIR/"*) fail "refusing to use the site sources or a folder inside them as the output dir" ;;
esac
# An ancestor of the repo (for example / or the home folder) must never be emptied.
case "$REPO_ROOT/" in
    "$OUTPUT_DIR/"*) fail "refusing to empty $OUTPUT_DIR, which contains the repo" ;;
esac
case "$OUTPUT_DIR/" in
    "$REPO_ROOT/$BUILD_DIR_NAME/"?*) EMPTY_OUTPUT_DIR=1 ;;
    "$REPO_ROOT/"*) fail "refusing $OUTPUT_DIR: inside the repo only a folder under $REPO_ROOT/$BUILD_DIR_NAME/ is allowed" ;;
    *)
        # Outside the repo nothing is ever emptied, so the folder must be new or already empty.
        if [[ -e "$OUTPUT_DIR" ]]; then
            [[ -d "$OUTPUT_DIR" ]] || fail "refusing $OUTPUT_DIR: it exists and is not a directory"
            [[ -z "$(find "$OUTPUT_DIR" -mindepth 1 -print -quit)" ]] || fail "refusing $OUTPUT_DIR: it is outside the repo and not empty"
        fi
        ;;
esac
mkdir -p "$OUTPUT_DIR"
# Paths above are resolved against the caller's directory; the rest is relative to the repo.
cd "$REPO_ROOT"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if [[ "$EMPTY_OUTPUT_DIR" -eq 1 ]]; then
    find "$OUTPUT_DIR" -mindepth 1 -delete
fi

echo "==> Copying site sources from $SITE_SOURCE_DIR"
rsync -a --exclude "/$CHANGELOG_TEMPLATE" "$SITE_SOURCE_DIR/" "$OUTPUT_DIR/"

echo "==> Generating $CHANGELOG_PAGE"
TEMPLATE_PATH="$SITE_SOURCE_DIR/$CHANGELOG_TEMPLATE"
MARKER_COUNT="$(awk -v marker="$RELEASES_MARKER" 'index($0, marker) { count++ } END { print count + 0 }' "$TEMPLATE_PATH")"
MARKER_LINE="$(awk -v marker="$RELEASES_MARKER" '{ line = $0; gsub(/^[ \t]+|[ \t\r]+$/, "", line) } line == marker { print NR; exit }' "$TEMPLATE_PATH")"
[[ "$MARKER_COUNT" -ge 1 ]] || fail "$TEMPLATE_PATH has no '$RELEASES_MARKER' line"
[[ "$MARKER_COUNT" -eq 1 ]] || fail "$TEMPLATE_PATH contains '$RELEASES_MARKER' $MARKER_COUNT times; expected once"
[[ -n "$MARKER_LINE" ]] || fail "'$RELEASES_MARKER' in $TEMPLATE_PATH must stand alone on its line"

GITHUB_REPO="${GITHUB_REPOSITORY:-}"
if [[ -z "$GITHUB_REPO" ]] && command -v gh >/dev/null 2>&1; then
    GITHUB_REPO="$(gh repo view --json nameWithOwner -q .nameWithOwner 2>/dev/null || true)"
fi

RELEASES_FRAGMENT="$TMP_DIR/releases.html"
fetch_releases() {
    command -v gh >/dev/null 2>&1 || { warn "gh is not installed"; return 1; }
    [[ -n "$GITHUB_REPO" ]] || { warn "could not determine the GitHub repo; set GITHUB_REPOSITORY"; return 1; }
    gh api --paginate -H "$RELEASES_ACCEPT_HEADER" "repos/$GITHUB_REPO/releases" > "$TMP_DIR/releases.json" || return 1
    # --paginate prints one JSON array per page.
    jq -r -s --arg prereleaseLabel "$PRERELEASE_LABEL" --arg emptyBody "$EMPTY_RELEASE_BODY" '
        add // []
        | map(select(.draft | not))
        | sort_by(.published_at) | reverse
        | .[]
        | (.tag_name | @html) as $tag
        | ((.published_at // "")[0:10]) as $date
        | "<article class=\"release\" id=\"\($tag)\">",
          "  <header class=\"release-header\">",
          "    <h2><a href=\"#\($tag)\">\($tag)</a></h2>",
          "    <time datetime=\"\($date)\">\($date)</time>",
          (if .prerelease then "    <span class=\"release-tag\">\($prereleaseLabel)</span>" else empty end),
          "  </header>",
          "  <div class=\"release-body\">\(if (.body_html // "") == "" then $emptyBody else .body_html end)</div>",
          "</article>"
    ' "$TMP_DIR/releases.json" > "$RELEASES_FRAGMENT"
}

if fetch_releases; then
    echo "Listed $(grep -c '^<article ' "$RELEASES_FRAGMENT" || true) release(s) from $GITHUB_REPO"
elif [[ "$SITE_REQUIRE_CHANGELOG" == "1" ]]; then
    fail "fetching releases failed and SITE_REQUIRE_CHANGELOG=1"
else
    warn "fetching releases failed; the changelog links to GitHub Releases instead"
    printf '<p class="release-unavailable">Release notes are not available in this build. See <a href="https://github.com/%s/releases">GitHub Releases</a>.</p>\n' \
        "${GITHUB_REPO:-$FALLBACK_GITHUB_REPO}" > "$RELEASES_FRAGMENT"
fi

# Split at the marker line instead of substituting, so the release HTML is copied byte for byte.
mkdir -p "$OUTPUT_DIR/$CHANGELOG_DIR"
{
    head -n "$((MARKER_LINE - 1))" "$TEMPLATE_PATH"
    cat "$RELEASES_FRAGMENT"
    tail -n "+$((MARKER_LINE + 1))" "$TEMPLATE_PATH"
} > "$OUTPUT_DIR/$CHANGELOG_PAGE"

for PROTECTED_NAME in "${PROTECTED_NAMES[@]}"; do
    FOUND="$(find "$OUTPUT_DIR" -name "$PROTECTED_NAME" -print -quit)"
    [[ -z "$FOUND" ]] || fail "$FOUND must not be part of the site; $PROTECTED_NAME belongs to the release pipeline on gh-pages"
done

echo "==> Site ready in $OUTPUT_DIR"
