#!/usr/bin/env bash
set -Eeuo pipefail
cd "$(dirname "$0")/.."

fail() { echo "FAIL: $*" >&2; exit 1; }
pass() { echo "PASS: $*"; }

for f in Dockerfile package.json bun.lock config/sshd_config config/omp-server.yml config/omp-devbox-mcp.json config/fusion-harness/model-stack-trio.yaml bin/entrypoint bin/enable-fusion-harness bin/browser-service bin/browser-gui bin/omp-sync-import sync/sync-omp.sh sync/sync-omp.ps1 extensions/fusion-harness/fusion-harness.ts tests/test_fusion_harness.sh zimaos-compose.yml GUIDA-ZIMAOS.md docs/fusion-harness-omp.md; do
  [[ -f "$f" ]] || fail "missing $f"
done
pass "required files exist"

# node:24-bookworm already ships node:node as UID/GID 1000. The dev user must
# reuse/rename it instead of trying to create a second UID/GID 1000.
grep -q 'groupmod --new-name dev node' Dockerfile || fail "Dockerfile does not reuse the base node group"
grep -q 'usermod --login dev' Dockerfile || fail "Dockerfile does not reuse the base node user"
grep -Fq "usermod --password '*' dev" Dockerfile || fail "dev account is left locked for SSH public-key login"
! grep -q 'groupadd --gid 1000 dev' Dockerfile || fail "Dockerfile tries to recreate occupied GID 1000"
pass "base node UID/GID reuse and SSH account state"

for f in bin/entrypoint bin/enable-fusion-harness bin/browser-service bin/browser-gui bin/omp-sync-import bin/devbox-health bin/omp-session bin/omp-qr bin/omp-panel bin/omp-raw bin/omp-update bin/orca-update bin/meta-service sync/sync-omp.sh tests/test_fusion_harness.sh tests/test_static.sh; do
  bash -n "$f" || fail "bash syntax: $f"
done
pass "bash syntax"
grep -Fq '"yaml": "2.9.0"' package.json || fail "Fusion Harness test dependency is not pinned"

! grep -Eq '(^|["[:space:]])9222:9222' zimaos-compose.yml || fail "CDP 9222 must not be published"
! grep -Eq "published:[[:space:]]*['\"]?9222" zimaos-compose.yml || fail "CDP 9222 must not be published"
pass "CDP is not published"

grep -q 'enabled: false' config/omp-server.yml || fail "released OMP built-in browser must be disabled in server overlay"
grep -q -- '--browser-url=http://127.0.0.1:9222' config/omp-devbox-mcp.json || fail "Chrome DevTools MCP is not pointed at loopback CDP"
grep -q 'chrome-devtools-mcp' Dockerfile || fail "Chrome DevTools MCP is not installed"
grep -q 'omp-devbox-mcp.json /home/dev/.cursor/mcp.json' bin/entrypoint || fail "server MCP discovery shim missing"
pass "OMP shared-browser MCP wiring"

grep -q -- '--remote-debugging-address="$CDP_HOST"' bin/browser-service || fail "Chromium debugging address is not explicit"
grep -q 'CDP_HOST="127.0.0.1"' bin/browser-service || fail "Chromium CDP host is not loopback"
pass "loopback CDP invariant"

grep -q '^PermitRootLogin no' config/sshd_config || fail "root SSH login not disabled"
grep -q '^PasswordAuthentication no' config/sshd_config || fail "SSH password login not disabled"
grep -q '^AllowTcpForwarding yes' config/sshd_config || fail "SSH forwarding required for Hermes"
pass "SSH security/tunnel settings"

grep -q 'require_password' bin/browser-gui || fail "GUI password gate missing"
grep -q -- '-rfbauth "$PASSFILE"' bin/browser-gui || fail "x11vnc password auth missing"
pass "GUI password gate"

grep -q 'agent.db' sync/sync-omp.sh || fail "sync does not exclude agent.db"
grep -q 'node_modules' sync/sync-omp.sh || fail "sync does not exclude node_modules"
grep -q 'agent.db' sync/sync-omp.ps1 || fail "PowerShell sync does not exclude agent.db"
pass "sync exclusions"

grep -q 'bun install' sync/sync-omp.sh || fail "bash sync does not reinstall OMP plugins after import"
grep -q 'bun install' sync/sync-omp.ps1 || fail "PowerShell sync does not reinstall OMP plugins after import"
pass "sync reinstalls OMP plugins"

grep -q 'PI_CONFIG_FILES=/etc/devbox/omp-server.yml' Dockerfile || fail "server config overlay env missing"
pass "server overlay separation"

# OMP and Codex must remain writable/available to the non-root dev user.
grep -q 'NPM_CONFIG_PREFIX=/opt/npm-global' Dockerfile || fail "user-writable npm global prefix missing"
grep -q '@openai/codex' Dockerfile || fail "Codex CLI is not installed in the image"
grep -q 'chown -R dev:dev /opt/omp /opt/npm-global' Dockerfile || fail "OMP/Codex install roots are not handed to dev"
grep -q 'link_persist /home/dev/.codex /persist/codex' bin/entrypoint || fail "Codex auth/config is not persisted"
grep -Fq 'for tool_root in /opt/omp /opt/npm-global; do' bin/entrypoint || fail "runtime OMP ownership repair missing"
grep -q 'Verify OMP and Codex dev tooling' .github/workflows/build-image.yml || fail "CI does not smoke-test OMP/Codex dev tooling"
grep -q 'codex --version' .github/workflows/build-image.yml || fail "CI does not verify Codex CLI"
grep -q 'test -w /opt/omp/package.json' .github/workflows/build-image.yml || fail "CI does not verify OMP is writable by dev"
pass "OMP update permissions + persistent Codex CLI"

grep -q 'chown dev:dev /persist /persist/omp' bin/entrypoint || fail "persistent top-level dirs are not repaired each boot"
grep -q '^chmod 755 /persist$' bin/entrypoint || fail "/persist permissions are unsafe for sshd StrictModes"
pass "persistent directory ownership and SSH-safe permissions"

bash tests/test_sync_import.sh


# Neovim/Kickstart dev environment.
grep -Eq '(^|[[:space:]])vim([[:space:]\\]|$)' Dockerfile || fail "full vim package is not installed"
grep -q 'nvim-linux-' Dockerfile || fail "Neovim stable tarball installation missing"
grep -q 'tree-sitter-cli' Dockerfile || fail "tree-sitter CLI dependency missing"
grep -q '^ARG TREE_SITTER_CLI_VERSION=0.25.10' Dockerfile || fail "tree-sitter CLI must stay pinned to the Debian-compatible release"
grep -q 'tree-sitter-cli@${TREE_SITTER_CLI_VERSION}' Dockerfile || fail "Dockerfile does not use the pinned tree-sitter CLI version"
grep -q '^ARG TARGETARCH' Dockerfile || fail "Dockerfile does not declare the build architecture argument"
pass "tree-sitter CLI is pinned for Debian bookworm glibc"
grep -q 'fd-find' Dockerfile || fail "fd dependency missing"
grep -q 'nvim-lua/kickstart.nvim' Dockerfile || fail "Kickstart.nvim seed is not installed in image"
grep -q '/persist/nvim' bin/entrypoint || fail "persistent Neovim config directory missing"
grep -q '/persist/config/nvim' bin/entrypoint || fail "Neovim XDG config link missing"
grep -q '/opt/kickstart.nvim' bin/entrypoint || fail "Kickstart first-boot initialization missing"
pass "Neovim + persistent Kickstart wiring"
grep -q 'Verify Vim and Neovim Kickstart' .github/workflows/build-image.yml || fail "CI does not smoke-test Vim/Neovim"
grep -q 'nvim --version' .github/workflows/build-image.yml || fail "CI does not verify Neovim binary"
grep -q '/persist/config/nvim' .github/workflows/build-image.yml || fail "CI does not verify persistent Kickstart config"
pass "CI verifies Vim + Neovim/Kickstart"
grep -q 'Verify Fusion Harness OMP integration' .github/workflows/build-image.yml || fail "CI does not smoke-test Fusion Harness"
grep -q '/opt/omp/fusion-harness/fusion-harness.ts' .github/workflows/build-image.yml || fail "CI does not verify the image-owned Fusion Harness extension"
grep -q 'COPY extensions/fusion-harness /opt/omp/fusion-harness' Dockerfile || fail "Fusion Harness source is not copied into the image"
grep -q 'model-stack-trio.yaml /etc/devbox/fusion-harness/model-stack-trio.yaml' Dockerfile || fail "Fusion Harness stack seed is not copied into the image"
grep -q 'pi-commandcode-provider@' Dockerfile || fail "Command Code provider is not installed in the image"
grep -q 'yaml@' Dockerfile || fail "YAML runtime dependency is not installed in the image"
grep -q 'enable-fusion-harness' bin/entrypoint || fail "Fusion Harness is not enabled at container boot"
grep -q 'enable-fusion-harness' bin/omp-sync-import || fail "Fusion Harness is not restored after OMP sync"
pass "Fusion Harness image and persistence wiring"

bash tests/test_fusion_harness.sh

# tmux defaults for mobile/Termius use.
[[ -f config/tmux.conf ]] || fail "missing config/tmux.conf"
grep -Fq "set -g mouse on" config/tmux.conf || fail "tmux mouse mode is not enabled by default"
grep -Fq "set -as terminal-features ',xterm-256color:RGB'" config/tmux.conf || fail "tmux RGB capability override missing"
grep -q "config/tmux.conf /etc/devbox/tmux.conf" Dockerfile || fail "tmux default config is not copied into image"
grep -q "tmux_dir=/persist/config/tmux" bin/entrypoint || fail "tmux config is not persisted"
grep -q "/home/dev/.tmux.conf" bin/entrypoint || fail "tmux home config link missing"
pass "persistent tmux mouse + RGB defaults"

grep -q 'LANG=C.utf8' Dockerfile || fail "UTF-8 locale missing from image environment"
grep -q '^export LANG=C.utf8$' bin/entrypoint || fail "UTF-8 locale missing from login-shell profile"
grep -q '^export LC_ALL=C.utf8$' bin/entrypoint || fail "LC_ALL UTF-8 missing from login-shell profile"
pass "UTF-8 locale defaults"

grep -q 'Verify tmux mobile defaults' .github/workflows/build-image.yml || fail "CI does not smoke-test tmux defaults"
grep -q 'set -g mouse on' .github/workflows/build-image.yml || fail "CI does not verify tmux mouse mode"
pass "CI verifies tmux mobile defaults"

# SSH authorized_keys must be merge-safe across container restarts/recreates.
if grep -Fq 'printf '"'"'%s\n'"'"' "$DEVBOX_AUTHORIZED_KEYS" > /persist/ssh/authorized_keys' bin/entrypoint; then
  fail "DEVBOX_AUTHORIZED_KEYS overwrites persistent authorized_keys"
fi
grep -q 'grep -qxF "\$DEVBOX_AUTHORIZED_KEYS" /persist/ssh/authorized_keys' bin/entrypoint || fail "DEVBOX_AUTHORIZED_KEYS is not deduplicated before append"
grep -q 'printf .*DEVBOX_AUTHORIZED_KEYS.*>> /persist/ssh/authorized_keys' bin/entrypoint || fail "DEVBOX_AUTHORIZED_KEYS is not appended safely"
pass "authorized_keys merge-safe persistence"


# Phone control: Collab auto-share, panel, and launcher skill.
grep -q 'autoStart: control' config/omp-server.yml || fail "Collab auto-start is not enabled"
grep -q -- '- /etc/devbox/skills' config/omp-server.yml || fail "image skills directory is not registered"
[[ -f skills/devbox-sessions/SKILL.md ]] || fail "devbox-sessions skill missing"
grep -q 'COPY panel/ /opt/devbox-panel/' Dockerfile || fail "panel is not copied into the image"
grep -q "bash -lc 'omp-panel start'" bin/entrypoint || fail "panel is not started at boot"
grep -q 'target: 7690' zimaos-compose.yml || fail "panel port is not published for the Cloudflare tunnel"
bun build --target=bun panel/server.ts --outdir /tmp/devbox-panel-build >/dev/null || fail "panel server does not compile"
pass "phone panel + Collab wiring"
echo "All static tests passed."
