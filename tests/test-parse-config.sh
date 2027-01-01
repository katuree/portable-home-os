#!/bin/sh
# Test parser with values containing spaces, quotes, and $
set -eu

CONF=/tmp/pc-test2.conf
cat > "$CONF" << 'EOF'
# Config with tricky values
MACHINE_NAME=desktop with spaces
RDP_PASS=p@ss"word
RDP_USER=it's$here
HOME_PC_ADDRESS=192.0.2.7
DOLLAR=cost $5.00 and $(whoami) and `id`
QUOTED="quoted value with spaces"
SINGLE='single quoted value'
EOF

# Source the parser
. scripts/parse-config.sh "$CONF"

echo "MACHINE_NAME=[$MACHINE_NAME]"
echo "RDP_PASS=[$RDP_PASS]"
echo "RDP_USER=[$RDP_USER]"
echo "HOME_PC_ADDRESS=[$HOME_PC_ADDRESS]"
echo "DOLLAR=[$DOLLAR]"
echo "QUOTED=[$QUOTED]"
echo "SINGLE=[$SINGLE]"

# Values must be byte-identical to what the file says (minus one quote layer).
fail=0
check() {
  if [ "$1" = "$2" ]; then
    echo "ok   - $3"
  else
    echo "FAIL - $3: got [$1] want [$2]"
    fail=1
  fi
}

check "$MACHINE_NAME"     "desktop with spaces"            "spaces preserved"
check "$RDP_PASS"         'p@ss"word'                      'double quotes removed, inner quote kept'
check "$RDP_USER"         "it's\$here"                     'apostrophe and \$ kept literal'
check "$HOME_PC_ADDRESS"  "192.0.2.7"                      "plain value"
check "$DOLLAR"           'cost $5.00 and $(whoami) and `id`' "\$(...) and backticks NOT executed"
check "$QUOTED"           "quoted value with spaces"       "quoted value unwrapped"
check "$SINGLE"           "single quoted value"            "single-quoted value unwrapped"

# Command substitution must never have run: DOLLAR still contains the literal text
case "$DOLLAR" in
  *'$(whoami)'*) echo "ok   - \$(whoami) literal in value" ;;
  *) echo "FAIL - command substitution executed"; fail=1 ;;
esac

[ "$fail" -eq 0 ] && { echo "All parser tests passed"; exit 0; } || exit 1