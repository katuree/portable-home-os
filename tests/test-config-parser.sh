#!/bin/sh
# test-config-parser.sh — Test the safe config parser
# Verifies that KEY=value parsing handles spaces, quotes, and special chars safely.

set -u

PASS=*** FAIL=0
ok()   { PASS=*** echo "  ok   - $1"; }
bad()  { FAIL=$((FAIL+1)); echo "  FAIL - $1"; }

echo "=== Config Parser Tests ==="
echo

# Test 1: Basic KEY=value parsing
echo "Test 1: Basic KEY=value parsing"
cat > /tmp/test1.conf <<'EOF'
HOME_PC_ADDRESS=192.168.1.100
HOME_PC_RDP_PORT=3389
EOF
OUTPUT=$(sh scripts/parse-config.sh /tmp/test1.conf)
if echo "$OUTPUT" | grep -q "export HOME_PC_ADDRESS=192.168.1.100" && \
   echo "$OUTPUT" | grep -q "export HOME_PC_RDP_PORT=3389"; then
  ok "Basic parsing works"
else
  bad "Basic parsing failed"
fi
echo

# Test 2: Comments and empty lines are skipped
echo "Test 2: Comments and empty lines"
cat > /tmp/test2.conf <<'EOF'
# This is a comment
HOME_PC_ADDRESS=192.168.1.100

# Another comment
HOME_PC_RDP_PORT=3389
EOF
OUTPUT=$(sh scripts/parse-config.sh /tmp/test2.conf)
if [ "$(echo "$OUTPUT" | wc -l)" -eq 2 ] && \
   ! echo "$OUTPUT" | grep -q "comment"; then
  ok "Comments and empty lines skipped"
else
  bad "Comments or empty lines not handled"
fi
echo

# Test 3: Values with spaces
echo "Test 3: Values with spaces"
cat > /tmp/test3.conf <<'EOF'
MACHINE_NAME=desktop with spaces
EOF
OUTPUT=$(sh scripts/parse-config.sh /tmp/test3.conf)
if echo "$OUTPUT" | grep -q "export MACHINE_NAME=desktop\\\\ with\\\\ spaces"; then
  ok "Spaces in values escaped correctly"
else
  bad "Spaces not escaped: $OUTPUT"
fi
echo

# Test 4: Values with special characters ($, quotes)
echo "Test 4: Values with special characters"
cat > /tmp/test4.conf <<'EOF'
PASSWORD=p@ss$word
ANOTHER="quoted value"
EOF
OUTPUT=$(sh scripts/parse-config.sh /tmp/test4.conf)
# printf %q escapes $ as \$ and spaces as \ 
if echo "$OUTPUT" | grep -q 'PASSWORD=p@ss\\$word'; then
  ok "Dollar sign escaped correctly"
else
  bad "Dollar sign not escaped: $OUTPUT"
fi
if echo "$OUTPUT" | grep -q 'ANOTHER=quoted\\ value'; then
  ok "Spaces in quoted values escaped"
else
  bad "Spaces not escaped: $OUTPUT"
fi
echo

# Test 5: Malformed lines are skipped
echo "Test 5: Malformed lines"
cat > /tmp/test5.conf <<'EOF'
VALID_KEY=value
this is not valid
ALSO_VALID=works
EOF
OUTPUT=$(sh scripts/parse-config.sh /tmp/test5.conf)
if [ "$(echo "$OUTPUT" | wc -l)" -eq 2 ] && \
   ! echo "$OUTPUT" | grep -q "not valid"; then
  ok "Malformed lines skipped"
else
  bad "Malformed lines not handled"
fi
echo

# Test 6: Verify no shell execution (injection prevention)
echo "Test 6: Injection prevention"
cat > /tmp/test6.conf <<'EOF'
HOME_PC_ADDRESS=192.168.1.100
INJECTION=$(whoami)
BACKTICK=`date`
EOF
OUTPUT=$(sh scripts/parse-config.sh /tmp/test6.conf)
# The output should contain the literal strings, not executed commands
# printf %q escapes $( as \$\( and ` as \`
if echo "$OUTPUT" | grep -q 'INJECTION=\\$\\(whoami\\)' && \
   echo "$OUTPUT" | grep -q 'BACKTICK=\\`date\\`'; then
  ok "No shell injection (commands not executed)"
else
  bad "Possible shell injection detected: $OUTPUT"
fi
echo

echo "=== Summary: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ] && exit 0 || exit 1