#!/bin/bash
# Prints the version after the newest release: 1.4 follows 1.3. To start 2.0, change
# MARKETING_VERSION in project.yml.
set -euo pipefail

first=$(sed -nE 's/^ *MARKETING_VERSION: "([0-9]+\.[0-9]+)"$/\1/p' project.yml)
test -n "$first"
newest=$(gh api "repos/$GITHUB_REPOSITORY/releases?per_page=1" --jq '.[0].name // ""')
if [[ $newest =~ ^Version\ ([0-9]+)\.([0-9]+)$ && ${BASH_REMATCH[1]} = "${first%.*}" ]]; then
  echo "${BASH_REMATCH[1]}.$((BASH_REMATCH[2] + 1))"
else
  echo "$first"
fi
