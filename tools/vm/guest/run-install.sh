#!/usr/bin/env bash
# caelestia4 VM guest (tools/vm/vm.sh), as the user, in a unit of its systemd manager: the repo's installer, its exit
# code in ~/.c4vm/result when it ends.
set -uo pipefail
cd "$(cat ~/.c4vm/workdir)" || { echo 1 >~/.c4vm/result; exit 1; }
if [[ -f ~/.c4vm/env ]]; then
  # C4_BRANCH and C4_REPO_URL for the installer's own clone (an empty one: its default)
  while IFS='=' read -r key value; do [[ -n $value ]] && export "$key=$value"; done <~/.c4vm/env
fi
bash ./install.sh --yes --no-login
rc=$?
echo "$rc" >~/.c4vm/result
exit "$rc"
