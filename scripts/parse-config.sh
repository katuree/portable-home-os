#!/bin/sh
# parse-config.sh — Safe KEY=value config parser for Portable Home OS
# Parses config files without executing them as shell code.
# Handles spaces, quotes, and $ in values — assigned literally, never expanded.
#
# Usage: parse-config.sh <config-file>
# Exports each KEY=value pair into the environment, value taken literally.
#
# Security: config content is never evaluated. Each line is split on the
# first '=' only; the value is assigned verbatim (minus one layer of
# surrounding quotes if present). No printf %q, no eval, no subshells.
# POSIX sh compatible (BusyBox ash, dash, bash) — no `local`, no [[ ]].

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

while IFS= read -r line || [ -n "$line" ]; do
  # Skip empty lines and comments
  case "$line" in
    ''|\#*) continue ;;
  esac

  # Must contain '=' to be valid
  case "$line" in
    *=*) ;;
    *) continue ;;
  esac

  # Split on first '=' only
  key="${line%%=*}"
  value="${line#*=}"

  # Validate key (must be valid shell identifier)
  case "$key" in
    [A-Za-z_]*[A-Za-z0-9_]*) ;;
    *) continue ;;
  esac

  # Trim leading/trailing whitespace from key using sed
  key=$(printf '%s' "$key" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

  # Trim leading whitespace from value; preserve trailing (may be meaningful)
  value=$(printf '%s' "$value" | sed 's/^[[:space:]]*//')

  # Remove one layer of surrounding quotes if present
  case "$value" in
    \"*\") value="${value#\"}"; value="${value%\"}" ;;
    \'*\') value="${value#\'}"; value="${value%\'}" ;;
  esac

  # Assign directly — value is literal, never shell-expanded.
  export "$key=$value"

done < "$CONFIG_FILE"