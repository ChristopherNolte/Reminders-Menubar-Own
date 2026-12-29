#!/bin/bash
# Prints the version after the newest release: 1.4 follows 1.3. To start 2.0, change
# MARKETING_VERSION in project.yml.
set -euo pipefail

# The numbers started over after this build, which was 1.9. The app only compares build numbers,
# so it still updates from there.
last_old_build=144

first=$(sed -nE 's/^ *MARKETING_VERSION: "([0-9]+\.[0-9]+)"$/\1/p' project.yml)
test -n "$first"
newest=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=1" --jq '.[0] | "\(.tag_name) \(.name)"')
if [[ $newest =~ ^build-([0-9]+)\ Version\ ([0-9]+)\.([0-9]+)$ &&
  ${BASH_REMATCH[1]} -gt $last_old_build && ${BASH_REMATCH[2]} = "${first%.*}" ]]; then
  echo "${BASH_REMATCH[2]}.$((BASH_REMATCH[3] + 1))"
else
  echo "$first"
fi
