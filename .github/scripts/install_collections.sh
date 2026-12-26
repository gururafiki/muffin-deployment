#!/usr/bin/env bash
# The Ansible collections ansible/requirements.yml pins, from galaxy.ansible.com, or at the same versions
# from their own repositories when that site does not answer.
#
# RETRY GALAXY FIRST. It answered 504 twice on 2026-09-04 and burned two whole deploy runs while it answered
# 200 from elsewhere in the same minute. THEN DO WITHOUT IT: on 2026-12-26 it was down for hours, and no
# deploy could start. The versions are the same ones, pinned in both files, which this compares first.
set -euo pipefail
cd "$(dirname "$0")/../.."

pinned() { grep -E '^\s*(- name|version):' "$1" | sed -E 's/.*(name|version):[[:space:]]*//; s/"//g; s#.*/##; s/\.git$//' | paste -d' ' - - | sort; }
missing="$(comm -23 <(pinned ansible/requirements.yml) <(pinned ansible/requirements-git.yml))"
if [ -n "$missing" ]; then
  echo "::error::ansible/requirements-git.yml lacks what requirements.yml pins: $missing"
  exit 1
fi
[ "${1:-}" = "--compare" ] && exit 0

for attempt in 1 2 3; do
  if ansible-galaxy collection install -r ansible/requirements.yml; then
    exit 0
  fi
  echo "::warning::ansible-galaxy attempt $attempt failed"
  sleep $((attempt * 10))
done
echo "::warning::galaxy.ansible.com does not answer: installing the same versions from GitHub"
ansible-galaxy collection install --no-deps -r ansible/requirements-git.yml
