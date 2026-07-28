#!/usr/bin/env bash
#
# One-time bootstrap: push this repository to GitHub.
#
# A GitHub Action cannot do this first push. Workflows only run once the code is
# already on GitHub, so the initial upload has to come from a machine that holds
# GitHub credentials — which is what this script uses (the `gh` CLI's auth). Run
# it once; after that the Auto-format workflow handles commits and pushes for
# changed formatting automatically.
#
# Prerequisites: gh (https://cli.github.com) authenticated as an account with
# access to the target org, and this being run from the repository root.
#
# Usage:
#   ./scripts/bootstrap-github.sh
set -euo pipefail

REPO="ripplestudioteam/gcp-infrastructure"
REMOTE_URL="https://github.com/${REPO}.git"

# Enforce the required commit identity at repository scope (not --global).
git config user.name "Ripple Studio"
git config user.email "ripple.studio.team@gmail.com"

if ! command -v gh >/dev/null 2>&1; then
  echo "error: the GitHub CLI (gh) is required. See https://cli.github.com" >&2
  exit 1
fi

# Create the remote repository if it does not already exist. Private by default;
# change to --public if that is intended.
if gh repo view "$REPO" >/dev/null 2>&1; then
  echo "Repository ${REPO} already exists; pushing to it."
  git remote get-url origin >/dev/null 2>&1 || git remote add origin "$REMOTE_URL"
  git push -u origin main
else
  echo "Creating ${REPO} and pushing."
  gh repo create "$REPO" --private --source=. --remote=origin --push
fi

echo
echo "Done. Author of HEAD (must read: Ripple Studio <ripple.studio.team@gmail.com>):"
git log -1 --format='%an <%ae>'
