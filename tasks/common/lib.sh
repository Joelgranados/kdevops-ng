# shellcheck shell=bash
# SPDX-License-Identifier: copyleft-next-0.3.1

# Usage: kdops_require_cmd CMD_NAME [SOURCE]
kdops_require_cmd() {
	command -v "$1" >/dev/null && return
	echo "$0: $1 is not on PATH${2:+: get it from $2}" >&2
	exit 1
}
