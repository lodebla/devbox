#!/bin/sh
# Run only on ZimaOS through the approved watch request. No secrets go through watch.
set -eu
umask 077

paperless=big-bear-paperless-ngx
url=http://192.168.1.12:8000
state=/media/HDD-Storage1/AppData/paperless-openbot
image=ghcr.io/chrisguidry/paperless-mcp@sha256:c5f45583833466813f72be8722d6e9afabebb5e09e225f4dcfbe5366ab5fa70b
project=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project"}}' openbot)
service=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.service"}}' openbot)
compose=$(docker inspect -f '{{index .Config.Labels "com.docker.compose.project.config_files"}}' openbot)
case "$compose" in /var/lib/casaos/apps/*/docker-compose.yml) ;; *) exit 1;; esac
[ -n "$project" ] && [ -n "$service" ] && [ -f "$compose" ]
[ "$(docker inspect -f '{{.Config.Image}}' "$paperless")" = ghcr.io/paperless-ngx/paperless-ngx:2.20.6 ]
mountpoint -q /media/HDD-Storage1

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
if ! docker image inspect "$image" >/dev/null 2>&1; then
  mkdir "$work/docker"
  DOCKER_CONFIG="$work/docker" docker pull "$image"
fi

# Read-only connectivity probe from the exact namespace the connector will use.
docker run --rm --pull never --network container:openbot "$image" python -c '
import sys
from urllib.error import HTTPError
from urllib.request import urlopen
try:
    urlopen(sys.argv[1] + "/api/documents/?page_size=1", timeout=5)
except HTTPError as e:
    if e.code in (401, 403):
        sys.exit(0)
    raise
sys.exit("Paperless unexpectedly permits anonymous document access")
' "$url"

docker exec -i omp-devbox python3 -c '
import sys
import yaml
config = yaml.safe_load(sys.stdin)
service, url, token_file, access_file, image = sys.argv[1:]
services = config["services"]
if service not in services or service == "paperless-mcp":
    raise SystemExit("OpenBot service not found in its registered Compose")
connector = {
    "image": image,
    "network_mode": "service:" + service,
    "depends_on": {service: {"condition": "service_started", "restart": True}},
    "restart": "unless-stopped",
    "user": "65532:65532",
    "read_only": True,
    "cap_drop": ["ALL"],
    "security_opt": ["no-new-privileges:true"],
    "mem_limit": "192m",
    "pids_limit": 64,
    "tmpfs": ["/tmp:rw,nosuid,nodev,noexec,size=16m"],
    "environment": {"PAPERLESS_URL": url, "HOME": "/tmp", "DO_NOT_TRACK": "1"},
    "volumes": [{"type": "bind", "source": source, "target": target, "read_only": True,
                 "bind": {"create_host_path": False}}
                for source, target in [(token_file, "/run/paperless-token"),
                                       (access_file, "/run/paperless-mcp-access")]],
    "command": ["python", "-B", "-c", """
import hmac
import os
from pathlib import Path

import uvicorn
from starlette.responses import Response

os.environ["PAPERLESS_TOKEN"] = Path("/run/paperless-token").read_text().strip()
key = Path("/run/paperless-mcp-access").read_bytes().strip()
if len(key) != 64:
    raise SystemExit("Missing Paperless MCP access key")
authorization = b"Bearer " + key

from paperless_mcp.server import mcp

app = mcp.http_app(path="/mcp")

async def authenticated(scope, receive, send):
    if scope["type"] == "http":
        header = dict(scope["headers"]).get(b"authorization", b"")
        if not hmac.compare_digest(header, authorization):
            await Response(status_code=401)(scope, receive, send)
            return
    await app(scope, receive, send)

uvicorn.run(authenticated, host="127.0.0.1", port=9000, access_log=False)
"""],
}
previous = {
    **connector,
    "volumes": connector["volumes"][:1],
    "command": ["python", "-B", "-c", "import os; from pathlib import Path; "
                "os.environ[\"PAPERLESS_TOKEN\"] = Path(\"/run/paperless-token\").read_text().strip(); "
                "from paperless_mcp.server import mcp; "
                "mcp.run(transport=\"http\", host=\"127.0.0.1\", port=9000)"],
}
if "paperless-mcp" in services and services["paperless-mcp"] not in (connector, previous):
    raise SystemExit("Existing Paperless connector differs; refusing to overwrite it")
services["paperless-mcp"] = connector
yaml.safe_dump(config, sys.stdout, sort_keys=False, allow_unicode=True)
' "$service" "$url" "$state/token" "$state/mcp-access" "$image" < "$compose" > "$work/docker-compose.yml"
docker compose -p "$project" --project-directory "$(dirname "$compose")" -f "$work/docker-compose.yml" config --quiet

install -d -o 0 -g 0 -m 0700 "$state"
docker exec -i --user paperless "$paperless" python3 manage.py shell -c 'import sys; exec(sys.stdin.read())' > "$work/account" <<'PY'
from itertools import islice
from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group, Permission
from django.db import transaction
from django.db.models import Max
from rest_framework.authtoken.models import Token
from guardian.shortcuts import assign_perm
from documents.models import Document, Workflow, WorkflowAction, WorkflowTrigger
from documents.permissions import get_objects_for_user_owner_aware

name = 'openbot-paperless-ro'
workflow_name = 'OpenBot Paperless: sola lettura sui nuovi documenti'
view = {'view_document', 'view_note', 'view_tag', 'view_correspondent',
        'view_documenttype', 'view_storagepath', 'view_customfield'}
with transaction.atomic():
    User = get_user_model()
    user = User.objects.filter(username=name).first() or User.objects.create_user(username=name)
    group, _ = Group.objects.get_or_create(name=name)
    if (not user.is_active or user.is_superuser or user.is_staff or user.has_usable_password()
            or user.user_permissions.exists() or user.groups.exclude(pk=group.pk).exists()
            or User.objects.filter(groups=group).exclude(pk=user.pk).exists()
            or group.permissions.exclude(content_type__app_label='documents', codename__in=view).exists()):
        raise SystemExit('Existing Paperless account or group is not dedicated to reading')
    permissions = Permission.objects.filter(content_type__app_label='documents', codename__in=view)
    if set(permissions.values_list('codename', flat=True)) != view:
        raise SystemExit('Expected Paperless permissions not found')
    group.permissions.set(permissions)
    user.groups.add(group)
    workflow = Workflow.objects.filter(name=workflow_name).first()
    if workflow is None:
        highest = Workflow.objects.aggregate(highest=Max('order'))['highest'] or 0
        workflow = Workflow.objects.create(name=workflow_name, order=highest + 1)
        trigger = WorkflowTrigger.objects.create(type=WorkflowTrigger.WorkflowTriggerType.DOCUMENT_ADDED)
        action = WorkflowAction.objects.create(type=WorkflowAction.WorkflowActionType.ASSIGNMENT)
        action.assign_view_groups.add(group)
        workflow.triggers.add(trigger)
        workflow.actions.add(action)
    elif (not workflow.enabled or workflow.triggers.count() != 1 or workflow.actions.count() != 1
          or not workflow.triggers.filter(type=WorkflowTrigger.WorkflowTriggerType.DOCUMENT_ADDED).exists()
          or not workflow.actions.filter(type=WorkflowAction.WorkflowActionType.ASSIGNMENT,
                                         assign_view_groups=group).exists()):
        raise SystemExit('Existing Paperless workflow differs; refusing to overwrite it')
    # Guardian adds this group's view grant without touching the existing ACLs.
    hidden = get_objects_for_user_owner_aware(user, 'documents.view_document', Document)
    ids = Document.objects.exclude(pk__in=hidden.values('pk')).values_list('pk', flat=True).iterator()
    while batch := list(islice(ids, 500)):
        assign_perm('view_document', group, Document.objects.filter(pk__in=batch))
    total = Document.objects.count()
    visible = get_objects_for_user_owner_aware(user, 'documents.view_document', Document).count()
    if visible != total or user.get_all_permissions() != {'documents.' + perm for perm in view}:
        raise SystemExit('Paperless reader scope check failed')
    token, _ = Token.objects.get_or_create(user=user)
print('PAPERLESS_TOKEN=' + token.key)
print(f'PAPERLESS_COUNT={total}')
PY

# Never print the service account token, including on error.
awk '/^PAPERLESS_TOKEN=/ { key=substr($0,17); count++ } END {
    if (count!=1 || length(key)!=40 || key !~ /^[a-f0-9]+$/) exit 1; print key
}' "$work/account" > "$work/token"
expected=$(awk -F= '/^PAPERLESS_COUNT=[0-9]+$/ { print $2 }' "$work/account")
case "$expected" in ''|*[!0-9]*) exit 1;; esac
install -o 65532 -g 65532 -m 0400 "$work/token" "$state/token.new"
mv -f "$state/token.new" "$state/token"
if [ ! -f "$state/mcp-access" ]; then
  od -An -N32 -tx1 /dev/urandom | tr -d ' \n' > "$work/mcp-access"
  [ "$(wc -c < "$work/mcp-access")" -eq 64 ]
  install -o 65532 -g 65532 -m 0400 "$work/mcp-access" "$state/mcp-access"
fi

changed=no
if ! cmp -s "$compose" "$work/docker-compose.yml"; then
  [ -f "$compose.before-paperless-mcp" ] || cp -p "$compose" "$compose.before-paperless-mcp"
  cp -p "$compose" "$work/previous"
  cp -p "$compose" "$compose.paperless-mcp-new"
  cat "$work/docker-compose.yml" > "$compose.paperless-mcp-new"
  mv -f "$compose.paperless-mcp-new" "$compose"
  changed=yes
fi
if ! docker compose -p "$project" -f "$compose" up -d --no-deps paperless-mcp; then
  if [ "$changed" = yes ]; then
    cp -p "$work/previous" "$compose.paperless-mcp-new"
    mv -f "$compose.paperless-mcp-new" "$compose"
  fi
  exit 1
fi

connector=$(docker compose -p "$project" -f "$compose" ps -q paperless-mcp)
[ -n "$connector" ]
docker exec -i "$connector" python - "$expected" <<'PY'
import asyncio
import sys
from pathlib import Path
from urllib.error import HTTPError
from urllib.request import Request, urlopen
from fastmcp import Client
from fastmcp.client.transports import StreamableHttpTransport
import json
import os

expected = int(sys.argv[1])
api = os.environ['PAPERLESS_URL'] + '/api/documents/'
token = Path('/run/paperless-token').read_text().strip()
headers = {'Authorization': 'Token ' + token, 'Accept': 'application/json; version=9'}
with urlopen(Request(api + '?page_size=1', headers=headers), timeout=15) as response:
    data = json.load(response)
if data['count'] != expected:
    raise SystemExit('Paperless API count does not match the active archive')
if expected:
    target = api + str(data['results'][0]['id']) + '/'
    # Invalid JSON cannot edit any document, even if permissions were misconfigured.
    try:
        urlopen(Request(target, method='PATCH', headers={**headers, 'Content-Type': 'application/json'},
                        data=b'{'), timeout=15)
    except HTTPError as e:
        if e.code != 403:
            raise SystemExit(f'Paperless mutation probe returned {e.code}, expected 403') from None
    else:
        raise SystemExit('Paperless did not refuse a mutation')

async def probe():
    endpoint = 'http://127.0.0.1:9000/mcp'
    for _ in range(10):
        try:
            with urlopen(endpoint, timeout=2):
                raise SystemExit('Paperless MCP permitted anonymous access')
        except HTTPError as e:
            if e.code != 401:
                raise SystemExit(f'Paperless MCP returned {e.code} without credentials, expected 401') from None
            break
        except OSError:
            await asyncio.sleep(1)
    access = Path('/run/paperless-mcp-access').read_text().strip()
    transport = StreamableHttpTransport(endpoint, headers={'Authorization': 'Bearer ' + access})
    async with Client(transport) as client:
        tools = {tool.name: tool for tool in await client.list_tools()}
        if not {'search_documents', 'get_document'} <= tools.keys() or not all(
                tool.annotations and tool.annotations.readOnlyHint is True for tool in tools.values()):
            raise SystemExit('Unexpected Paperless MCP tool set')
        listing = await client.call_tool('search_documents', {'page_size': 1}, raise_on_error=False)
        if listing.is_error or bool(listing.structured_content['documents']) != bool(expected):
            raise SystemExit('Paperless MCP search probe failed')
        if expected:
            doc = listing.structured_content['documents'][0]
            result = await client.call_tool('get_document', {'document_id': doc['id'], 'include_content': True},
                                            raise_on_error=False)
            if result.is_error or result.structured_content['id'] != doc['id']:
                raise SystemExit('Paperless MCP read probe failed')
    print(f'Paperless active documents visible in API: {expected}')
    print('Paperless MCP: authentication, search, read and read-only permissions verified'
          if expected else 'Paperless MCP authentication and search verified; archive empty')

asyncio.run(asyncio.wait_for(probe(), timeout=35))
PY
