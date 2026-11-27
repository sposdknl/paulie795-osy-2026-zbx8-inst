#!/bin/bash
set -euo pipefail

API=http://127.0.0.1/zabbix/api_jsonrpc.php
SECRET_DIR=/var/lib/zabbix-install
ADMIN_FILE=$SECRET_DIR/admin-password
LOCAL_HOST=debian13-podzimek
TOKEN=""

api() {
  local body resp
  body=$(jq -cn --arg m "$1" --argjson p "$2" '{jsonrpc:"2.0",method:$m,params:$p,id:1}')
  if [ -n "$TOKEN" ]; then
    resp=$(curl -sS -H 'Content-Type: application/json-rpc' -H "Authorization: Bearer $TOKEN" -d "$body" "$API")
  else
    resp=$(curl -sS -H 'Content-Type: application/json-rpc' -d "$body" "$API")
  fi
  if echo "$resp" | jq -e '.error' >/dev/null; then
    echo "API $1: $(echo "$resp" | jq -c .error)" >&2
    return 1
  fi
  echo "$resp" | jq -c '.result'
}

if [ -s "$ADMIN_FILE" ]; then PASS=$(cat "$ADMIN_FILE"); else PASS=zabbix; fi
for i in $(seq 1 30); do
  if TOKEN=$(api user.login "$(jq -cn --arg p "$PASS" '{username:"Admin",password:$p}')" 2>/dev/null | jq -r .); then
    [ -n "$TOKEN" ] && [ "$TOKEN" != null ] && break
  fi
  TOKEN=""
  sleep 2
done
[ -n "$TOKEN" ] || { echo "Prihlaseni do Zabbix API selhalo" >&2; exit 1; }

GID=$(api hostgroup.get '{"filter":{"name":["SPOS Lab"]},"output":["groupid"]}' | jq -r '.[0].groupid // empty')
[ -n "$GID" ] || GID=$(api hostgroup.create '{"name":"SPOS Lab"}' | jq -r '.groupids[0]')

TID=$(api template.get '{"filter":{"host":["Linux by Zabbix agent"]},"output":["templateid"]}' | jq -r '.[0].templateid // empty')
[ -n "$TID" ] || { echo "Chybi sablona Linux by Zabbix agent" >&2; exit 1; }

if [ -z "$(api host.get "{\"filter\":{\"host\":[\"$LOCAL_HOST\"]},\"output\":[\"hostid\"]}" | jq -r '.[0].hostid // empty')" ]; then
  api host.create "$(jq -cn --arg h "$LOCAL_HOST" --arg g "$GID" --arg t "$TID" '{
    host:$h, groups:[{groupid:$g}], templates:[{templateid:$t}],
    interfaces:[{type:1,main:1,useip:1,ip:"127.0.0.1",dns:"",port:"10050"}]}')" >/dev/null
  echo "Host $LOCAL_HOST vytvoren."
fi

if [ -z "$(api host.get '{"filter":{"host":["sposdk.cz"]},"output":["hostid"]}' | jq -r '.[0].hostid // empty')" ]; then
  api configuration.import "$(jq -cn --rawfile src /tmp/sposdk.cz_hosts.yaml '{
    format:"yaml", source:$src,
    rules:{
      host_groups:{createMissing:true, updateExisting:false},
      hosts:{createMissing:true, updateExisting:false},
      templateLinkage:{createMissing:true}
    }}')" >/dev/null
  echo "Host sposdk.cz importovan."
fi

if [ ! -s "$ADMIN_FILE" ]; then
  UID_ADMIN=$(api user.get '{"filter":{"username":["Admin"]},"output":["userid"]}' | jq -r '.[0].userid')
  NEW=$(openssl rand -hex 16)
  api user.update "$(jq -cn --arg u "$UID_ADMIN" --arg n "$NEW" --arg c "$PASS" '{userid:$u,passwd:$n,current_passwd:$c}')" >/dev/null
  (umask 077; echo "$NEW" > "$ADMIN_FILE")
  echo "Heslo uzivatele Admin zmeneno."
fi

echo "Hotovo: http://127.0.0.1:8080/zabbix/"
echo "Heslo Admin: sudo cat $ADMIN_FILE"