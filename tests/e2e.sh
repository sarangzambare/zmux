#!/bin/bash
# Mocked end-to-end test for zmux: exercises the full session lifecycle
# (launch, ls, run, send-keys, ip, stop, auto-start attach, kill, kill-server)
# against a fake aws/ssh so no real AWS resources are touched.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ZMUX="$HERE/../zmux"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

export PATH="$HERE/mock:$PATH"
export ZMUX_DIR="$WORK/zmuxhome"
export ZMUX_MOCK_STATE="$WORK/mockstate.json"
export ZMUX_MOCK_LOG="$WORK/calls.log"
export ZMUX_REGION="us-mock-1"

PASS=0; FAIL=0
check() {  # check <desc> <expected-substr> <output>
  local desc="$1" want="$2" got="$3"
  if [[ "$got" == *"$want"* ]]; then
    echo "  ok: $desc"; PASS=$((PASS+1))
  else
    echo "  FAIL: $desc"; echo "    wanted substring: $want"; echo "    got: $got"
    FAIL=$((FAIL+1))
  fi
}

echo "1. new -d creates a sandbox and a detached session"
check "launch output" "session dev created (detached)" "$("$ZMUX" new -d -s dev 2>&1)"

echo "2. duplicate session is rejected like tmux"
check "duplicate rejected" "duplicate session: dev" "$("$ZMUX" new -d -s dev 2>&1)"

echo "3. new -A on existing session goes to attach path (fails on no-TTY, after full connect flow)"
check "-A attaches" "not a terminal" "$("$ZMUX" new -d -A -s dev 2>&1)"

echo "4. ls shows the session running"
LS="$("$ZMUX" ls 2>&1)"
check "ls lists dev" "dev" "$LS"
check "ls shows running" "running" "$LS"
check "ls shows instance id" "i-mock" "$LS"

echo "5. second session coexists"
check "second session" "session ml created" "$("$ZMUX" new -d -s ml --type t4g.small 2>&1)"
check "both listed" "ml" "$("$ZMUX" ls 2>&1)"

echo "6. ip prints the sandbox address"
check "ip" "127.0.0.1" "$("$ZMUX" ip -t dev 2>&1)"

echo "7. run executes a one-off command over ssh"
"$ZMUX" run -t dev -- uname -a 2>&1
grep -q "SSH: .*uname -a" "$ZMUX_MOCK_LOG" && echo "  ok: run reached ssh" && PASS=$((PASS+1)) \
  || { echo "  FAIL: run never invoked ssh"; FAIL=$((FAIL+1)); }

echo "8. send-keys targets the remote tmux session"
"$ZMUX" send-keys -t dev 'echo hi' Enter 2>&1
grep -q "tmux send-keys -t dev 'echo hi' Enter" "$ZMUX_MOCK_LOG" && echo "  ok: send-keys wired to tmux" && PASS=$((PASS+1)) \
  || { echo "  FAIL: send-keys wrong"; grep send-keys "$ZMUX_MOCK_LOG"; FAIL=$((FAIL+1)); }

echo "9. stop stops the instance"
check "stop" "stopping dev" "$("$ZMUX" stop -t dev 2>&1)"
check "ls shows stopped" "stopped" "$("$ZMUX" ls 2>&1)"

echo "10. attach auto-starts a stopped sandbox (then fails on no-TTY at the very end)"
ATT="$("$ZMUX" attach -t dev 2>&1)"
check "auto-start" "starting it" "$ATT"
check "reached attach step" "not a terminal" "$ATT"
check "instance running again" "running" "$("$ZMUX" ls 2>&1)"

echo "11. kill-session terminates the sandbox"
check "kill" "killed session dev" "$("$ZMUX" kill-session -t dev 2>&1)"
check "dev gone" "ml" "$("$ZMUX" ls 2>&1)"
check "attach to dead session errors" "no session: dev" "$("$ZMUX" attach -t dev 2>&1)"

echo "12. kill-server terminates everything"
check "kill-server" "terminated 1 sandbox" "$("$ZMUX" kill-server 2>&1)"
check "empty" "no sessions" "$("$ZMUX" ls 2>&1)"

echo "13. launch used AMI from SSM, key pair, and IP-restricted security group"
grep -q "run-instances --image-id ami-mock12345" "$ZMUX_MOCK_LOG" && PASS=$((PASS+1)) && echo "  ok: AMI lookup used" || { echo "  FAIL: ami"; FAIL=$((FAIL+1)); }
grep -q "create-key-pair" "$ZMUX_MOCK_LOG" && PASS=$((PASS+1)) && echo "  ok: key pair created" || { echo "  FAIL: keypair"; FAIL=$((FAIL+1)); }
grep -qE "authorize-security-group-ingress .* --cidr [0-9.]+/32" "$ZMUX_MOCK_LOG" && PASS=$((PASS+1)) && echo "  ok: SSH scoped to /32" || { echo "  FAIL: sg rule"; FAIL=$((FAIL+1)); }
test -f "$ZMUX_DIR/keys/zmux-us-mock-1.pem" && [ "$(stat -f %Lp "$ZMUX_DIR/keys/zmux-us-mock-1.pem" 2>/dev/null || stat -c %a "$ZMUX_DIR/keys/zmux-us-mock-1.pem")" = "600" ] \
  && PASS=$((PASS+1)) && echo "  ok: key saved with mode 600" || { echo "  FAIL: key file/perms"; FAIL=$((FAIL+1)); }

echo
echo "== $PASS passed, $FAIL failed =="
exit $((FAIL > 0))
