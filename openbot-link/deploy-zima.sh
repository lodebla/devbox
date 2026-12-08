#!/bin/sh
# Run on ZimaOS via an explicitly approved zima-host request.
set -eu
umask 077

worker=1970
persist=$(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/persist"}}{{.Source}}{{end}}{{end}}' omp-devbox)
data=$(docker inspect --format '{{range .Mounts}}{{if eq .Destination "/data"}}{{.Source}}{{end}}{{end}}' openbot)
compose=$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project.config_files"}}' openbot)
project=$(docker inspect --format '{{index .Config.Labels "com.docker.compose.project"}}' openbot)
service=$(docker inspect --format '{{index .Config.Labels "com.docker.compose.service"}}' openbot)
case "$data" in /media/HDD-Storage1/*) ;; *) echo 'OpenBot /data is not on the expected HDD' >&2; exit 1;; esac
case "$compose" in /var/lib/casaos/apps/*/docker-compose.yml) ;; *) echo 'OpenBot is not using its registered CasaOS Compose file' >&2; exit 1;; esac
mountpoint -q /media/HDD-Storage1
[ -n "$persist" ] && [ -n "$project" ] && [ -n "$service" ] && [ -f "$compose" ]
state="$persist/openbot-link"
config="$data/.config/devbox-link"
[ -d "$state/transport" ] && [ -f "$state/known_hosts" ]

if [ "${1:-}" != --guard-only ]; then
  install -d -o 1000 -g 1000 -m 0700 "$config"
  tmpdir=$(mktemp -d)
  trap 'rm -rf "$tmpdir"' EXIT
  docker cp omp-devbox:/usr/local/bin/openbot-link "$tmpdir/openbot-link"
  cp "$state/start-openbot" "$state/known_hosts" "$tmpdir/"
  (cd "$tmpdir"; printf '%s  openbot-link\n%s  start-openbot\n%s  known_hosts\n' "$1" "$2" "$3" | sha256sum -c)
  install -o 1000 -g 1000 -m 0700 "$tmpdir/openbot-link" "$tmpdir/start-openbot" "$config/"
  install -o 1000 -g 1000 -m 0600 "$tmpdir/known_hosts" "$config/"

  docker exec --user 1000:1000 openbot sh -ec '
    umask 077
    key=/data/.config/devbox-link/id_ed25519
    command -v ssh >/dev/null
    command -v socat >/dev/null
    if [ ! -f "$key" ]; then ssh-keygen -q -t ed25519 -N "" -f "$key"; fi
    ssh-keygen -y -f "$key"
  ' | docker exec -i --user dev omp-devbox sh -ec 'umask 077; cat > /persist/openbot-link/openbot.pub'
  docker exec omp-devbox ssh-keygen -l -f /persist/openbot-link/openbot.pub >/dev/null

  rendered="$tmpdir/docker-compose.yml"
  docker exec -i omp-devbox python3 -c '
import sys
import yaml
cfg = yaml.safe_load(sys.stdin)
app = cfg["services"][sys.argv[1]]
entry = ["/usr/bin/tini", "-g", "--", "/data/.config/devbox-link/start-openbot"]
if app.get("entrypoint") not in (None, entry):
    raise SystemExit("Unexpected OpenBot entrypoint")
app["entrypoint"] = entry
mount = {"type": "bind", "source": sys.argv[2], "target": "/run/devbox-link", "bind": {"create_host_path": False}}
volumes = app.setdefault("volumes", [])
existing = [item for item in volumes if isinstance(item, dict) and item.get("target") == mount["target"]]
if not existing:
    volumes.append(mount)
elif existing != [mount]:
    raise SystemExit("Unexpected existing Devbox transport mount")
yaml.safe_dump(cfg, sys.stdout, sort_keys=False, allow_unicode=True)
' "$service" "$state/transport" < "$compose" > "$rendered"
  docker compose -p "$project" --project-directory "$(dirname "$compose")" -f "$rendered" config --quiet
  changed=no
  if ! cmp -s "$compose" "$rendered"; then
    [ -f "$compose.before-devbox-link" ] || cp -p "$compose" "$compose.before-devbox-link"
    cp "$rendered" "$compose.devbox-link-new"
    mv "$compose.devbox-link-new" "$compose"
    changed=yes
  fi
  if ! docker compose -p "$project" -f "$compose" up -d --no-deps "$service"; then
    if [ "$changed" = yes ]; then
      cp -p "$compose.before-devbox-link" "$compose"
      docker compose -p "$project" -f "$compose" up -d --no-deps "$service"
    fi
    echo 'OpenBot Compose deployment failed' >&2
    exit 1
  fi
fi

# ZimaOS need not ship nsenter or iptables. This helper joins only Devbox's
# network namespace; it has no host or Devbox data mounts.
guard_image=local/openbot-devbox-guard:1
if ! docker image inspect "$guard_image" >/dev/null 2>&1; then
  (
    DOCKER_CONFIG=$(mktemp -d)
    export DOCKER_CONFIG
    trap 'rm -rf "$DOCKER_CONFIG"' EXIT
    docker build --tag "$guard_image" - <<'DOCKERFILE'
FROM debian:bookworm-slim
RUN apt-get update && apt-get install --yes --no-install-recommends iptables \
    && rm -rf /var/lib/apt/lists/*
DOCKERFILE
  )
fi
namespace=$(docker exec omp-devbox readlink /proc/self/ns/net)
docker run --rm --pull never --user 0 --network container:omp-devbox \
  --cap-drop ALL --cap-add NET_ADMIN --security-opt no-new-privileges:true \
  --read-only --tmpfs /run:rw,nosuid,nodev,noexec --entrypoint /bin/sh "$guard_image" -ec '
    [ "$(readlink /proc/self/ns/net)" = "$1" ]
    worker=$2
    guard() {
      fw=$1
      # Established SSH replies are unaffected.
      set -- OUTPUT -o lo -m owner --uid-owner "$worker" -m conntrack --ctstate NEW -j REJECT
      "$fw" -w -C "$@" || "$fw" -w -I "$@"
    }
    guard iptables
    if [ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6)" != 1 ]; then
      guard ip6tables
    fi
  ' sh "$namespace" "$worker"
[ "$(docker exec omp-devbox readlink /proc/self/ns/net)" = "$namespace" ]
printf 'Devbox loopback rules installed in %s.\n' "$namespace"
if docker exec --user "$worker" omp-devbox curl --silent --fail --max-time 3 http://127.0.0.1:9222/json/version >/dev/null; then
  echo 'Devbox browser was unexpectedly reachable as the OMP worker' >&2
  exit 1
fi
docker exec omp-devbox sh -ec 'printf "%s\n" "$1" > /run/openbot-network-guard; exec /usr/local/bin/enable-openbot-link' sh "$namespace"
printf 'Devbox SSH and its loopback guard enabled.\n'
