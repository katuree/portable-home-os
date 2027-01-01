#!/bin/sh
# homeos-conf.sh — Safe KEY=value config loader shared by all HomeOS services.
# Source this file; call: load_conf_file <path>
#
# Config values are assigned LITERALLY — no shell escaping, no printf %q,
# no eval, no sourcing. Values containing spaces, quotes, $, backticks or
# $(...) are stored exactly as written (minus one layer of surrounding
# quotes). POSIX sh compatible (BusyBox ash, dash, bash).

# load_conf_file <path> — parse a KEY=value config file and export entries.
# Safe against shell injection: the file is never sourced or evaluated.
load_conf_file() {
  _lcf_file="$1"
  [ -r "$_lcf_file" ] || return 1

  while IFS= read -r _lcf_line || [ -n "$_lcf_line" ]; do
    # Skip empty lines and comments
    case "$_lcf_line" in
      ''|\#*) continue ;;
    esac

    # Must contain '=' to be valid
    case "$_lcf_line" in
      *=*) ;;
      *) continue ;;
    esac

    # Split on first '=' only
    _lcf_key="${_lcf_line%%=*}"
    _lcf_value="${_lcf_line#*=}"

    # Validate key (must be a valid shell identifier)
    case "$_lcf_key" in
      [A-Za-z_]*[A-Za-z0-9_]*) ;;
      *) continue ;;
    esac

    # Trim leading/trailing whitespace from key (pure parameter expansion,
    # no subshells — safe under BusyBox ash)
    while [ "${_lcf_key#"${_lcf_key%%[![:space:]]*}"}" != "$_lcf_key" ]; do
      _lcf_key="${_lcf_key#"${_lcf_key%%[![:space:]]*}"}"
    done
    while [ "${_lcf_key%"${_lcf_key##*[![:space:]]}"}" != "$_lcf_key" ]; do
      _lcf_key="${_lcf_key%"${_lcf_key##*[![:space:]]}"}"
    done

    # Trim leading whitespace from value (preserve trailing — may be meaningful)
    while [ "${_lcf_value#"${_lcf_value%%[![:space:]]*}"}" != "$_lcf_value" ]; do
      _lcf_value="${_lcf_value#"${_lcf_value%%[![:space:]]*}"}"
    done

    # Remove one layer of surrounding quotes if present
    case "$_lcf_value" in
      \"*\") _lcf_value="${_lcf_value#\"}"; _lcf_value="${_lcf_value%\"}" ;;
      \'*\') _lcf_value="${_lcf_value#\'}"; _lcf_value="${_lcf_value%\'}" ;;
    esac

    # Assign directly — value is literal, never shell-expanded.
    export "$_lcf_key=$_lcf_value"
  done < "$_lcf_file"

  return 0
}