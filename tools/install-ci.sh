#!/usr/bin/env bash
set -euo pipefail
curl --retry 3 -fsSL https://cli.moonbitlang.com/install/unix.sh -o "$RUNNER_TEMP/install.sh"
bash "$RUNNER_TEMP/install.sh" latest
echo "$HOME/.moon/bin" >> "$GITHUB_PATH"
