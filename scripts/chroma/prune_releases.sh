#!/usr/bin/env bash
# Scrub old Spotify + Chroma releases down to the plain build.
#
#   prune_releases.sh
#
# Old releases stay (Wyatt keeps the plain IPAs), but in every release whose tag starts with "chroma-"
# every asset except Spotify-Chroma.ipa is deleted (Eevee, Watch and other variants), and lines that
# mention Eevee or Watch are removed from the release notes. YouMod (v*) and other releases are never
# touched. Needs GH_TOKEN with contents: write (the workflow's GITHUB_TOKEN).
set -euo pipefail

KEEP_ASSET="Spotify-Chroma.ipa"
REPO="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY not set}"

gh api "repos/$REPO/releases?per_page=100" -q '.[] | select(.tag_name | startswith("chroma-")) | .id' |
  while read -r rid; do
    gh api "repos/$REPO/releases/$rid" -q '.assets[] | "\(.id) \(.name)"' |
      while read -r aid name; do
        [ "$name" = "$KEEP_ASSET" ] && continue
        echo "Release $rid: deleting asset $name"
        gh api -X DELETE "repos/$REPO/releases/assets/$aid"
      done
    body=$(gh api "repos/$REPO/releases/$rid" -q '.body // ""')
    clean=$(printf '%s\n' "$body" | grep -viE 'eevee|watch' || true)
    if [ "$clean" != "$body" ]; then
      echo "Release $rid: removing Eevee/Watch lines from the notes"
      gh api -X PATCH "repos/$REPO/releases/$rid" -f body="$clean" >/dev/null
      name=$(gh api "repos/$REPO/releases/$rid" -q '.name')
      cleanname=$(printf '%s' "$name" | sed -E 's/ *[(+]?[^()]*[Ee]evee[^()]*[)]?//g')
      [ "$cleanname" != "$name" ] && gh api -X PATCH "repos/$REPO/releases/$rid" -f name="$cleanname" >/dev/null || true
    fi
  done
