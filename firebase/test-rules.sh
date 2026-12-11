#!/bin/bash
# Exercises firebase/firestore.rules against the Firestore emulator, with
# unsigned ID tokens forged for each case. Run from the repo root:
#
#   firebase/test-rules.sh
#
# It starts and stops the emulator itself (on 8187: 8080 is often taken on
# this machine) and exits non-zero if any case gets the wrong answer. Local
# only, on purpose: it needs Java and the Firebase CLI, and costs nothing here.
set -euo pipefail

if [ "${1:-}" != "--inside" ]; then
  here=$(cd "$(dirname "$0")" && pwd)
  work=$(mktemp -d)
  trap 'rm -rf "$work"' EXIT
  cp "$here/firestore.rules" "$here/firestore.indexes.json" "$work/"
  cat > "$work/firebase.json" <<'JSON'
{
  "firestore": { "rules": "firestore.rules", "indexes": "firestore.indexes.json" },
  "emulators": { "firestore": { "port": 8187 }, "ui": { "enabled": false } }
}
JSON
  cp "$0" "$work/run.sh"
  cd "$work"
  # The standalone `firebase` binary is x86_64 and needs Rosetta; the npm
  # package runs natively, so it is the fallback.
  if firebase --version >/dev/null 2>&1; then cli=(firebase); else cli=(npx -y firebase-tools); fi
  exec "${cli[@]}" emulators:exec --only firestore --project demo-caminata "./run.sh --inside"
fi

BASE="http://127.0.0.1:8187/v1/projects/demo-caminata/databases/(default)/documents/walks"
failures=0

token() {
  python3 -c 'import sys,json,base64
e=lambda d: base64.urlsafe_b64encode(json.dumps(d).encode()).decode().rstrip("=")
print(e({"alg":"none","typ":"JWT"})+"."+e({"iss":"https://securetoken.google.com/demo-caminata","aud":"demo-caminata","sub":"u1","user_id":"u1","iat":1,"exp":9999999999,"auth_time":1,"email":sys.argv[1],"email_verified":sys.argv[2]=="true"})+".")' "$1" "$2"
}

HOUSE=$(token cardozocristian@gmail.com true)
HOUSE2=$(token pereznatalialourdes@gmail.com true)
STRANGER=$(token someone@gmail.com true)
UNVERIFIED=$(token cardozocristian@gmail.com false)

field() { printf '"%s":{"%s":%s}' "$1" "$2" "$3"; }
walk() { # extra fields appended, start/end overridable
  local start=${START:-2026-12-01T10:00:00Z} end=${END:-2026-12-01T11:00:00Z}
  echo "\"startedAt\":{\"timestampValue\":\"$start\"},\"endedAt\":{\"timestampValue\":\"$end\"},\"distance\":{\"doubleValue\":3000},\"movingTime\":{\"doubleValue\":2400},\"elevationGain\":{\"doubleValue\":10},\"pointCount\":{\"integerValue\":\"50\"},\"route\":{\"arrayValue\":{\"values\":[{\"doubleValue\":-34.6},{\"doubleValue\":-58.4}]}},\"breaks\":{\"arrayValue\":{}},\"uploadedAt\":{\"timestampValue\":\"2026-12-01T11:00:01Z\"}${1:-}"
}

expect() { # description token expected-status fields [method] [id]
  local id=${6:-w$RANDOM$RANDOM} method=${5:-PATCH}
  local body=""
  [ "$method" = PATCH ] && body="{\"fields\":{$4}}"
  local code
  code=$(curl -s -o /tmp/caminata-rules-last.json -w '%{http_code}' -X "$method" "$BASE/$id" \
    -H "Authorization: Bearer $2" -H 'Content-Type: application/json' ${body:+-d "$body"})
  if [ "$code" = "$3" ]; then
    echo "ok    $1"
  else
    echo "FAIL  $1 (got $code, wanted $3)"; head -c 300 /tmp/caminata-rules-last.json; echo
    failures=$((failures + 1))
  fi
}

expect "household writes a walk"              "$HOUSE"      200 "$(walk)"
expect "the other household account too"       "$HOUSE2"     200 "$(walk)"
expect "with pausedTime"                       "$HOUSE"      200 "$(walk ",$(field pausedTime doubleValue 600)")"
expect "pausedTime cannot be negative"         "$HOUSE"      403 "$(walk ",$(field pausedTime doubleValue -1)")"
expect "pausedTime must be a number"           "$HOUSE"      403 "$(walk ",$(field pausedTime stringValue '"1"')")"
expect "unknown fields are refused"            "$HOUSE"      403 "$(walk ",$(field foo doubleValue 1)")"
expect "a name of 80 UTF-16 units passes"      "$HOUSE"      200 "$(walk ",$(field name stringValue "\"$(python3 -c 'print("→"*80)')\"")")"
expect "a name of 81 is refused"               "$HOUSE"      403 "$(walk ",$(field name stringValue "\"$(python3 -c 'print("→"*81)')\"")")"
expect "a null name passes"                    "$HOUSE"      200 "$(walk ",\"name\":{\"nullValue\":null}")"
expect "an odd-length route is refused"        "$HOUSE"      403 "$(walk "" | sed 's/{"doubleValue":-58.4}//; s/,\]/]/')"
expect "ending before starting is refused"     "$HOUSE"      403 "$(START=2026-12-01T12:00:00Z walk)"
expect "uploadedAt must be a timestamp"        "$HOUSE"      403 "$(walk | sed 's/"uploadedAt":{"timestampValue":"[^"]*"}/"uploadedAt":{"stringValue":"ayer"}/')"
expect "a stranger cannot write"               "$STRANGER"   403 "$(walk)"
expect "an unverified email cannot write"      "$UNVERIFIED" 403 "$(walk)"
expect "household writes the walk read below" "$HOUSE"     200 "$(walk)" PATCH known
expect "household reads"                       "$HOUSE"      200 "" GET known
expect "household deletes"                     "$HOUSE"      200 "" DELETE known
expect "a stranger cannot read"                "$STRANGER"   403 "" GET known
expect "a stranger cannot delete"              "$STRANGER"   403 "" DELETE known

echo
[ "$failures" -eq 0 ] && echo "All rules cases passed." || { echo "$failures case(s) failed."; exit 1; }
