#!/usr/bin/env bash
# utils.sh: shared helpers for input, output, logging and start-up checks.

REQUIRED_COMMANDS=(find stat chmod file du awk grep sort date mkdir cp mv xargs realpath mktemp rm id head cat)

heading() {
    echo "============================================================"
    echo " $1"
    echo "============================================================"
}

section() { echo; echo "--- $1 ---"; }
info()    { echo "$1"; }
warn()    { echo "WARNING: $1" >&2; }
err()     { echo "ERROR: $1" >&2; }

# A filename may legally contain newlines or terminal escape codes.
# Replace control characters with "?" before printing any name.
safe() { printf '%s' "${1//[[:cntrl:]]/?}"; }

# ask VARIABLE "prompt": read one line of input into VARIABLE.
# If input ends (Ctrl+D) the program exits instead of looping forever.
ask() {
    local __answer
    printf '%s' "$2"
    if ! IFS= read -r __answer; then
        echo
        echo "Input closed. Exiting."
        exit 0
    fi
    printf -v "$1" '%s' "$__answer"
}

# Convert a byte count to a readable value. The result is left in
# HUMAN (a global) so that no sub-process is needed for every file.
human_size() {
    local bytes=$1 unit divisor tenths
    if   [ "$bytes" -ge 1073741824 ]; then unit=GB; divisor=1073741824
    elif [ "$bytes" -ge 1048576 ];    then unit=MB; divisor=1048576
    elif [ "$bytes" -ge 1024 ];       then unit=KB; divisor=1024
    else HUMAN="$bytes B"; return
    fi
    tenths=$(( bytes * 10 / divisor ))
    HUMAN="$(( tenths / 10 )).$(( tenths % 10 )) $unit"
}

check_dependencies() {
    local cmd missing=()
    for cmd in "${REQUIRED_COMMANDS[@]}"; do
        command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
    done
    if [ "${#missing[@]}" -gt 0 ]; then
        err "Missing required commands: ${missing[*]}"
        echo "On Ubuntu install them with:  sudo apt install coreutils findutils file gawk grep" >&2
        return 1
    fi
}

# Create working folders, the temporary directory and signal handlers.
init_runtime() {
    if ! mkdir -p -- "$REPORTS_DIR" "$LOG_DIR"; then
        err "Cannot create the reports or logs folder. Copy the project into your home directory."
        return 1
    fi
    LOG_FILE="$LOG_DIR/audit.log"
    if ! : >>"$LOG_FILE"; then
        err "Cannot write to $LOG_FILE"
        return 1
    fi
    TMP_DIR="$(mktemp -d)" || { err "Cannot create a temporary directory."; return 1; }
    trap cleanup EXIT
    trap 'interrupted' INT TERM
}

cleanup() { [ -n "${TMP_DIR:-}" ] && rm -rf -- "$TMP_DIR"; }

interrupted() {
    echo
    echo "Interrupted. Completed operations are recorded in the log."
    log_event "SESSION interrupted by signal"
    exit 130
}

# Append one time-stamped line to the permanent audit log.
log_event() {
    local text
    text="$(safe "$1")"
    printf '%(%Y-%m-%d %H:%M:%S)T | user=%s | %s\n' -1 "$(id -un)" "$text" >>"$LOG_FILE"
}
