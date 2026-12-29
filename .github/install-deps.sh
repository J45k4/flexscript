#!/usr/bin/env bash
# Install only the packages needed by this Ubuntu runner.
set -euo pipefail

# The Azure mirror can stall on large font packages. Keep Ubuntu's signed
# repositories and use the main archive on runners with mirrorlist sources.
if [[ -f /etc/apt/apt-mirrors.txt ]]; then
    echo 'https://archive.ubuntu.com/ubuntu/' | sudo tee /etc/apt/apt-mirrors.txt >/dev/null
fi
sudo apt-get update
sudo apt-get install --yes "$@"

# Only the bootstrap and isolated HTTPS tests need user namespaces. Allow
# bubblewrap on these disposable runners without changing a global sysctl.
if [[ " $* " == *" bubblewrap "* && -f /sys/module/apparmor/parameters/enabled ]] &&
    grep -q Y /sys/module/apparmor/parameters/enabled; then
    for profile in /etc/apparmor.d/bwrap /etc/apparmor.d/bwrap-userns-restrict; do
        if [[ -f "$profile" ]]; then
            sudo apparmor_parser --remove "$profile"
        fi
    done
    sudo tee /etc/apparmor.d/flexscript-bwrap >/dev/null <<'PROFILE'
abi <abi/4.0>,
include <tunables/global>
profile flexscript-bwrap /usr/bin/bwrap flags=(unconfined) {
  userns,
}
PROFILE
    sudo apparmor_parser --replace /etc/apparmor.d/flexscript-bwrap
fi
