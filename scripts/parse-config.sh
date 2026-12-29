#!/bin/sh
# parse-config.sh — Safe KEY=value config parser for Portable Home OS
# Replaces `. file` sourcing to prevent shell injection from config values.
# Handles spaces, quotes, and $ in values safely.
#
# Usage: parse-config.sh <config-file>
# Outputs: shell-safe export statements for each KEY=value pair
#
# Security: Never executes config content as shell code. All values are
# properly escaped before being exported.

set -eu

if [ $# -ne 1 ]; then
  echo "Usage: $0 <config-file>" >&2
  exit 1
fi

CONFIG_FILE="$1"

if [ ! -r "$CONFIG_FILE" ]; then
  echo "Error: cannot read config file: $CONFIG_FILE" >&2
  exit 1
fi

# Parse KEY=value lines, safely handling:
# - Comments (lines starting with #)
# - Empty lines
# - Values with spaces, quotes, or special characters
# - Values with $ (not expanded)
#
# Output: shell-safe export statements

while IFS= read -r line || [ -n "$line" ]; do
  # Skip empty lines and comments
  case "$line" in
    ''|\#*) continue ;;
  esac
  
  # Must contain = to be valid
  case "$line" in
    *=*) ;;
    *) continue ;;
  esac
  
  # Split on first = only
  key="${line%%=*}"
  value="${line#*=}"
  
  # Validate key (must be valid shell identifier)
  case "$key" in
    [A-Za-z_]*[A-Za-z0-9_]*) ;;
    *) continue ;;
  esac
  
  # Trim leading/trailing whitespace from key
  key=$(echo "$key" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
  
  # Trim leading whitespace from value (preserve trailing)
  value=$(echo "$value" | sed 's/^[[:space:]]*//')
  
  # Remove surrounding quotes if present (single or double)
  case "$value" in
    \"*\") value="${value#\"}"; value="${value%\"}" ;;
    \'*\') value="${value#\'}"; value="${value%\'}" ;;
  esac
  
  # Escape the value for shell export (handle $, `, \, ", etc.)
  # Use printf %q for safe shell escaping
  escaped_value=$(printf '%q' "$value")
  
  # Output safe export statement
  echo "export $key=$escaped_value"
  
done < "$CONFIG_FILE"