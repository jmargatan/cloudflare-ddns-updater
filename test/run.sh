#!/usr/bin/env bash
# Tests for cloudflare-ddns-update with a fake curl on PATH, so no network
# calls: bash test/run.sh
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
script="$here/../cloudflare-ddns-update"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

mkdir "$work/bin"
cat >"$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
# Fake curl. FAKE_TRACE: body for 1.1.1.1/cdn-cgi/trace. FAKE_RECORD: body for
# the record GET. FAKE_GET_FAIL=1 makes the GET fail. Every PATCH body is
# appended to $FAKE_PATCHES.
args="$*"
case "$args" in
  *cdn-cgi/trace*) printf '%s\n' "$FAKE_TRACE" ;;
  *"--request PATCH"*)
    while [[ $# -gt 0 ]]; do [[ $1 == --data ]] && echo "$2" >>"$FAKE_PATCHES"; shift; done
    echo '{"success":true}' ;;
  *api.cloudflare.com*)
    [[ ${FAKE_GET_FAIL:-0} == 1 ]] && { echo '{"success":false}'; echo "curl: (22) 403" >&2; exit 22; }
    printf '%s\n' "$FAKE_RECORD" ;;
  *) echo "unexpected curl call: $args" >&2; exit 99 ;;
esac
EOF
chmod +x "$work/bin/curl"

pass=0 fail=0
check() { # name, condition
  if eval "$2"; then pass=$((pass + 1)); else fail=$((fail + 1)); echo "FAIL: $1"; fi
}
run() { # runs the script, sets out, err, rc
  : >"$work/patches"
  out=$(PATH="$work/bin:$PATH" FAKE_PATCHES="$work/patches" "$script" 2>"$work/err"); rc=$?
  err=$(cat "$work/err")
}

export CF_API_TOKEN=secret-token CF_ZONE_ID=zone1 CF_RECORD_ID=rec1
record() { echo "{\"result\":{\"id\":\"rec1\",\"zone_name\":\"example.com\",\"name\":\"home.example.com\",\"type\":\"A\",\"content\":\"$1\"},\"success\":true}"; }

export FAKE_TRACE=$'fl=1\nip=203.0.113.7\nts=1' FAKE_RECORD=$(record 203.0.113.7)
run
check "no change: exit 0" '[[ $rc == 0 ]]'
check "no change: silent" '[[ -z $out && -z $err ]]'
check "no change: no PATCH" '[[ ! -s $work/patches ]]'

export FAKE_RECORD=$(record 198.51.100.9)
run
check "change: exit 0" '[[ $rc == 0 ]]'
check "change: PATCH body" '[[ $(cat "$work/patches") == "{\"content\":\"203.0.113.7\"}" ]]'
check "change: one line" '[[ $out == "home.example.com: 198.51.100.9 -> 203.0.113.7" ]]'

export FAKE_TRACE=$'fl=1\nip=2001:db8::1\nts=1'
run
check "IPv6 answer: fails" '[[ $rc != 0 ]]'
check "IPv6 answer: no PATCH" '[[ ! -s $work/patches ]]'

export FAKE_TRACE=$'fl=1\nts=1'
run
check "no ip line: fails" '[[ $rc != 0 ]]'
check "no ip line: no PATCH" '[[ ! -s $work/patches ]]'

export FAKE_TRACE=$'ip=203.0.113.7' FAKE_GET_FAIL=1
run
check "API error: fails" '[[ $rc != 0 ]]'
check "API error: no PATCH" '[[ ! -s $work/patches ]]'
check "API error: token not printed" '[[ $out$err != *secret-token* ]]'
unset FAKE_GET_FAIL

export FAKE_RECORD='{"success":false,"errors":[{"message":"bad"}]}'
run
check "no result in reply: fails" '[[ $rc != 0 ]]'
check "no result in reply: no PATCH" '[[ ! -s $work/patches ]]'

export FAKE_RECORD='{"result":{"id":"rec1","name":"home.example.com","type":"AAAA","content":"2001:db8::1"},"success":true}'
run
check "AAAA record: fails" '[[ $rc != 0 && $err == *AAAA* ]]'
check "AAAA record: no PATCH" '[[ ! -s $work/patches ]]'

# A full reply with the keys in Cloudflare's order, zone_name before name, and
# a comment that quotes "content".
export FAKE_RECORD='{"result":{"id":"rec1","zone_id":"zone1","zone_name":"example.com","name":"home.example.com","type":"A","content":"198.51.100.9","proxiable":true,"proxied":false,"ttl":1,"settings":{},"meta":{},"comment":"set \"content\": by hand","tags":[],"created_on":"2020-01-01T00:00:00Z","modified_on":"2026-12-02T11:26:16Z"},"success":true,"errors":[],"messages":[]}'
run
check "full reply: reads name and content" '[[ $out == "home.example.com: 198.51.100.9 -> 203.0.113.7" ]]'

unset CF_RECORD_ID
run
check "missing setting: fails" '[[ $rc != 0 && $err == *CF_RECORD_ID* ]]'

echo "$pass passed, $fail failed"
[[ $fail == 0 ]]
