#!/bin/sh
# test-rdp-fixes.sh — Tests for RDP trailing space trim, domain support, and error handling
set -u

HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)
INIT_SH="$ROOT/services/homeos-init.sh"

PASS=*** FAIL=0
ok()   { PASS=*** echo "  ok   - $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

SANDBOX=$(mktemp -d "${TMPDIR:-/tmp}/homeos-rdp-tests.XXXXXX")
trap 'rm -rf "$SANDBOX"' EXIT INT TERM

mkdir -p "$SANDBOX/bin" "$SANDBOX/run" "$SANDBOX/log" "$SANDBOX/etc"

echo "=== RDP fixes tests ==="
echo

# Test 1: Trailing spaces trimmed from RDP_USER and HOME_PC_ADDRESS
echo "T1: Trailing spaces trimmed from RDP_USER and address"
export HOMEOS_LIB_MODE=1 \
       HOMEOS_STATE_DIR=$SANDBOX/run/t1 \
       HOMEOS_LOG_DIR=$SANDBOX/log/t1 \
       HOMEOS_CONF=$SANDBOX/etc/nonexistent \
       HOMEOS_UI_LOG=$SANDBOX/ui1 \
       HOME_PC_ADDRESS="192.0.2.7   " \
       HOME_PC_RDP_PORT=3389 \
       HOMEOS_RDP_CREDS=$SANDBOX/etc/creds1 \
       HOMEOS_WL_WAIT_SECS=0
mkdir -p "$SANDBOX/run/t1" "$SANDBOX/log/t1"
cat > "$SANDBOX/etc/creds1" <<EOF
RDP_USER=testuser   
RDP_PASS=testpw123
EOF

# Create stub that captures argv
cat > "$SANDBOX/bin/xfreerdp" <<'EOF'
#!/bin/sh
echo "$@" > "$STUB_DIR/xfreerdp.argv"
cat > "$STUB_DIR/xfreerdp.stdin"
echo "1" > "$STUB_DIR/xfreerdp.calls"
EOF
chmod +x "$SANDBOX/bin/xfreerdp"

export STUB_DIR=$SANDBOX
rm -f "$SANDBOX/xfreerdp.argv" "$SANDBOX/xfreerdp.stdin" "$SANDBOX/xfreerdp.calls"

( unset WAYLAND_DISPLAY; export PATH="$SANDBOX/bin:$PATH"; \
  . "$INIT_SH"; run_rdp )

# Check that trailing spaces were trimmed
# The argv should have /v:192.0.2.7 (no trailing space) and /u:testuser (no trailing space)
if grep -qE '/v:192\.0\.2\.7\s' "$SANDBOX/xfreerdp.argv" && \
   grep -qE '/u:testuser\s' "$SANDBOX/xfreerdp.argv" && \
   ! grep -qE '/v:192\.0\.2\.7\s\s' "$SANDBOX/xfreerdp.argv" && \
   ! grep -qE '/u:testuser\s\s' "$SANDBOX/xfreerdp.argv"; then
  ok "T1: trailing spaces trimmed from address and user"
else
  bad "T1: trailing spaces not trimmed"
  echo "    argv: $(cat "$SANDBOX/xfreerdp.argv" 2>/dev/null)"
fi
echo

# Test 2: Password NOT trimmed (may have trailing spaces)
echo "T2: Password NOT trimmed (preserves trailing spaces)"
export HOMEOS_STATE_DIR=$SANDBOX/run/t2 \
       HOMEOS_LOG_DIR=$SANDBOX/log/t2 \
       HOMEOS_UI_LOG=$SANDBOX/ui2 \
       HOME_PC_ADDRESS=192.0.2.7 \
       HOME_PC_RDP_PORT=3389 \
       HOMEOS_RDP_CREDS=$SANDBOX/etc/creds2 \
       HOMEOS_WL_WAIT_SECS=0
mkdir -p "$SANDBOX/run/t2" "$SANDBOX/log/t2"
cat > "$SANDBOX/etc/creds2" <<EOF
RDP_USER=testuser
RDP_PASS=testpw123   
EOF

rm -f "$SANDBOX/xfreerdp.stdin" "$SANDBOX/xfreerdp.calls"

( unset WAYLAND_DISPLAY; export PATH="$SANDBOX/bin:$PATH"; \
  . "$INIT_SH"; run_rdp )

# Check that password was NOT trimmed
if grep -q 'testpw123   ' "$SANDBOX/xfreerdp.stdin" 2>/dev/null; then
  ok "T2: password not trimmed (trailing spaces preserved)"
else
  bad "T2: password was trimmed or not passed correctly"
  echo "    stdin: $(cat "$SANDBOX/xfreerdp.stdin" 2>/dev/null | od -c | head -3)"
fi
echo

# Test 3: RDP_DOMAIN passed as /d: when set
echo "T3: RDP_DOMAIN passed as /d: when set"
export HOMEOS_STATE_DIR=$SANDBOX/run/t3 \
       HOMEOS_LOG_DIR=$SANDBOX/log/t3 \
       HOMEOS_UI_LOG=$SANDBOX/ui3 \
       HOME_PC_ADDRESS=192.0.2.7 \
       HOME_PC_RDP_PORT=3389 \
       HOMEOS_RDP_CREDS=$SANDBOX/etc/creds3 \
       HOMEOS_WL_WAIT_SECS=0
mkdir -p "$SANDBOX/run/t3" "$SANDBOX/log/t3"
cat > "$SANDBOX/etc/creds3" <<EOF
RDP_USER=testuser
RDP_PASS=testpw123
RDP_DOMAIN=EXAMPLE.COM
EOF

rm -f "$SANDBOX/xfreerdp.argv" "$SANDBOX/xfreerdp.calls"

( unset WAYLAND_DISPLAY; export PATH="$SANDBOX/bin:$PATH"; \
  . "$INIT_SH"; run_rdp )

if grep -q '/d:EXAMPLE.COM' "$SANDBOX/xfreerdp.argv" && \
   grep -q 'RDP with domain: EXAMPLE.COM' "$SANDBOX/log/t3/homeos.log"; then
  ok "T3: RDP_DOMAIN passed as /d: and logged"
else
  bad "T3: RDP_DOMAIN not passed correctly"
  echo "    argv: $(cat "$SANDBOX/xfreerdp.argv" 2>/dev/null)"
  echo "    log: $(grep -i domain "$SANDBOX/log/t3/homeos.log" 2>/dev/null)"
fi
echo

# Test 4: No /d: flag when RDP_DOMAIN not set
echo "T4: No /d: flag when RDP_DOMAIN not set"
export HOMEOS_STATE_DIR=$SANDBOX/run/t4 \
       HOMEOS_LOG_DIR=$SANDBOX/log/t4 \
       HOMEOS_UI_LOG=$SANDBOX/ui4 \
       HOME_PC_ADDRESS=192.0.2.7 \
       HOME_PC_RDP_PORT=3389 \
       HOMEOS_RDP_CREDS=$SANDBOX/etc/creds4 \
       HOMEOS_WL_WAIT_SECS=0
mkdir -p "$SANDBOX/run/t4" "$SANDBOX/log/t4"
cat > "$SANDBOX/etc/creds4" <<EOF
RDP_USER=testuser
RDP_PASS=testpw123
EOF

rm -f "$SANDBOX/xfreerdp.argv" "$SANDBOX/xfreerdp.calls"

( unset WAYLAND_DISPLAY; export PATH="$SANDBOX/bin:$PATH"; \
  . "$INIT_SH"; run_rdp )

if ! grep -q '/d:' "$SANDBOX/xfreerdp.argv"; then
  ok "T4: no /d: flag when domain not set"
else
  bad "T4: /d: flag present when it shouldn't be"
  echo "    argv: $(cat "$SANDBOX/xfreerdp.argv" 2>/dev/null)"
fi
echo

# Test 5: RDP error written to state dir on failure
echo "T5: RDP error written to state dir on failure"
export HOMEOS_STATE_DIR=$SANDBOX/run/t5 \
       HOMEOS_LOG_DIR=$SANDBOX/log/t5 \
       HOMEOS_UI_LOG=$SANDBOX/ui5 \
       HOME_PC_ADDRESS=192.0.2.7 \
       HOME_PC_RDP_PORT=3389 \
       HOMEOS_RDP_CREDS=$SANDBOX/etc/creds5 \
       HOMEOS_WL_WAIT_SECS=0
mkdir -p "$SANDBOX/run/t5" "$SANDBOX/log/t5"
cat > "$SANDBOX/etc/creds5" <<EOF
RDP_USER=testuser
RDP_PASS=testpw123
EOF

# Create stub that fails
cat > "$SANDBOX/bin/xfreerdp-fail" <<'EOF'
#!/bin/sh
echo "$@" > "$STUB_DIR/xfreerdp.argv"
cat > "$STUB_DIR/xfreerdp.stdin"
echo "connection failed: authentication denied" >&2
exit 1
EOF
chmod +x "$SANDBOX/bin/xfreerdp-fail"
cp "$SANDBOX/bin/xfreerdp-fail" "$SANDBOX/bin/xfreerdp"

rm -f "$SANDBOX/xfreerdp.argv" "$SANDBOX/run/t5/rdp-error"

( unset WAYLAND_DISPLAY; export PATH="$SANDBOX/bin:$PATH"; \
  . "$INIT_SH"; run_rdp ) || true

if [ -f "$SANDBOX/run/t5/rdp-error" ]; then
  error_content=$(cat "$SANDBOX/run/t5/rdp-error")
  if echo "$error_content" | grep -qiE "(error|fail|denied)"; then
    ok "T5: RDP error written to state dir"
  else
    bad "T5: rdp-error file exists but content wrong"
    echo "    error: $error_content"
  fi
else
  bad "T5: rdp-error file not created"
fi
echo

# Test 6: RDP error cleared on success
echo "T6: RDP error cleared on success"
export HOMEOS_STATE_DIR=$SANDBOX/run/t6 \
       HOMEOS_LOG_DIR=$SANDBOX/log/t6 \
       HOMEOS_UI_LOG=$SANDBOX/ui6 \
       HOME_PC_ADDRESS=192.0.2.7 \
       HOME_PC_RDP_PORT=3389 \
       HOMEOS_RDP_CREDS=$SANDBOX/etc/creds6 \
       HOMEOS_WL_WAIT_SECS=0
mkdir -p "$SANDBOX/run/t6" "$SANDBOX/log/t6"
cat > "$SANDBOX/etc/creds6" <<EOF
RDP_USER=testuser
RDP_PASS=testpw123
EOF

# Pre-create an error file
echo "old error" > "$SANDBOX/run/t6/rdp-error"

# Create stub that succeeds
cat > "$SANDBOX/bin/xfreerdp" <<'EOF'
#!/bin/sh
echo "$@" > "$STUB_DIR/xfreerdp.argv"
cat > "$STUB_DIR/xfreerdp.stdin"
echo "1" > "$STUB_DIR/xfreerdp.calls"
exit 0
EOF
chmod +x "$SANDBOX/bin/xfreerdp"

rm -f "$SANDBOX/xfreerdp.calls"

( unset WAYLAND_DISPLAY; export PATH="$SANDBOX/bin:$PATH"; \
  . "$INIT_SH"; run_rdp )

if [ ! -f "$SANDBOX/run/t6/rdp-error" ]; then
  ok "T6: RDP error cleared on success"
else
  bad "T6: rdp-error file still exists after success"
fi
echo

# ---------- summary ----------
echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] && exit 0 || exit 1