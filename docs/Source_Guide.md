# Source Guide

Every source file with its location, purpose, complete code, creation steps, execution, testing and explanation. If you use the zip, the files already exist.

## main.sh

**File name:** `Smart-File-Organizer/main.sh`

**Purpose:** Start the program, load modules and run the menu.

**Complete code:**

````bash
#!/usr/bin/env bash
# =============================================================
# Smart File Organizer with Permission Auditing
# CSC322 Operating Systems, Project #2
# COMSATS University Islamabad
#
# main.sh: loads the modules and runs the interactive menu.
# =============================================================

# -u: using an unset variable is an error.
# pipefail: a pipeline fails if any command in it fails.
# (set -e is not used: one bad file must not close the menu.)
set -u -o pipefail

if [ -z "${BASH_VERSINFO:-}" ] || [ "${BASH_VERSINFO[0]}" -lt 4 ]; then
    echo "This program needs Bash 4.3 or newer. Run it with: bash main.sh" >&2
    exit 1
fi

# Find the folder that holds this script, so the program works
# no matter which directory it is started from.
APP_DIR="$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")"

# These can be overridden from outside (the test suite does this).
CONFIG_FILE="${SFO_CONFIG:-$APP_DIR/config/permissions.conf}"
REPORTS_DIR="${SFO_REPORTS_DIR:-$APP_DIR/reports}"
LOG_DIR="${SFO_LOG_DIR:-$APP_DIR/logs}"
DRY_RUN=0

for module in utils config categorizer size_analyzer age_analyzer \
              permissions scanner security_audit permission_manager report_generator; do
    if [ ! -r "$APP_DIR/modules/$module.sh" ]; then
        echo "Missing module: $APP_DIR/modules/$module.sh" >&2
        exit 1
    fi
    # shellcheck source=/dev/null
    . "$APP_DIR/modules/$module.sh"
done

usage() {
    cat <<USAGE
Usage: ./main.sh [--dry-run] [--help]

  --dry-run   preview only; permissions are never changed
  --help      show this message
USAGE
}

show_menu() {
    echo
    heading "SMART FILE ORGANIZER WITH PERMISSION AUDITING"
    if [ -n "$SCAN_ROOT" ]; then
        echo "Selected directory: $(safe "$SCAN_ROOT")  (${#F_PATH[@]} files)"
    else
        echo "Selected directory: none yet"
    fi
    [ "$DRY_RUN" -eq 1 ] && echo "Mode: DRY RUN (no changes will be made)"
    cat <<'MENU'

   1) Scan Directory
   2) View File Categories
   3) Analyze File Sizes
   4) Analyze File Age
   5) Audit File Permissions
   6) Detect World-Writable Files
   7) Apply Permission Profiles
   8) Generate Reports
   9) View Previous Reports
  10) Configuration Settings
  11) Exit
MENU
}

main() {
    case "${1:-}" in
        "")        ;;
        --dry-run) DRY_RUN=1 ;;
        --help|-h) usage; return 0 ;;
        *)         usage >&2; return 2 ;;
    esac

    check_dependencies || return 1
    init_runtime || return 1
    load_config
    [ "$(id -u)" -eq 0 ] && warn "Running as root is not needed. A normal user account is safer."

    local choice
    while true; do
        show_menu
        ask choice "Enter your choice [1-11]: "
        case "$choice" in
            1)  scan_menu ;;
            2)  ensure_scan && category_menu ;;
            3)  ensure_scan && show_size_analysis ;;
            4)  ensure_scan && show_age_analysis ;;
            5)  ensure_scan && permission_menu ;;
            6)  ensure_scan && show_world_writable ;;
            7)  ensure_scan && apply_menu ;;
            8)  ensure_scan && generate_reports ;;
            9)  view_reports_menu ;;
            10) config_menu ;;
            11) echo "Goodbye."; return 0 ;;
            *)  err "Invalid choice. Please enter a number from 1 to 11." ;;
        esac
    done
}

main "$@"
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/.` then `nano ~/Smart-File-Organizer/main.sh`, paste, save with Ctrl+O, exit with Ctrl+X. Make it executable with `chmod +x main.sh`.

**Execution:** `./main.sh`

**Testing:** Enter 99: an error appears. Enter 11: the program exits.

**Explanation:** `APP_DIR` makes the program independent of the starting folder. The `case` statement maps menu numbers to functions.

## modules/utils.sh

**File name:** `Smart-File-Organizer/modules/utils.sh`

**Purpose:** Shared input, display, logging, dependency and signal helpers.

**Complete code:**

````bash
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
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/utils.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Loaded by main.sh

**Testing:** Press Ctrl+C at the menu, then check logs/audit.log (case EC12).

**Explanation:** `safe` hides control characters in names. `ask` handles end of input. `trap` cleans up temporary files.

## modules/config.sh

**File name:** `Smart-File-Organizer/modules/config.sh`

**Purpose:** Load, validate, show and edit the policy.

**Complete code:**

````bash
#!/usr/bin/env bash
# config.sh: load, validate, show and edit config/permissions.conf.
# The file is READ line by line. It is never "sourced" or passed to
# eval, so text inside it can never run as a command.

CONFIG_KEYS=(DOCUMENT_PERMISSION IMAGE_PERMISSION VIDEO_PERMISSION AUDIO_PERMISSION
             ARCHIVE_PERMISSION SOURCE_PERMISSION SCRIPT_PERMISSION PRIVATE_PERMISSION
             PRIVATE_PATTERNS SMALL_LIMIT_BYTES LARGE_LIMIT_BYTES RECENT_DAYS OLD_DAYS TOP_N)

declare -A CFG
CONFIG_WARNINGS=()

set_default_config() {
    CFG=(
        [DOCUMENT_PERMISSION]=644 [IMAGE_PERMISSION]=644 [VIDEO_PERMISSION]=644
        [AUDIO_PERMISSION]=644    [ARCHIVE_PERMISSION]=644 [SOURCE_PERMISSION]=644
        [SCRIPT_PERMISSION]=755   [PRIVATE_PERMISSION]=600
        [PRIVATE_PATTERNS]='id_rsa,id_ed25519,*.key,*.pem,.env,*secret*,*password*,*private*'
        [SMALL_LIMIT_BYTES]=1048576 [LARGE_LIMIT_BYTES]=104857600
        [RECENT_DAYS]=7 [OLD_DAYS]=30 [TOP_N]=5
    )
}

# valid_value KEY VALUE: succeeds if VALUE is acceptable for KEY.
# On failure the explanation is left in INVALID_REASON.
valid_value() {
    local key=$1 value=$2 mode
    case "$key" in
        *_PERMISSION)
            if ! [[ $value =~ ^0?[0-7]{3}$ ]]; then
                INVALID_REASON="must be a three digit octal mode such as 644"; return 1
            fi
            mode=${value: -3}
            if (( 8#$mode & 8#002 )); then
                INVALID_REASON="a policy may not make files world-writable"; return 1
            fi
            if (( ! (8#$mode & 8#400) )); then
                INVALID_REASON="the owner must keep read permission"; return 1
            fi
            if [ "$key" = PRIVATE_PERMISSION ] && (( 8#$mode & 8#077 )); then
                INVALID_REASON="private files may not give group or others any access"; return 1
            fi ;;
        SMALL_LIMIT_BYTES|LARGE_LIMIT_BYTES|RECENT_DAYS|OLD_DAYS|TOP_N)
            if ! [[ $value =~ ^[1-9][0-9]{0,14}$ ]]; then
                INVALID_REASON="must be a positive whole number"; return 1
            fi ;;
        PRIVATE_PATTERNS)
            if [ -z "$value" ]; then INVALID_REASON="must not be empty"; return 1; fi ;;
        *)  INVALID_REASON="unknown setting"; return 1 ;;
    esac
}

# Thresholds depend on each other, so they are checked together.
check_threshold_order() {
    if (( CFG[SMALL_LIMIT_BYTES] >= CFG[LARGE_LIMIT_BYTES] )); then
        CONFIG_WARNINGS+=("SMALL_LIMIT_BYTES must be below LARGE_LIMIT_BYTES; defaults used for both")
        CFG[SMALL_LIMIT_BYTES]=1048576; CFG[LARGE_LIMIT_BYTES]=104857600
    fi
    if (( CFG[RECENT_DAYS] >= CFG[OLD_DAYS] )); then
        CONFIG_WARNINGS+=("RECENT_DAYS must be below OLD_DAYS; defaults used for both")
        CFG[RECENT_DAYS]=7; CFG[OLD_DAYS]=30
    fi
}

load_config() {
    local line key value number=0 warning
    set_default_config
    CONFIG_WARNINGS=()
    if [ ! -f "$CONFIG_FILE" ] || [ ! -r "$CONFIG_FILE" ]; then
        CONFIG_WARNINGS+=("Configuration file not found or unreadable; safe default policy is in use")
    else
        while IFS= read -r line || [ -n "$line" ]; do
            number=$((number + 1))
            line=${line%$'\r'}                              # file edited on Windows
            line="${line#"${line%%[![:space:]]*}"}"         # trim leading spaces
            line="${line%"${line##*[![:space:]]}"}"         # trim trailing spaces
            [[ -z $line || $line == \#* ]] && continue
            if [[ $line != *=* ]]; then
                CONFIG_WARNINGS+=("Line $number ignored: not in KEY=VALUE form"); continue
            fi
            key=${line%%=*}; value=${line#*=}
            if valid_value "$key" "$value"; then
                [[ $key == *_PERMISSION ]] && value=${value: -3}
                CFG[$key]=$value
            else
                CONFIG_WARNINGS+=("Line $number ($(safe "$key")): $INVALID_REASON; default used")
            fi
        done <"$CONFIG_FILE"
    fi
    check_threshold_order
    for warning in ${CONFIG_WARNINGS[@]+"${CONFIG_WARNINGS[@]}"}; do
        warn "$warning"
        log_event "CONFIG warning: $warning"
    done
}

show_config() {
    local key
    section "Current policy"
    echo "File: $(safe "$CONFIG_FILE")"
    for key in "${CONFIG_KEYS[@]}"; do
        printf '  %-20s = %s\n' "$key" "${CFG[$key]}"
    done
}

# Write the settings held in memory back to the file. The new file is
# written beside the old one and then renamed, so it is never half written.
save_config() {
    local key temp
    mkdir -p -- "$(dirname -- "$CONFIG_FILE")" || return 1
    temp="$(mktemp "$CONFIG_FILE.XXXXXX")" || return 1
    {
        echo "# Smart File Organizer: permission policy and thresholds"
        echo "# Format: KEY=VALUE  (no spaces around =)"
        for key in "${CONFIG_KEYS[@]}"; do
            printf '%s=%s\n' "$key" "${CFG[$key]}"
        done
    } >"$temp" && chmod 644 -- "$temp" && mv -f -- "$temp" "$CONFIG_FILE"
}

change_setting() {
    local number key value i old
    section "Choose a setting to change"
    for i in "${!CONFIG_KEYS[@]}"; do
        key=${CONFIG_KEYS[$i]}
        printf '  %2d) %-20s = %s\n' "$((i + 1))" "$key" "${CFG[$key]}"
    done
    ask number "Setting number (0 to go back): "
    [ "$number" = 0 ] && return 0
    if ! [[ $number =~ ^[1-9][0-9]?$ ]] || (( number > ${#CONFIG_KEYS[@]} )); then
        err "Invalid setting number."; return 1
    fi
    key=${CONFIG_KEYS[$((number - 1))]}
    ask value "New value for $key: "
    if ! valid_value "$key" "$value"; then
        err "Rejected: $INVALID_REASON."; return 1
    fi
    [[ $key == *_PERMISSION ]] && value=${value: -3}
    old=${CFG[$key]}
    CFG[$key]=$value
    if (( CFG[SMALL_LIMIT_BYTES] >= CFG[LARGE_LIMIT_BYTES] || CFG[RECENT_DAYS] >= CFG[OLD_DAYS] )); then
        CFG[$key]=$old
        err "Rejected: the lower threshold must stay below the upper one."; return 1
    fi
    if save_config; then
        info "Saved: $key=$value"
        log_event "CONFIG changed $key from $old to $value"
        refresh_analysis
    else
        CFG[$key]=$old
        err "Could not save the configuration file."
    fi
}

restore_defaults() {
    local answer
    ask answer "Replace the configuration with the safe defaults? Type yes to confirm: "
    [ "$answer" = yes ] || { info "Cancelled."; return 0; }
    if [ -f "$CONFIG_FILE" ]; then
        cp -p -- "$CONFIG_FILE" "$CONFIG_FILE.bak" && info "Old file saved as $(safe "$CONFIG_FILE.bak")"
    fi
    set_default_config
    if save_config; then
        info "Default configuration written."
        log_event "CONFIG restored to defaults"
        refresh_analysis
    else
        err "Could not write the configuration file."
    fi
}

config_menu() {
    local choice
    while true; do
        section "Configuration Settings"
        echo "  1) Show current policy"
        echo "  2) Change a setting"
        echo "  3) Reload from file"
        echo "  4) Restore safe defaults"
        echo "  0) Back to main menu"
        ask choice "Choice: "
        case "$choice" in
            1) show_config ;;
            2) change_setting ;;
            3) load_config; refresh_analysis; info "Configuration reloaded." ;;
            4) restore_defaults ;;
            0) return 0 ;;
            *) err "Invalid choice." ;;
        esac
    done
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/config.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 10

**Testing:** Try changing DOCUMENT_PERMISSION to 777; it is rejected (case EC06).

**Explanation:** `valid_value` guards every setting. The file is parsed line by line and never executed.

## modules/scanner.sh

**File name:** `Smart-File-Organizer/modules/scanner.sh`

**Purpose:** Validate a directory, traverse it and collect metadata.

**Complete code:**

````bash
#!/usr/bin/env bash
# scanner.sh: walk a directory tree and collect metadata for each file.
#
# Results are stored in parallel arrays: element i of every F_ array
# describes the same file.

SCAN_ROOT=""
SCAN_TIME=""
NOW=0
DIR_COUNT=0
SPECIAL_COUNT=0
F_PATH=() F_NAME=() F_EXT=() F_PERM=() F_SIZE=() F_MTIME=() F_OWNER=() F_GROUP=()
F_LINKS=() F_MIME=() F_SHEBANG=() F_READABLE=()
F_CAT=() F_MISMATCH=() F_SIZECLASS=() F_AGECLASS=() F_REC=() F_STATUS=() F_REASON=()
SYMLINKS=()
SCAN_ERRORS=()

reset_scan_data() {
    SCAN_ROOT=""; DIR_COUNT=0; SPECIAL_COUNT=0
    F_PATH=() F_NAME=() F_EXT=() F_PERM=() F_SIZE=() F_MTIME=() F_OWNER=() F_GROUP=()
    F_LINKS=() F_MIME=() F_SHEBANG=() F_READABLE=()
    F_CAT=() F_MISMATCH=() F_SIZECLASS=() F_AGECLASS=() F_REC=() F_STATUS=() F_REASON=()
    SYMLINKS=() SCAN_ERRORS=()
}

# Clean up what the user typed and turn it into an absolute path.
# On success the result is left in RESOLVED_DIR.
resolve_directory() {
    local input=$1
    # Remove surrounding quotes (added when a folder is dragged into the terminal).
    if [[ $input == \'*\' || $input == \"*\" ]] && [ "${#input}" -ge 2 ]; then
        input=${input:1:${#input}-2}
    fi
    # "~" is not expanded inside read input, so do it here.
    # shellcheck disable=SC2088  # we are matching a literal "~/" typed by the user
    if [ "$input" = "~" ]; then input=$HOME
    elif [[ $input == "~/"* ]]; then input="$HOME/${input#??}"
    fi
    if [ -z "$input" ];  then err "No directory entered."; return 1; fi
    if [ ! -e "$input" ]; then err "Path does not exist: $(safe "$input")"; return 1; fi
    if [ ! -d "$input" ]; then err "Not a directory: $(safe "$input")"; return 1; fi
    if [ ! -r "$input" ] || [ ! -x "$input" ]; then
        err "Permission denied: you need read and execute permission on $(safe "$input")"; return 1
    fi
    IFS= read -r -d '' RESOLVED_DIR < <(realpath -z -e -- "$input") || { err "Cannot resolve the path."; return 1; }
}

# Does the file start with "#!"? Only the first two bytes are read.
has_shebang() {
    local first=""
    # -d '' stops at the first NUL byte, so large binary files are not read through.
    IFS= read -r -d '' -n 2 first 2>/dev/null <"$1"
    [ "$first" = '#!' ]
}

# Use the "file" command to detect the real content type of every file.
detect_mime_types() {
    local i total=${#F_PATH[@]} mimes=()
    [ "$total" -eq 0 ] && return 0
    printf '%s\0' "${F_PATH[@]}" >"$TMP_DIR/paths"
    # -b: no filename, -h: do not follow links. One output line per file.
    mapfile -t mimes < <(LC_ALL=C xargs -0 file -b -h --mime-type -- <"$TMP_DIR/paths" 2>/dev/null)
    for ((i = 0; i < total; i++)); do
        if [ "${#mimes[@]}" -eq "$total" ]; then
            F_MIME[i]=${mimes[i]}
        else
            F_MIME[i]=$(LC_ALL=C file -b -h --mime-type -- "${F_PATH[i]}" 2>/dev/null)
        fi
        [[ ${F_MIME[i]} == */* && ${F_MIME[i]} != *" "* ]] || F_MIME[i]=unknown
    done
}

# scan_directory PATH (PATH must already be resolved)
scan_directory() {
    local root=$1 type path perm size mtime owner group links name i
    reset_scan_data
    SCAN_ROOT=$root
    NOW=$(date +%s)
    SCAN_TIME=$(date '+%Y-%m-%d %H:%M:%S')

    # 1. Walk the tree. find does not follow symbolic links by default (-P).
    #    Names are separated by NUL bytes, the only byte a filename cannot hold.
    LC_ALL=C find -P "$root" -mindepth 1 -printf '%y\0%p\0' >"$TMP_DIR/list" 2>"$TMP_DIR/errors"
    : >"$TMP_DIR/files"
    while IFS= read -r -d '' type && IFS= read -r -d '' path; do
        case "$type" in
            f) printf '%s\0' "$path" >>"$TMP_DIR/files" ;;
            d) DIR_COUNT=$((DIR_COUNT + 1)) ;;
            l) SYMLINKS+=("$path") ;;
            *) SPECIAL_COUNT=$((SPECIAL_COUNT + 1)) ;;   # sockets, pipes, devices
        esac
    done <"$TMP_DIR/list"

    # 2. Read metadata with stat: mode, size, mtime, owner, group, link count, name.
    LC_ALL=C xargs -0 -r stat --printf='%a\0%s\0%Y\0%U\0%G\0%h\0%n\0' -- \
        <"$TMP_DIR/files" >"$TMP_DIR/meta" 2>>"$TMP_DIR/errors"
    while IFS= read -r -d '' perm && IFS= read -r -d '' size && IFS= read -r -d '' mtime &&
          IFS= read -r -d '' owner && IFS= read -r -d '' group && IFS= read -r -d '' links &&
          IFS= read -r -d '' path; do
        while [ "${#perm}" -lt 3 ]; do perm="0$perm"; done      # mode 0 -> 000
        name=${path##*/}
        i=${#F_PATH[@]}
        F_PATH[i]=$path; F_NAME[i]=$name; F_PERM[i]=$perm; F_SIZE[i]=$size
        F_MTIME[i]=$mtime; F_OWNER[i]=$owner; F_GROUP[i]=$group; F_LINKS[i]=$links
        # An extension needs at least one character before the dot (.bashrc has none).
        if [[ $name =~ ^.+\.([^.]+)$ ]]; then F_EXT[i]=${BASH_REMATCH[1],,}; else F_EXT[i]=""; fi
        if [ -r "$path" ]; then F_READABLE[i]=1; else F_READABLE[i]=0; fi
        F_SHEBANG[i]=0
        if [ "${F_READABLE[i]}" -eq 1 ] && has_shebang "$path"; then F_SHEBANG[i]=1; fi
    done <"$TMP_DIR/meta"

    mapfile -t SCAN_ERRORS <"$TMP_DIR/errors"

    # 3. Detect content types, then classify and audit each file.
    detect_mime_types
    refresh_analysis
    log_event "SCAN $root files=${#F_PATH[@]} dirs=$DIR_COUNT symlinks=${#SYMLINKS[@]} errors=${#SCAN_ERRORS[@]}"
}

# Recalculate categories and recommendations (also after a policy change).
refresh_analysis() {
    local i
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        categorize_file "$i"
        classify_size "$i"
        classify_age "$i"
        audit_file "$i"
    done
}

# Path of file i relative to the scanned directory, safe to print.
shown_path() { safe "${F_PATH[$1]#"${SCAN_ROOT%/}/"}"; }

show_scan_summary() {
    local line
    echo "Scanned directory : $(safe "$SCAN_ROOT")"
    echo "Scan time         : $SCAN_TIME"
    echo "Regular files     : ${#F_PATH[@]}"
    echo "Subdirectories    : $DIR_COUNT"
    echo "Symbolic links    : ${#SYMLINKS[@]} (listed only, never followed or changed)"
    echo "Other objects     : $SPECIAL_COUNT"
    echo "Access errors     : ${#SCAN_ERRORS[@]}"
    for line in ${SCAN_ERRORS[@]+"${SCAN_ERRORS[@]}"}; do
        echo "  ! $(safe "$line")"
    done
    [ "${#F_PATH[@]}" -eq 0 ] && echo "No regular files were found in this directory."
    return 0
}

show_file_metadata() {
    local i
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        human_size "${F_SIZE[i]}"
        echo
        echo "[$((i + 1))] $(safe "${F_NAME[i]}")"
        echo "    Path       : $(safe "${F_PATH[i]}")"
        echo "    Extension  : $(safe "${F_EXT[i]:-(none)}")"
        echo "    Type       : ${F_CAT[i]} (${F_MIME[i]})"
        echo "    Size       : ${F_SIZE[i]} bytes ($HUMAN)"
        echo "    Modified   : $(format_time "${F_MTIME[i]}")"
        echo "    Permission : ${F_PERM[i]} ($(perm_string "${F_PERM[i]}"))"
        echo "    Owner      : ${F_OWNER[i]}:${F_GROUP[i]}"
    done
}

scan_menu() {
    local input answer
    ask input "Enter the directory to scan (blank to go back): "
    [ -z "$input" ] && return 0
    resolve_directory "$input" || return 1
    info "Scanning..."
    scan_directory "$RESOLVED_DIR"
    section "Scan summary"
    show_scan_summary
    if [ "${#F_PATH[@]}" -gt 0 ]; then
        ask answer "Show details of every file? [y/N]: "
        [[ $answer == [yY] ]] && show_file_metadata
    fi
    return 0
}

# Menu options that need data call this first.
ensure_scan() {
    [ -n "$SCAN_ROOT" ] && return 0
    info "No directory has been scanned yet."
    scan_menu
    [ -n "$SCAN_ROOT" ]
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/scanner.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 1

**Testing:** Compare the count with `find test_files -type f | wc -l` (case TC01).

**Explanation:** `find` lists entries, `stat` reads inodes, `file` reads content types. NUL separators keep names intact.

## modules/categorizer.sh

**File name:** `Smart-File-Organizer/modules/categorizer.sh`

**Purpose:** Assign type categories.

**Complete code:**

````bash
#!/usr/bin/env bash
# categorizer.sh: put each file into a type category.
# The extension is checked first; the content type reported by "file"
# is used when the extension is missing or unknown, and to spot
# programs hiding behind a harmless-looking extension.

CATEGORIES=(Documents Images Videos Audio Scripts Archives Other)

category_from_extension() {
    case "$1" in
        pdf|doc|docx|txt|xls|xlsx|ppt|pptx) echo Documents ;;
        jpg|jpeg|png|gif|bmp|svg)           echo Images ;;
        mp4|mkv|avi|mov)                    echo Videos ;;
        mp3|wav|aac|flac)                   echo Audio ;;
        sh|py|c|cpp|h|js)                   echo Scripts ;;
        zip|tar|gz|rar)                     echo Archives ;;
        *)                                  echo "" ;;
    esac
}

category_from_content() {
    case "$1" in
        text/x-shellscript|text/x-script.python)          echo Scripts ;;
        image/*)                                          echo Images ;;
        video/*)                                          echo Videos ;;
        audio/*)                                          echo Audio ;;
        application/pdf|application/msword|application/vnd.ms-excel|application/vnd.ms-powerpoint|application/vnd.openxmlformats*|application/vnd.oasis*)
                                                          echo Documents ;;
        application/zip|application/x-tar|application/gzip|application/x-gzip|application/x-rar|application/vnd.rar)
                                                          echo Archives ;;
        *)                                                echo "" ;;
    esac
}

is_program_content() {
    case "$1" in
        text/x-shellscript|text/x-script.python|application/x-executable|application/x-pie-executable|application/x-sharedlib) return 0 ;;
        *) return 1 ;;
    esac
}

categorize_file() {
    local i=$1 category
    F_MISMATCH[i]=0
    category=$(category_from_extension "${F_EXT[i]}")
    if [ -n "$category" ]; then
        if [ "$category" != Scripts ] && is_program_content "${F_MIME[i]}"; then
            F_MISMATCH[i]=1
        fi
    elif [ "${F_SHEBANG[i]}" -eq 1 ]; then
        category=Scripts
    else
        category=$(category_from_content "${F_MIME[i]}")
        # Plain text is only trusted as a document when there is no extension.
        if [ -z "$category" ] && [ -z "${F_EXT[i]}" ] && [ "${F_MIME[i]}" = text/plain ]; then
            category=Documents
        fi
    fi
    F_CAT[i]=${category:-Other}
}

# Number of files in category $1, left in COUNT.
count_category() {
    local i
    COUNT=0
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        [ "${F_CAT[i]}" = "$1" ] && COUNT=$((COUNT + 1))
    done
}

show_category_summary() {
    local category
    printf '%-12s %s\n' "Category" "Files"
    for category in "${CATEGORIES[@]}"; do
        count_category "$category"
        printf '%-12s %d\n' "$category" "$COUNT"
    done
    printf '%-12s %d\n' "TOTAL" "${#F_PATH[@]}"
}

list_category() {
    local i found=0
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        [ "${F_CAT[i]}" = "$1" ] || continue
        found=1
        printf '  %-28s %s' "${F_MIME[i]}" "$(shown_path "$i")"
        [ "${F_MISMATCH[i]}" -eq 1 ] && printf '   <-- content looks like a program'
        echo
    done
    [ "$found" -eq 0 ] && echo "  (no files)"
    return 0
}

category_menu() {
    local choice i
    section "File categories"
    show_category_summary
    while true; do
        echo
        for i in "${!CATEGORIES[@]}"; do echo "  $((i + 1))) List ${CATEGORIES[$i]}"; done
        echo "  0) Back to main menu"
        ask choice "Choice: "
        case "$choice" in
            [1-7]) section "${CATEGORIES[$((choice - 1))]}"; list_category "${CATEGORIES[$((choice - 1))]}" ;;
            0) return 0 ;;
            *) err "Invalid choice." ;;
        esac
    done
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/categorizer.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 2

**Testing:** scripts/runme appears under Scripts (case TC02).

**Explanation:** Extension first, content second. A program hiding behind another extension is flagged.

## modules/size_analyzer.sh

**File name:** `Smart-File-Organizer/modules/size_analyzer.sh`

**Purpose:** Size groups, totals and rankings.

**Complete code:**

````bash
#!/usr/bin/env bash
# size_analyzer.sh: group files by size. All comparisons are in bytes,
# so KB and MB are never mixed. 1 MB here means 1048576 bytes.

classify_size() {
    local i=$1
    if   (( F_SIZE[i] <  CFG[SMALL_LIMIT_BYTES] )); then F_SIZECLASS[i]=Small
    elif (( F_SIZE[i] <= CFG[LARGE_LIMIT_BYTES] )); then F_SIZECLASS[i]=Medium
    else F_SIZECLASS[i]=Large
    fi
}

# print_ranked "sort options": list the first TOP_N files ordered by size.
print_ranked() {
    local size i
    while read -r size i; do
        human_size "$size"
        printf '  %12s  (%s bytes)  %s\n' "$HUMAN" "$size" "$(shown_path "$i")"
    done < <(for i in "${!F_PATH[@]}"; do echo "${F_SIZE[$i]} $i"; done |
             sort "$1" -k2,2n | head -n "${CFG[TOP_N]}")
}

show_size_analysis() {
    local i total=0 small=0 medium=0 large=0 usage small_h large_h
    section "File size analysis"
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        total=$((total + F_SIZE[i]))
        case "${F_SIZECLASS[i]}" in
            Small) small=$((small + 1)) ;;
            Medium) medium=$((medium + 1)) ;;
            Large) large=$((large + 1)) ;;
        esac
    done
    human_size "${CFG[SMALL_LIMIT_BYTES]}"; small_h=$HUMAN
    human_size "${CFG[LARGE_LIMIT_BYTES]}"; large_h=$HUMAN
    human_size "$total"
    usage=$(du -sh -- "$SCAN_ROOT" 2>/dev/null | awk -F'\t' 'NR==1 {print $1}')
    echo "Total files           : ${#F_PATH[@]}"
    echo "Total size of files   : $total bytes ($HUMAN)"
    echo "Disk space used (du)  : ${usage:-unavailable}"
    echo "Small  (< $small_h)     : $small"
    echo "Medium ($small_h to $large_h) : $medium"
    echo "Large  (> $large_h)   : $large"
    [ "${#F_PATH[@]}" -eq 0 ] && return 0
    section "Largest files"
    print_ranked -k1,1nr
    section "Smallest files"
    print_ranked -k1,1n
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/size_analyzer.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 3

**Testing:** Boundary files in case TC03.

**Explanation:** All arithmetic is in bytes. `du` shows disk usage, which is smaller than file size for sparse files.

## modules/age_analyzer.sh

**File name:** `Smart-File-Organizer/modules/age_analyzer.sh`

**Purpose:** Age groups and oldest or newest files.

**Complete code:**

````bash
#!/usr/bin/env bash
# age_analyzer.sh: group files by the time since their last modification.

SECONDS_PER_DAY=86400

# A timestamp is usable if it is a whole number that is not in the future
# (60 seconds of tolerance for files created during the scan).
valid_time() {
    [[ $1 =~ ^[0-9]+$ ]] && (( $1 <= NOW + 60 ))
}

classify_age() {
    local i=$1 age
    if ! valid_time "${F_MTIME[i]}"; then F_AGECLASS[i]=Unknown; return; fi
    age=$((NOW - F_MTIME[i]))
    if   (( age <= CFG[RECENT_DAYS] * SECONDS_PER_DAY )); then F_AGECLASS[i]=Recent
    elif (( age <= CFG[OLD_DAYS] * SECONDS_PER_DAY ));    then F_AGECLASS[i]=Older
    else F_AGECLASS[i]="Very Old"
    fi
}

format_time() {
    if [[ $1 =~ ^[0-9]+$ ]]; then printf '%(%Y-%m-%d %H:%M)T' "$1"; else printf 'unavailable'; fi
}

# print_by_age "sort options": list the first TOP_N files ordered by time.
print_by_age() {
    local mtime i days
    while read -r mtime i; do
        days=$(( (NOW - mtime) / SECONDS_PER_DAY ))
        (( days < 0 )) && days=0
        printf '  %s  %5d days  %s\n' "$(format_time "$mtime")" "$days" "$(shown_path "$i")"
    done < <(for i in "${!F_PATH[@]}"; do
                 [ "${F_AGECLASS[$i]}" != Unknown ] && echo "${F_MTIME[$i]} $i"
             done | sort "$1" -k2,2n | head -n "${CFG[TOP_N]}")
}

show_age_analysis() {
    local i recent=0 older=0 very=0 unknown=0
    section "File age analysis (by last modification time)"
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        case "${F_AGECLASS[i]}" in
            Recent) recent=$((recent + 1)) ;;
            Older) older=$((older + 1)) ;;
            "Very Old") very=$((very + 1)) ;;
            *) unknown=$((unknown + 1)) ;;
        esac
    done
    echo "Recent   (within ${CFG[RECENT_DAYS]} days)        : $recent"
    echo "Older    (${CFG[RECENT_DAYS]} to ${CFG[OLD_DAYS]} days)          : $older"
    echo "Very Old (more than ${CFG[OLD_DAYS]} days)   : $very"
    echo "Unknown  (future or unreadable time) : $unknown"
    [ "${#F_PATH[@]}" -eq 0 ] && return 0
    section "Oldest files"
    print_by_age -k1,1n
    section "Most recently modified files"
    print_by_age -k1,1nr
    if [ "$unknown" -gt 0 ]; then
        section "Files with unknown age"
        for ((i = 0; i < ${#F_PATH[@]}; i++)); do
            [ "${F_AGECLASS[i]}" = Unknown ] && echo "  $(format_time "${F_MTIME[i]}")  $(shown_path "$i")"
        done
    fi
    return 0
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/age_analyzer.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 4

**Testing:** Use `touch -d "40 days ago" FILE` and rescan.

**Explanation:** Age is current time minus modification time. Future times are reported as unknown.

## modules/permissions.sh

**File name:** `Smart-File-Organizer/modules/permissions.sh`

**Purpose:** Interpret modes and recommend permissions.

**Complete code:**

````bash
#!/usr/bin/env bash
# permissions.sh: understand Linux modes and compare them with the policy.
#
# A mode such as 640 is three octal digits: owner, group, others.
# Each digit is the sum of read (4), write (2) and execute (1).
# A fourth leading digit holds setuid (4), setgid (2) and sticky (1).

base_mode()        { printf '%s' "${1: -3}"; }
has_special_bits() { [ "${#1}" -gt 3 ]; }

# Is the "others may write" bit (octal 002) set?
is_world_writable() { local m=${1: -3}; (( 8#$m & 8#002 )); }

# 644 -> rw-r--r--
perm_string() {
    local mode=${1: -3} digit out="" k
    for ((k = 0; k < 3; k++)); do
        digit=${mode:k:1}
        if (( digit & 4 )); then out+=r; else out+=-; fi
        if (( digit & 2 )); then out+=w; else out+=-; fi
        if (( digit & 1 )); then out+=x; else out+=-; fi
    done
    printf '%s' "$out"
}

describe_digit() {
    local digit=$1 words=()
    (( digit & 4 )) && words+=(read)
    (( digit & 2 )) && words+=(write)
    (( digit & 1 )) && words+=(execute)
    if [ "${#words[@]}" -eq 0 ]; then printf 'no access'; else printf '%s' "${words[*]}"; fi
}

explain_mode() {
    local mode=${1: -3}
    echo "    owner : $(describe_digit "${mode:0:1}")"
    echo "    group : $(describe_digit "${mode:1:1}")"
    echo "    others: $(describe_digit "${mode:2:1}")"
}

# Private files are recognised by name pattern or by a folder called "private".
is_private() {
    local i=$1 pattern patterns relative lower
    lower=${F_NAME[i],,}
    IFS=',' read -r -a patterns <<<"${CFG[PRIVATE_PATTERNS]}"
    for pattern in "${patterns[@]}"; do
        # The pattern is left unquoted on purpose so that * works as a wildcard.
        # shellcheck disable=SC2053
        [[ -n $pattern && $lower == ${pattern,,} ]] && return 0
    done
    relative="/${F_PATH[i]#"${SCAN_ROOT%/}/"}"
    [[ ${relative%/*}/ == */private/* ]]
}

# policy_for i: choose the recommended mode for file i.
# Sets POLICY (empty when no safe recommendation exists) and WHY.
policy_for() {
    local i=$1 mode
    mode=$(base_mode "${F_PERM[i]}")
    POLICY=""
    if is_private "$i"; then
        POLICY=${CFG[PRIVATE_PERMISSION]}
        WHY="private file: only the owner should have access"
        # A private script the owner already runs keeps its execute bit.
        if [ "${F_SHEBANG[i]}" -eq 1 ] && (( 8#$mode & 8#100 )); then
            printf -v POLICY '%03o' $(( 8#$POLICY | 8#100 ))
        fi
        return
    fi
    if [ "${F_MISMATCH[i]}" -eq 1 ]; then
        WHY="content looks like a program but the extension does not; review manually"; return
    fi
    case "${F_CAT[i]}" in
        Documents) POLICY=${CFG[DOCUMENT_PERMISSION]}; WHY="document policy" ;;
        Images)    POLICY=${CFG[IMAGE_PERMISSION]};    WHY="image policy" ;;
        Videos)    POLICY=${CFG[VIDEO_PERMISSION]};    WHY="video policy" ;;
        Audio)     POLICY=${CFG[AUDIO_PERMISSION]};    WHY="audio policy" ;;
        Archives)  POLICY=${CFG[ARCHIVE_PERMISSION]};  WHY="archive policy" ;;
        Scripts)
            # File type is not the same as intent to execute.
            if [[ ${F_EXT[i]} == @(c|cpp|h) ]]; then
                POLICY=${CFG[SOURCE_PERMISSION]}; WHY="source code is compiled, not executed"
            elif [ "${F_SHEBANG[i]}" -eq 1 ]; then
                POLICY=${CFG[SCRIPT_PERMISSION]}; WHY="script with a #! line: meant to be executed"
            elif [ "${F_READABLE[i]}" -eq 0 ]; then
                WHY="content cannot be read, so intent to execute is unknown"
            elif (( 8#$mode & 8#100 )); then
                WHY="executable but has no #! line; confirm whether it should run"
            else
                POLICY=${CFG[SOURCE_PERMISSION]}; WHY="no #! line and not executable: treated as source"
            fi ;;
        *)  WHY="unknown file type: no automatic profile" ;;
    esac
}

# Give file i a status:
#   COMPLIANT        matches the policy
#   WORLD-WRITABLE   others may write to it
#   PERMISSIVE       has permission bits the policy does not give
#   RESTRICTIVE      only lacks bits the policy gives (not a security risk)
#   UNCERTAIN        no safe recommendation
audit_file() {
    local i=$1 mode
    mode=$(base_mode "${F_PERM[i]}")
    policy_for "$i"
    F_REC[i]=$POLICY
    F_REASON[i]=$WHY
    if is_world_writable "$mode"; then
        F_STATUS[i]=WORLD-WRITABLE
        # With no policy, the only safe suggestion is to remove others-write.
        [ -z "$POLICY" ] && printf -v "F_REC[$i]" '%03o' $(( 8#$mode & ~8#002 & 8#777 ))
    elif [ -z "$POLICY" ]; then
        F_STATUS[i]=UNCERTAIN
    elif [ "$mode" = "$POLICY" ]; then
        F_STATUS[i]=COMPLIANT
    elif (( 8#$mode & ~8#$POLICY & 8#777 )); then
        F_STATUS[i]=PERMISSIVE
    else
        F_STATUS[i]=RESTRICTIVE
    fi
}

# Number of files with status $1, left in COUNT.
count_status() {
    local i
    COUNT=0
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        [ "${F_STATUS[i]}" = "$1" ] && COUNT=$((COUNT + 1))
    done
}

show_permission_summary() {
    local status
    section "Permission audit summary"
    for status in COMPLIANT WORLD-WRITABLE PERMISSIVE RESTRICTIVE UNCERTAIN; do
        count_status "$status"
        printf '  %-16s %d\n' "$status" "$COUNT"
    done
    printf '  %-16s %d\n' TOTAL "${#F_PATH[@]}"
}

# show_permission_table all|mismatch
show_permission_table() {
    local i flag rows=0
    printf '%-5s %-5s %-10s %-5s %-15s %s\n' "#" MODE SYMBOLIC WANT STATUS FILE
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        [ "$1" = mismatch ] && [ "${F_STATUS[i]}" = COMPLIANT ] && continue
        flag=""
        has_special_bits "${F_PERM[i]}" && flag=" [special bits]"
        printf '%-5s %-5s %-10s %-5s %-15s %s%s\n' "$((i + 1))" "${F_PERM[i]}" \
            "$(perm_string "${F_PERM[i]}")" "${F_REC[i]:--}" "${F_STATUS[i]}" "$(shown_path "$i")" "$flag"
        rows=$((rows + 1))
    done
    [ "$rows" -eq 0 ] && echo "  (nothing to show)"
    return 0
}

show_permission_help() {
    cat <<'HELP'
read (r=4)    view a file's contents; for a directory, list names
write (w=2)   change a file's contents; for a directory, add or remove entries
execute (x=1) run a file as a program; for a directory, enter it
Digits are in the order owner, group, others.
  644 rw-r--r--   owner reads and writes, everyone else reads
  755 rwxr-xr-x   owner has full access, everyone else reads and executes
  600 rw-------   only the owner can read and write
  700 rwx------   only the owner can read, write and execute
  777 rwxrwxrwx   everyone can do everything (unsafe)
HELP
}

explain_file() {
    local number i
    ask number "File number from the table: "
    if ! [[ $number =~ ^[1-9][0-9]{0,8}$ ]] || (( number > ${#F_PATH[@]} )); then
        err "Invalid file number."; return 1
    fi
    i=$((number - 1))
    echo "File        : $(shown_path "$i")"
    echo "Owner/group : ${F_OWNER[i]}:${F_GROUP[i]}"
    echo "Current     : ${F_PERM[i]} ($(perm_string "${F_PERM[i]}"))"
    explain_mode "${F_PERM[i]}"
    echo "Recommended : ${F_REC[i]:-none}"
    echo "Status      : ${F_STATUS[i]}"
    echo "Reason      : ${F_REASON[i]}"
    [ "${F_STATUS[i]}" != COMPLIANT ] && echo "Risk        : $(risk_text "$i")"
    return 0
}

permission_menu() {
    local choice
    show_permission_summary
    while true; do
        echo
        echo "  1) Show all files"
        echo "  2) Show only files that differ from the policy"
        echo "  3) Explain one file"
        echo "  4) Explain read, write and execute"
        echo "  0) Back to main menu"
        ask choice "Choice: "
        case "$choice" in
            1) show_permission_table all ;;
            2) show_permission_table mismatch ;;
            3) explain_file ;;
            4) show_permission_help ;;
            0) return 0 ;;
            *) err "Invalid choice." ;;
        esac
    done
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/permissions.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 5

**Testing:** Case TC04 and EC07.

**Explanation:** `policy_for` applies private, disguised, category and script rules. `audit_file` assigns the status using bit operations.

## modules/security_audit.sh

**File name:** `Smart-File-Organizer/modules/security_audit.sh`

**Purpose:** Report insecure or doubtful permissions without changing anything.

**Complete code:**

````bash
#!/usr/bin/env bash
# security_audit.sh: report insecure or doubtful permissions.
# This module only reads. It never changes a file.

# Why does the status of file i matter?
risk_text() {
    local i=$1
    case "${F_STATUS[i]}" in
        WORLD-WRITABLE)
            if [ "${F_CAT[i]}" = Scripts ]; then
                echo "any user who can reach this script can change the code that later gets run"
            else
                echo "any user who can reach this file can alter or empty its contents"
            fi ;;
        PERMISSIVE)  echo "grants more access than the policy needs" ;;
        RESTRICTIVE) echo "not a security risk; it is only stricter than the policy" ;;
        UNCERTAIN)   echo "not proven unsafe; a person should decide" ;;
        *)           echo "none found" ;;
    esac
}

suggested_action() {
    local i=$1 quoted
    printf -v quoted '%q' "${F_PATH[i]}"
    if has_special_bits "${F_PERM[i]}"; then
        echo "review the special bits by hand; this tool will not change them"
    elif [ "${F_LINKS[i]}" -gt 1 ]; then
        echo "file has ${F_LINKS[i]} hard links; check the other names before changing it"
    elif [ "${F_STATUS[i]}" = RESTRICTIVE ]; then
        echo "no action needed unless more access is wanted"
    elif [ -z "${F_REC[i]}" ]; then
        echo "inspect the file and decide who needs access"
    else
        echo "chmod ${F_REC[i]} -- $quoted"
    fi
}

print_finding() {
    local i=$1
    echo "  File        : $(safe "${F_PATH[i]}")"
    echo "  Current     : ${F_PERM[i]} ($(perm_string "${F_PERM[i]}"))"
    echo "  Recommended : ${F_REC[i]:-unknown}"
    echo "  Reason      : $(risk_text "$i") [${F_REASON[i]}]"
    echo "  Action      : $(safe "$(suggested_action "$i")")"
    echo
}

# list_findings STATUS "title"
list_findings() {
    local i
    count_status "$1"
    section "$2: $COUNT"
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        [ "${F_STATUS[i]}" = "$1" ] && print_finding "$i"
    done
    return 0
}

list_special_and_mismatch() {
    local i found=0
    section "Special bits (setuid, setgid, sticky) and disguised programs"
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        if has_special_bits "${F_PERM[i]}"; then
            echo "  ${F_PERM[i]}  $(shown_path "$i"): special bits set; confirm they are intended"; found=1
        fi
        if [ "${F_MISMATCH[i]}" -eq 1 ]; then
            echo "  ${F_PERM[i]}  $(shown_path "$i"): content is ${F_MIME[i]} despite its extension"; found=1
        fi
    done
    [ "$found" -eq 0 ] && echo "  none"
    return 0
}

list_unaudited() {
    local i line found=0
    section "Items that could not be fully audited"
    for line in ${SCAN_ERRORS[@]+"${SCAN_ERRORS[@]}"}; do
        echo "  $(safe "$line")"; found=1
    done
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        if [ "${F_READABLE[i]}" -eq 0 ]; then
            echo "  $(shown_path "$i"): mode ${F_PERM[i]} read, but contents cannot be inspected"; found=1
        fi
    done
    [ "$found" -eq 0 ] && echo "  none"
    return 0
}

show_full_security_audit() {
    list_findings WORLD-WRITABLE "WORLD-WRITABLE FILES (highest priority)"
    list_findings PERMISSIVE "Overly permissive compared with policy"
    list_findings UNCERTAIN "Recommendation uncertain"
    list_findings RESTRICTIVE "Policy differences that are not security risks"
    list_special_and_mismatch
    list_unaudited
}

show_world_writable() {
    local answer
    list_findings WORLD-WRITABLE "World-writable files"
    if [ "$COUNT" -eq 0 ]; then echo "No world-writable regular files were found."; fi
    ask answer "Show the full security audit? [y/N]: "
    [[ $answer == [yY] ]] && show_full_security_audit
    return 0
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/security_audit.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 6

**Testing:** Create a 777 file and confirm it is listed.

**Explanation:** Each finding shows path, mode, recommendation, reason and action.

## modules/permission_manager.sh

**File name:** `Smart-File-Organizer/modules/permission_manager.sh`

**Purpose:** Plan, preview, confirm, apply and verify changes.

**Complete code:**

````bash
#!/usr/bin/env bash
# permission_manager.sh: the only module that changes permissions.
# Order of work: plan -> preview -> confirm -> chmod -> verify -> record.

PLAN_INDEX=() PLAN_MODE=() PLAN_SKIPPED=()
CHANGES_OK=()     # successful operations in this session
CHANGES_FAILED=() # failed or skipped operations in this session

# Refuse to change anything when the selected directory is a system area.
is_protected_root() {
    case "$1" in
        /|/home|/tmp) return 0 ;;
        /bin|/boot|/dev|/etc|/lib*|/proc|/root|/run|/sbin|/sys|/usr|/var) return 0 ;;
        /bin/*|/boot/*|/dev/*|/etc/*|/proc/*|/run/*|/sbin/*|/sys/*|/usr/*) return 0 ;;
    esac
    [ "$1" = "$(realpath -m -- "${HOME:-/nonexistent}")" ]
}

record_success() { CHANGES_OK+=("$1");     log_event "CHMOD OK $1"; echo "  [OK]     $(safe "$1")"; }
record_failure() { CHANGES_FAILED+=("$1"); log_event "CHMOD FAILED $1"; echo "  [FAILED] $(safe "$1")"; }

# target_mode i scope: the mode file i would get, left in TARGET.
#   tighten : only remove bits (current AND recommended)
#   full    : exactly the recommended mode, which may add bits
#   world   : only remove others-write
target_mode() {
    local i=$1 mode
    mode=$(base_mode "${F_PERM[i]}")
    TARGET=$mode
    case "$2" in
        tighten) [ -n "${F_REC[i]}" ] && printf -v TARGET '%03o' $(( 8#$mode & 8#${F_REC[i]} )) ;;
        full)    [ -n "${F_REC[i]}" ] && TARGET=${F_REC[i]} ;;
        world)   printf -v TARGET '%03o' $(( 8#$mode & ~8#002 & 8#777 )) ;;
    esac
}

build_plan() {
    local scope=$1 i
    PLAN_INDEX=() PLAN_MODE=() PLAN_SKIPPED=()
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        target_mode "$i" "$scope"
        [ "$TARGET" = "$(base_mode "${F_PERM[i]}")" ] && continue
        if has_special_bits "${F_PERM[i]}"; then
            PLAN_SKIPPED+=("$(shown_path "$i"): has special bits (${F_PERM[i]})")
        elif [ "${F_LINKS[i]}" -gt 1 ]; then
            PLAN_SKIPPED+=("$(shown_path "$i"): has ${F_LINKS[i]} hard links, one may be outside this folder")
        else
            PLAN_INDEX+=("$i"); PLAN_MODE+=("$TARGET")
        fi
    done
}

show_plan() {
    local n i old new note line
    section "Proposed changes: ${#PLAN_INDEX[@]}"
    for n in "${!PLAN_INDEX[@]}"; do
        i=${PLAN_INDEX[$n]}; old=$(base_mode "${F_PERM[i]}"); new=${PLAN_MODE[$n]}
        note=""
        (( 8#$new & ~8#$old & 8#777 )) && note="  (ADDS permissions)"
        printf '  %3d) %s -> %s  %s%s\n' "$((n + 1))" "$old" "$new" "$(shown_path "$i")" "$note"
        echo "       reason: ${F_REASON[i]}"
    done
    if [ "${#PLAN_SKIPPED[@]}" -gt 0 ]; then
        section "Left unchanged for safety: ${#PLAN_SKIPPED[@]}"
        for line in "${PLAN_SKIPPED[@]}"; do echo "  $line"; done
    fi
}

# Keep only the plan entries whose numbers the user types.
select_from_plan() {
    local reply token tokens index=() mode=() seen=" "
    ask reply "Numbers to change, separated by spaces or commas (blank to cancel): "
    IFS=', ' read -r -a tokens <<<"$reply"
    [ "${#tokens[@]}" -eq 0 ] && return 1
    for token in "${tokens[@]}"; do
        [ -z "$token" ] && continue
        if ! [[ $token =~ ^[1-9][0-9]{0,8}$ ]] || (( token > ${#PLAN_INDEX[@]} )); then
            err "Invalid number: $(safe "$token"). Nothing was selected."; return 1
        fi
        [[ $seen == *" $token "* ]] && continue
        seen+="$token "
        index+=("${PLAN_INDEX[$((token - 1))]}"); mode+=("${PLAN_MODE[$((token - 1))]}")
    done
    [ "${#index[@]}" -eq 0 ] && return 1
    PLAN_INDEX=("${index[@]}"); PLAN_MODE=("${mode[@]}")
    PLAN_SKIPPED=()
}

# Change one file, with safety checks made again just before chmod.
apply_one() {
    local i=$1 new=$2 path old parent now_mode now_links message label
    path=${F_PATH[i]}; old=${F_PERM[i]}
    label="$old -> $new $path"

    if [ -L "$path" ]; then record_failure "$label (now a symbolic link; not followed)"; return 1; fi
    if [ ! -f "$path" ]; then record_failure "$label (file no longer exists or is not accessible)"; return 1; fi
    # The real parent folder must still be inside the selected directory.
    parent=""
    IFS= read -r -d '' parent < <(realpath -z -e -- "${path%/*}/" 2>/dev/null)
    if [[ "${parent%/}/" != "${SCAN_ROOT%/}/"* ]]; then
        record_failure "$label (outside the selected directory)"; return 1
    fi
    read -r now_mode now_links < <(stat -c '%a %h' -- "$path" 2>/dev/null)
    while [ "${#now_mode}" -lt 3 ]; do now_mode="0$now_mode"; done
    if [ "$now_mode" != "$old" ] || [ "$now_links" != "${F_LINKS[i]}" ]; then
        record_failure "$label (file changed after the preview; scan again)"; return 1
    fi

    if ! message=$(LC_ALL=C chmod -- "$new" "$path" 2>&1); then
        record_failure "$label (chmod error: ${message})"; return 1
    fi
    # Verify with stat that the change really happened.
    now_mode=$(stat -c '%a' -- "$path" 2>/dev/null)
    while [ "${#now_mode}" -lt 3 ]; do now_mode="0$now_mode"; done
    if [ "$now_mode" != "$new" ]; then
        record_failure "$label (verification failed: mode is $now_mode)"; return 1
    fi
    record_success "$label (verified)"
}

execute_plan() {
    local n ok=0 failed=0 line
    section "Applying changes"
    for line in ${PLAN_SKIPPED[@]+"${PLAN_SKIPPED[@]}"}; do
        CHANGES_FAILED+=("skipped $line"); log_event "CHMOD SKIPPED $line"
    done
    for n in "${!PLAN_INDEX[@]}"; do
        if apply_one "${PLAN_INDEX[$n]}" "${PLAN_MODE[$n]}"; then ok=$((ok + 1)); else failed=$((failed + 1)); fi
    done
    echo "Succeeded: $ok   Failed: $failed"
}

apply_menu() {
    local choice scope action answer n
    if is_protected_root "$SCAN_ROOT"; then
        err "For safety, permissions cannot be changed in $(safe "$SCAN_ROOT"). Select a project or test folder."
        log_event "APPLY refused for protected directory $SCAN_ROOT"
        return 1
    fi
    info "Rescanning so that the preview uses current permissions..."
    scan_directory "$SCAN_ROOT"

    section "Apply Permission Profiles"
    echo "  1) Tighten only: remove permissions beyond the policy (safest)"
    echo "  2) Full policy: set the recommended mode (may add permissions)"
    echo "  3) World-writable files only: remove others-write"
    echo "  4) Choose individual files (full policy)"
    echo "  0) Back to main menu"
    ask choice "Choice: "
    case "$choice" in
        1) scope=tighten ;;
        2|4) scope=full ;;
        3) scope=world ;;
        0) return 0 ;;
        *) err "Invalid choice."; return 1 ;;
    esac

    build_plan "$scope"
    show_plan
    if [ "${#PLAN_INDEX[@]}" -eq 0 ]; then info "No changes are needed or allowed."; return 0; fi
    if [ "$choice" = 4 ]; then
        select_from_plan || { info "Cancelled. Nothing was changed."; return 0; }
        show_plan
    fi

    echo
    echo "  1) Dry run (show the commands only)"
    echo "  2) Apply these changes"
    echo "  0) Cancel"
    ask action "Choice: "
    case "$action" in
        1)  section "Dry run: no file is modified"
            for n in "${!PLAN_INDEX[@]}"; do
                echo "  would run: chmod ${PLAN_MODE[$n]} -- $(shown_path "${PLAN_INDEX[$n]}")"
            done
            log_event "DRY-RUN previewed ${#PLAN_INDEX[@]} change(s) in $SCAN_ROOT" ;;
        2)  if [ "$DRY_RUN" -eq 1 ]; then
                err "Started with --dry-run, so applying is disabled."; return 1
            fi
            ask answer "Apply ${#PLAN_INDEX[@]} change(s)? Type yes to confirm: "
            if [ "$answer" != yes ]; then
                info "Cancelled. Nothing was changed."; log_event "APPLY cancelled by user"; return 0
            fi
            execute_plan
            scan_directory "$SCAN_ROOT" ;;
        0)  info "Cancelled. Nothing was changed." ;;
        *)  err "Invalid choice. Nothing was changed." ;;
    esac
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/permission_manager.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu option 7

**Testing:** Cases TC05, EC04, EC08, EC11.

**Explanation:** `build_plan` selects changes. `apply_one` rechecks the file, runs chmod and verifies with stat.

## modules/report_generator.sh

**File name:** `Smart-File-Organizer/modules/report_generator.sh`

**Purpose:** Write seven reports and show old ones.

**Complete code:**

````bash
#!/usr/bin/env bash
# report_generator.sh: write reports from the current scan results.
# Every run gets its own time-stamped folder, so nothing is overwritten.

# Create a new folder for this run; the path is left in RUN_DIR.
new_run_directory() {
    local stamp candidate n=1
    stamp=$(date +%Y%m%d_%H%M%S)
    candidate="$REPORTS_DIR/run_$stamp"
    mkdir -p -- "$REPORTS_DIR" || return 1
    # mkdir without -p fails if the folder exists, so add a counter.
    until mkdir -- "$candidate" 2>/dev/null; do
        n=$((n + 1))
        [ "$n" -gt 1000 ] && return 1
        candidate="$REPORTS_DIR/run_${stamp}_$n"
    done
    RUN_DIR=$candidate
}

report_header() {
    heading "$1"
    echo "Report generated    : $(date '+%Y-%m-%d %H:%M:%S')"
    echo "Scanned directory   : $(safe "$SCAN_ROOT")"
    echo "Scan time           : $SCAN_TIME"
    echo "Total files scanned : ${#F_PATH[@]}"
    echo "Total subdirectories: $DIR_COUNT"
}

# Quote one CSV field. Quotes are doubled. A leading = + - @ gets an
# apostrophe so a spreadsheet does not treat a filename as a formula.
csv_field() {
    local value=$1
    [[ $value == [=+@-]* ]] && value="'$value"
    printf '"%s"' "${value//\"/\"\"}"
}

csv_row() {
    local first=1 field
    for field in "$@"; do
        [ "$first" -eq 1 ] || printf ','
        csv_field "$field"
        first=0
    done
    printf '\n'
}

write_scan_report() {
    local link
    report_header "SCAN REPORT"
    section "Summary"
    show_scan_summary
    section "Category counts"
    show_category_summary
    section "Symbolic links (not followed)"
    for link in ${SYMLINKS[@]+"${SYMLINKS[@]}"}; do echo "  $(safe "$link")"; done
    [ "${#SYMLINKS[@]}" -eq 0 ] && echo "  none"
    section "File details"
    show_file_metadata
}

write_category_csv() {
    local i category now
    now=$(date '+%Y-%m-%d %H:%M:%S')
    csv_row record generated_at scanned_directory category count file_path extension mime_type \
            size_bytes size_class age_class permission recommended status
    for category in "${CATEGORIES[@]}"; do
        count_category "$category"
        csv_row SUMMARY "$now" "$SCAN_ROOT" "$category" "$COUNT" "" "" "" "" "" "" "" "" ""
    done
    for ((i = 0; i < ${#F_PATH[@]}; i++)); do
        csv_row FILE "$now" "$SCAN_ROOT" "${F_CAT[i]}" "" "${F_PATH[i]}" "${F_EXT[i]}" "${F_MIME[i]}" \
                "${F_SIZE[i]}" "${F_SIZECLASS[i]}" "${F_AGECLASS[i]}" "${F_PERM[i]}" "${F_REC[i]}" "${F_STATUS[i]}"
    done
}

write_size_report() { report_header "SIZE ANALYSIS"; show_size_analysis; }
write_age_report()  { report_header "AGE ANALYSIS";  show_age_analysis; }

list_changes() {
    local line
    section "Successful permission changes (this session): ${#CHANGES_OK[@]}"
    for line in ${CHANGES_OK[@]+"${CHANGES_OK[@]}"}; do echo "  $(safe "$line")"; done
    section "Failed or skipped changes (this session): ${#CHANGES_FAILED[@]}"
    for line in ${CHANGES_FAILED[@]+"${CHANGES_FAILED[@]}"}; do echo "  $(safe "$line")"; done
}

write_permission_report() {
    report_header "PERMISSION REPORT"
    show_config
    show_permission_summary
    section "Current and recommended permissions"
    show_permission_table all
    section "Permission mismatches"
    show_permission_table mismatch
    list_changes
}

write_security_report() {
    report_header "SECURITY AUDIT REPORT"
    show_permission_summary
    show_full_security_audit
    section "Note"
    echo "A difference from policy is not automatically a vulnerability. Real access"
    echo "also depends on the permissions of parent directories, ACLs and mount options."
}

write_audit_log() {
    report_header "AUDIT LOG"
    list_changes
    section "Complete operation log"
    cat -- "$LOG_FILE"
}

generate_reports() {
    local entry name writer failed=0
    if ! new_run_directory; then err "Cannot create a report folder in $(safe "$REPORTS_DIR")"; return 1; fi
    log_event "REPORT generating in $RUN_DIR for $SCAN_ROOT"
    for entry in scan_report.txt:write_scan_report category_report.csv:write_category_csv \
                 size_analysis.txt:write_size_report age_analysis.txt:write_age_report \
                 permission_report.txt:write_permission_report security_audit.txt:write_security_report \
                 audit_log.txt:write_audit_log; do
        name=${entry%%:*}; writer=${entry#*:}
        if "$writer" >"$RUN_DIR/$name"; then
            echo "  created $name"
        else
            err "Failed to write $name"; failed=1
        fi
    done
    [ "$failed" -eq 0 ] && info "Reports saved in: $(safe "$RUN_DIR")"
    return "$failed"
}

view_reports_menu() {
    local runs=() files=() n choice run
    shopt -s nullglob
    runs=("$REPORTS_DIR"/run_*)
    shopt -u nullglob
    if [ "${#runs[@]}" -eq 0 ]; then info "No reports yet. Use option 8 to generate them."; return 0; fi
    section "Previous report runs"
    for n in "${!runs[@]}"; do echo "  $((n + 1))) ${runs[$n]##*/}"; done
    ask choice "Run number (0 to go back): "
    [ "$choice" = 0 ] && return 0
    if ! [[ $choice =~ ^[1-9][0-9]{0,8}$ ]] || (( choice > ${#runs[@]} )); then err "Invalid choice."; return 1; fi
    run=${runs[$((choice - 1))]}
    shopt -s nullglob
    files=("$run"/*)
    shopt -u nullglob
    while true; do
        section "Files in ${run##*/}"
        for n in "${!files[@]}"; do echo "  $((n + 1))) ${files[$n]##*/}"; done
        ask choice "File number (0 to go back): "
        [ "$choice" = 0 ] && return 0
        if ! [[ $choice =~ ^[1-9][0-9]{0,8}$ ]] || (( choice > ${#files[@]} )); then err "Invalid choice."; continue; fi
        echo
        cat -- "${files[$((choice - 1))]}"
    done
}
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/modules` then `nano ~/Smart-File-Organizer/modules/report_generator.sh`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Menu options 8 and 9

**Testing:** Generate twice and confirm two folders (case EC09).

**Explanation:** Reports reuse the display functions, so screen and report agree. `csv_field` escapes CSV.

## config/permissions.conf

**File name:** `Smart-File-Organizer/config/permissions.conf`

**Purpose:** Editable policy and thresholds.

**Complete code:**

````ini
# Smart File Organizer: permission policy and thresholds
# Format: KEY=VALUE  (no spaces around =)
DOCUMENT_PERMISSION=644
IMAGE_PERMISSION=644
VIDEO_PERMISSION=644
AUDIO_PERMISSION=644
ARCHIVE_PERMISSION=644
SOURCE_PERMISSION=644
SCRIPT_PERMISSION=755
PRIVATE_PERMISSION=600
PRIVATE_PATTERNS=id_rsa,id_ed25519,*.key,*.pem,.env,*secret*,*password*,*private*
SMALL_LIMIT_BYTES=1048576
LARGE_LIMIT_BYTES=104857600
RECENT_DAYS=7
OLD_DAYS=30
TOP_N=5
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/config` then `nano ~/Smart-File-Organizer/config/permissions.conf`, paste, save with Ctrl+O, exit with Ctrl+X.

**Execution:** Edit with `nano config/permissions.conf`, then menu 10, 3

**Testing:** Case EC05 and EC06.

**Explanation:** Plain KEY=VALUE lines.

## tests/create_test_files.sh

**File name:** `Smart-File-Organizer/tests/create_test_files.sh`

**Purpose:** Build sample data with known types, sizes, ages and modes.

**Complete code:**

````bash
#!/usr/bin/env bash
# Build a sample tree with known types, sizes, ages and permissions.
# Usage: bash tests/create_test_files.sh [TARGET]   (default: test_files)
# The files are small stand-ins whose first bytes match their type.
set -eu
APP_DIR="$(dirname -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")")"
T="${1:-$APP_DIR/test_files}"

# Only rebuild the project's own test_files folder, a new or empty folder,
# or one this script made earlier (remembered by a marker file beside it).
MARKER="$(dirname -- "$T")/.$(basename -- "$T").sample"
if [ "$(realpath -m -- "$T")" != "$APP_DIR/test_files" ] && [ ! -f "$MARKER" ] &&
   [ -d "$T" ] && [ -n "$(ls -A -- "$T")" ]; then
    echo "Refusing to overwrite $T: it was not created by this script." >&2
    exit 1
fi
rm -rf -- "$T"
mkdir -p -- "$T/documents" "$T/images" "$T/videos" "$T/audio" "$T/scripts" "$T/archives" "$T/other" "$T/empty_folder"
: >"$MARKER"

printf '%%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%%%EOF\n' >"$T/documents/notes.pdf"
echo "Operating Systems lecture notes" >"$T/documents/readme.txt"
echo "A file name containing spaces" >"$T/documents/my semester report.txt"
echo "marks,subject" >"$T/documents/budget (final) & draft.txt"
echo "API_TOKEN=example-only" >"$T/documents/my_secret_notes.txt"
printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00' >"$T/images/logo.png"
printf '\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xff\xd9' >"$T/images/photo.jpg"
printf '\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom' >"$T/videos/lecture.mp4"
printf 'RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x40\x1f\x00\x00\x80\x3e\x00\x00\x02\x00\x10\x00data\x00\x00\x00\x00' >"$T/audio/beep.wav"
printf '#!/usr/bin/env bash\necho "backup"\n' >"$T/scripts/backup.sh"
printf '# helper functions, meant to be sourced\nname=demo\n' >"$T/scripts/library.sh"
printf '#include <stdio.h>\nint main(void) { return 0; }\n' >"$T/scripts/hello.c"
printf '#!/usr/bin/env bash\necho "no extension"\n' >"$T/scripts/runme"
tar -czf "$T/archives/documents.tar.gz" -C "$T" documents
printf 'plain text without any extension\n' >"$T/other/README"
printf '\x00\x01\x02\x03binary' >"$T/other/data.xyz"
printf 'shared notes anyone can edit\n' >"$T/other/shared.dat"

# Sizes: truncate makes sparse files, so no real disk space is used.
truncate -s 5M   "$T/videos/medium_clip.mkv"
truncate -s 101M "$T/videos/large_movie.avi"

# Known starting permissions, including deliberately unsafe ones.
find "$T" -type f -exec chmod 644 {} +
find "$T" -type d -exec chmod 755 {} +
chmod 777 "$T/documents/notes.pdf"
chmod 666 "$T/documents/my semester report.txt"
chmod 755 "$T/scripts/backup.sh"
chmod 777 "$T/scripts/runme"
chmod 666 "$T/other/shared.dat"
chmod 600 "$T/audio/beep.wav"

# Ages: 15 days (Older) and 90 / 400 days (Very Old).
touch -d '15 days ago'  "$T/documents/readme.txt" "$T/images/photo.jpg"
touch -d '90 days ago'  "$T/scripts/hello.c"
touch -d '400 days ago' "$T/other/data.xyz"

# A symbolic link: it must be listed but never followed.
ln -s ../documents/notes.pdf "$T/other/link_to_notes"

echo "Sample files created in: $T"
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/tests` then `nano ~/Smart-File-Organizer/tests/create_test_files.sh`, paste, save with Ctrl+O, exit with Ctrl+X. Make it executable with `chmod +x tests/create_test_files.sh`.

**Execution:** `bash tests/create_test_files.sh`

**Testing:** `ls -lR test_files`

**Explanation:** `truncate` makes sparse files, `touch -d` sets old times, `ln -s` makes a symbolic link.

## tests/run_tests.sh

**File name:** `Smart-File-Organizer/tests/run_tests.sh`

**Purpose:** Run the automated tests and record results.

**Complete code:**

````bash
#!/usr/bin/env bash
# Automated test suite. Each test drives the real program (main.sh) with
# typed input, then checks the output and the real file system.
# Run as a normal user:   bash tests/run_tests.sh
# Results: tests/results/Test_Results.md and one transcript per test.
#
# Optional: SFO_FOREIGN_DIR=/path to a folder holding a world-writable file
# owned by ANOTHER user makes EC08 use a real "Operation not permitted".
# shellcheck disable=SC2012,SC2016  # literal $( ) in test names is intended
set -u -o pipefail

APP_DIR="$(dirname -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")")"
OUT="$APP_DIR/tests/results"
WORK="$(mktemp -d)"
trap 'chmod -R u+rwx "$WORK" 2>/dev/null; rm -rf -- "$WORK"' EXIT
rm -rf -- "$OUT"; mkdir -p -- "$OUT"
PASS=0 FAIL=0 SKIP=0
SUMMARY="$WORK/summary" DETAILS="$WORK/details"
: >"$SUMMARY"; : >"$DETAILS"

new_sandbox() {                      # new_sandbox ID
    ID=$1; BOX="$WORK/$ID"; D="$BOX/data"; REP="$BOX/reports"; LOGS="$BOX/logs"; CONF="$BOX/permissions.conf"
    mkdir -p -- "$D"; cp -- "$APP_DIR/config/permissions.conf" "$CONF"
    TRANSCRIPT="$OUT/$ID.log"; : >"$TRANSCRIPT"; OK=1; CHECKS=""
}

app() {                              # app "input with \n"   -> runs main.sh
    printf '$ printf %q | ./main.sh\n' "$1" >>"$TRANSCRIPT"
    printf '%b' "$1" | SFO_CONFIG="$CONF" SFO_REPORTS_DIR="$REP" SFO_LOG_DIR="$LOGS" \
        timeout 120 bash "$APP_DIR/main.sh" >"$BOX/out" 2>&1
    RC=$?
    cat -- "$BOX/out" >>"$TRANSCRIPT"; echo "[exit status $RC]" >>"$TRANSCRIPT"
}

check() {                            # check "description" command...
    local what=$1; shift
    if "$@" >/dev/null 2>&1; then CHECKS+="    ok    $what"$'\n'
    else CHECKS+="    FAIL  $what"$'\n'; OK=0; fi
}
has()    { grep -qF -- "$1" "$BOX/out"; }
hasnt()  { ! grep -qF -- "$1" "$BOX/out"; }
mode()   { stat -c %a -- "$1"; }
is_mode(){ [ "$(mode "$1")" = "$2" ]; }
line()   { grep -m1 -F -- "$1" "$BOX/out" | tr -s ' ' | sed 's/^ //'; }

record() {   # record "objective" "initial" "input" "expected" "actual" [SKIP]
    local status
    if [ "${6:-}" = SKIP ]; then status=SKIPPED; SKIP=$((SKIP+1))
    elif [ "$OK" -eq 1 ]; then status=PASS; PASS=$((PASS+1))
    else status=FAIL; FAIL=$((FAIL+1)); fi
    printf '| %s | %s | %s |\n' "$ID" "$1" "$status" >>"$SUMMARY"
    {
        echo; echo "## $ID: $1"; echo
        echo "- **Initial conditions:** $2"
        echo "- **Input:** $3"
        echo "- **Execution command:** \`bash tests/run_tests.sh\` (this case pipes the input into \`./main.sh\`)"
        echo "- **Expected result:** $4"
        echo "- **Actual result:** $5"
        echo "- **Status:** $status"
        echo "- **Evidence:** \`tests/results/$ID.log\`"
        echo; echo '```'; printf '%s' "$CHECKS"; echo '```'
    } >>"$DETAILS"
    printf '%-6s %-8s %s\n' "$ID" "$status" "$1"
}

sample() { bash "$APP_DIR/tests/create_test_files.sh" "$D/sample" >/dev/null; S="$D/sample"; }
csv_count() { awk -F'","' -v c="$1" '$1=="\"SUMMARY" && $4==c {print $5}' "$REP"/run_*/category_report.csv; }

# ---------------------------------------------------------------- TC01
new_sandbox TC01; sample
files=$(find "$S" -type f | wc -l); dirs=$(find "$S" -mindepth 1 -type d | wc -l)
app "1\n$S\ny\n11\n"
check "file count equals independent find count ($files)" has "Regular files     : $files"
check "directory count equals independent find count ($dirs)" has "Subdirectories    : $dirs"
check "metadata shows owner" has "Owner      : $(id -un):"
check "program exits cleanly" [ "$RC" -eq 0 ]
record "Normal directory scanning" "Sample tree created by create_test_files.sh" "Option 1, sample path, y (show details)" \
  "All accessible files and folders are found: $files files, $dirs subdirectories" \
  "$(line 'Regular files'); $(line 'Subdirectories'); $(line 'Access errors')"

# ---------------------------------------------------------------- TC02
new_sandbox TC02; sample
app "1\n$S\nn\n2\n5\n0\n8\n11\n"
actual=""
for pair in Documents:6 Images:2 Videos:3 Audio:1 Scripts:4 Archives:1 Other:2; do
  c=${pair%:*}; want=${pair#*:}; got=$(csv_count "$c"); actual+="$c=$got "
  check "$c count is $want" [ "$got" = "$want" ]
done
check "script without extension is detected from content" grep -q '"FILE".*"Scripts".*scripts/runme"' "$REP"/run_*/category_report.csv
record "File type categorization" "Documents, images, videos, audio, scripts, an archive and unknown files" "Options 1, 2, 5 (list Scripts), 8" \
  "Documents=6 Images=2 Videos=3 Audio=1 Scripts=4 Archives=1 Other=2" "$actual"

# ---------------------------------------------------------------- TC03
new_sandbox TC03
truncate -s 1048575 "$D/s_just_under"; truncate -s 1048576 "$D/m_at_1mb"
truncate -s 104857600 "$D/m_at_100mb";  truncate -s 104857601 "$D/l_over_100mb"
echo a >"$D/recent"; echo b >"$D/older"; echo c >"$D/very_old"; echo d >"$D/future"
touch -d '6 days ago' "$D/recent"; touch -d '8 days ago' "$D/older"
touch -d '31 days ago' "$D/very_old"; touch -d '10 days' "$D/future"
app "1\n$D\nn\n3\n4\n11\n"
check "5 small files" has "Small  (< 1.0 MB)     : 5"
check "2 medium files (both boundaries)" has "Medium (1.0 MB to 100.0 MB) : 2"
check "1 large file" has "Large  (> 100.0 MB)   : 1"
check "total bytes correct" has "Total size of files   : $((1048575+1048576+104857600+104857601+8)) bytes"
check "5 recent files" has "Recent   (within 7 days)        : 5"
check "1 older file" has "Older    (7 to 30 days)          : 1"
check "1 very old file" has "Very Old (more than 30 days)   : 1"
check "future timestamp reported as unknown" has "Unknown  (future or unreadable time) : 1"
record "File size and age analysis, including boundaries" "Files of 1048575, 1048576, 104857600 and 104857601 bytes; ages 6, 8 and 31 days and one future date" "Options 1, 3, 4" \
  "Small=5 Medium=2 Large=1; Recent=5 Older=1 VeryOld=1 Unknown=1" \
  "$(line 'Small  (<'); $(line 'Medium ('); $(line 'Large  (>'); $(line 'Recent   ('); $(line 'Older    ('); $(line 'Very Old ('); $(line 'Unknown  (')"

# ---------------------------------------------------------------- TC04
new_sandbox TC04
echo x >"$D/plain.txt"; printf '#!/bin/bash\necho hi\n' >"$D/tool.sh"; echo y >"$D/open.txt"
chmod 644 "$D/plain.txt"; chmod 755 "$D/tool.sh"; chmod 777 "$D/open.txt"
app "1\n$D\nn\n5\n1\n0\n6\nn\n11\n"
check "two files compliant" has "COMPLIANT        2"
check "one world-writable file" has "World-writable files: 1"
check "777 file is identified" has "File        : $D/open.txt"
check "644 shown symbolically" has "rw-r--r--"
check "audit changed nothing" is_mode "$D/open.txt" 777
record "Permission auditing and world-writable detection" "plain.txt 644, tool.sh 755, open.txt 777" "Options 1, 5 (show all), 6" \
  "644 and 755 are compliant; only open.txt is world-writable; nothing is modified" \
  "$(line 'COMPLIANT        '); $(line 'World-writable files:'); open.txt mode after audit $(mode "$D/open.txt")"

# ---------------------------------------------------------------- TC05
new_sandbox TC05
printf '%%PDF-1.4\n' >"$D/notes.pdf"; chmod 777 "$D/notes.pdf"
app "1\n$D\nn\n7\n2\n1\n11\n"
after_dry=$(mode "$D/notes.pdf")
check "dry run shows the command" has "would run: chmod 644"
check "dry run changes nothing" [ "$after_dry" = 777 ]
app "1\n$D\nn\n7\n2\n2\nyes\n8\n11\n"
check "operation verified" has "(verified)"
check "mode is now 644" is_mode "$D/notes.pdf" 644
check "operation recorded in log" grep -q "CHMOD OK 777 -> 644" "$LOGS/audit.log"
check "operation listed in audit_log.txt" grep -q "777 -> 644" "$REP"/run_*/audit_log.txt
record "Approved permission change with dry run and verification" "notes.pdf with mode 777" "Options 1, 7, full policy, dry run; then again with apply and 'yes'; option 8" \
  "Dry run leaves 777; after approval chmod sets 644, verified and logged" \
  "after dry run $after_dry; after apply $(mode "$D/notes.pdf"); $(line 'Succeeded:')"

# ---------------------------------------------------------------- EC01
new_sandbox EC01
app "1\n$D\n2\n0\n3\n4\n5\n0\n6\nn\n7\n1\n8\n11\n"
check "empty message shown" has "No regular files were found"
check "zero files" has "Regular files     : 0"
check "no changes offered" has "No changes are needed or allowed"
check "seven reports created" [ "$(ls "$REP"/run_*/ | wc -l)" -eq 7 ]
check "no shell errors" hasnt "unbound variable"
check "exit status 0" [ "$RC" -eq 0 ]
record "Edge case: empty directory" "Directory with no entries" "Options 1 to 8 in turn, then 11" \
  "Clear message, no crash, empty reports can still be generated" "$(line 'Regular files'); $(line 'No regular files'); exit status $RC"

# ---------------------------------------------------------------- EC02
new_sandbox EC02
names=("my file.txt" "  leading and trailing  .txt" "quote\"and,comma.txt" "it's.txt" '$(touch PWNED).txt' "semi;colon & star*.txt" "-dash.txt" $'two\nlines.txt' "=1+1.txt")
for n in "${names[@]}"; do echo z >"$D/$n"; chmod 666 "$D/$n"; done
mkdir "$D/folder with space"; echo z >"$D/folder with space/inner file.txt"; chmod 666 "$D/folder with space/inner file.txt"
app "1\n$D\nn\n7\n1\n2\nyes\n8\n11\n"
total=$(( ${#names[@]} + 1 ))
bad=$(find "$D" -type f ! -perm 644 -printf x | wc -c)
check "all $total files found" has "Regular files     : $total"
check "all $total changes succeeded" has "Succeeded: $total   Failed: 0"
check "every file is now 644" [ "$bad" -eq 0 ]
check "no text in a filename was executed" [ -z "$(find "$BOX" "$APP_DIR" -name PWNED -print -quit)" ]
check "CSV doubles embedded quotes" grep -qF 'quote""and,comma.txt' "$REP"/run_*/category_report.csv
record "Edge case: filenames with spaces and special characters" "$total files whose names contain spaces, quotes, comma, \$( ), ;, *, leading dash, newline and =" "Options 1, 7 (tighten), apply, yes, 8" \
  "All processed as single files, none executed, valid CSV escaping" "$(line 'Regular files'); $(line 'Succeeded:'); files not 644: $bad"

# ---------------------------------------------------------------- EC03
new_sandbox EC03
echo a >"$D/visible.txt"; mkdir "$D/locked"; echo s >"$D/locked/hidden.txt"; chmod 000 "$D/locked"
if [ "$(id -u)" -eq 0 ]; then
  record "Edge case: inaccessible directory" "Needs a normal user" "-" "-" "Suite was run as root" SKIP
else
  app "1\n$D\nn\n6\ny\n11\n"
  check "scan finishes and finds the visible file" has "Regular files     : 1"
  check "one access error" has "Access errors     : 1"
  check "listed in security audit" has "Permission denied"
  record "Edge case: inaccessible directory" "Subfolder 'locked' with mode 000" "Options 1, 6, y" \
    "Scan continues and reports the folder that could not be read" "$(line 'Regular files'); $(line 'Access errors'); $(line 'Permission denied')"
fi
chmod 755 "$D/locked"

# ---------------------------------------------------------------- EC04
new_sandbox EC04
mkdir "$BOX/outside"; echo o >"$BOX/outside/target.txt"; chmod 777 "$BOX/outside/target.txt"
ln -s "$BOX/outside/target.txt" "$D/file_link"; ln -s "$BOX/outside" "$D/dir_link"; ln -s /nonexistent "$D/broken"
echo i >"$D/inside.txt"; chmod 666 "$D/inside.txt"
app "1\n$D\nn\n7\n2\n2\nyes\n11\n"
check "three links counted" has "Symbolic links    : 3"
check "only the inside file is scanned" has "Regular files     : 1"
check "inside file fixed" is_mode "$D/inside.txt" 644
check "file outside the selection untouched" is_mode "$BOX/outside/target.txt" 777
record "Edge case: symbolic links" "Links to an outside file, an outside folder and a missing target" "Options 1, 7, full policy, apply, yes" \
  "Links are listed, not followed; nothing outside the selected folder changes" "$(line 'Symbolic links'); inside.txt $(mode "$D/inside.txt"); outside target $(mode "$BOX/outside/target.txt")"

# ---------------------------------------------------------------- EC05
new_sandbox EC05; rm "$CONF"; echo a >"$D/a.txt"; chmod 666 "$D/a.txt"
app "1\n$D\nn\n5\n1\n0\n10\n1\n0\n11\n"
check "warning shown" has "safe default policy is in use"
check "defaults loaded" has "DOCUMENT_PERMISSION  = 644"
check "audit still works" has "WORLD-WRITABLE   1"
record "Missing configuration file" "Configuration file removed" "Options 1, 5, 10 (show policy)" \
  "Warning, safe defaults used, audit works" "$(line 'WARNING:'); $(line 'DOCUMENT_PERMISSION  =')"

# ---------------------------------------------------------------- EC06
new_sandbox EC06
printf 'DOCUMENT_PERMISSION=777\nIMAGE_PERMISSION=abc\nPRIVATE_PERMISSION=644\nRECENT_DAYS=-3\nSCRIPT_PERMISSION=$(touch %s/PWNED)\ngarbage line\n' "$BOX" >"$CONF"
app "10\n1\n2\n1\n777\n2\n1\n640\n0\n11\n"
check "world-writable policy rejected" has "may not make files world-writable"
check "bad value rejected" has "must be a three digit octal mode"
check "private policy protected" has "private files may not give group or others"
check "configuration text is never executed" [ ! -e "$BOX/PWNED" ]
check "valid change saved" grep -qx 'DOCUMENT_PERMISSION=640' "$CONF"
record "Invalid and changed configuration values" "Config with 777, abc, unsafe private mode, negative days, command text and a junk line" "Option 10: show, change DOCUMENT to 777 (rejected) then 640" \
  "Invalid values replaced by defaults, nothing executed, valid change saved" "$(grep -c '^WARNING' "$BOX/out") warnings; saved line: $(grep '^DOCUMENT_PERMISSION' "$CONF")"

# ---------------------------------------------------------------- EC07
new_sandbox EC07
printf '\x00\x01' >"$D/blob.qqq"; echo t >"$D/noext"; printf '#!/bin/sh\necho x\n' >"$D/fake.jpg"
printf '# notes\n' >"$D/odd.sh"; chmod 640 "$D/blob.qqq"; chmod 644 "$D/noext"; chmod 755 "$D/fake.jpg" "$D/odd.sh"
app "1\n$D\nn\n5\n1\n0\n7\n2\n2\nyes\n11\n"
check "unknown extension left unchanged" is_mode "$D/blob.qqq" 640
check "disguised program left for review" is_mode "$D/fake.jpg" 755
check "executable script without #! left for review" is_mode "$D/odd.sh" 755
check "three files uncertain" has "UNCERTAIN        3"
record "Unknown, extensionless and ambiguous files" "blob.qqq, noext (text), fake.jpg containing a script, executable odd.sh without #!" "Options 1, 5, 7, full policy" \
  "No automatic profile for unknown or doubtful files" "$(line 'UNCERTAIN        '); blob.qqq $(mode "$D/blob.qqq"), fake.jpg $(mode "$D/fake.jpg"), odd.sh $(mode "$D/odd.sh")"

# ---------------------------------------------------------------- EC08
new_sandbox EC08
if [ -n "${SFO_FOREIGN_DIR:-}" ]; then
  F="$SFO_FOREIGN_DIR"; how="a real file owned by $(stat -c %U "$F"/*.txt)"
  app "1\n$F\nn\n7\n3\n2\nyes\n8\n11\n"
else
  F="$D"; how="a stand-in chmod command that always refuses (simulation)"
  echo f >"$D/foreign.txt"; chmod 666 "$D/foreign.txt"; mkdir "$BOX/bin"
  printf '#!/bin/sh\necho "chmod: Operation not permitted" >&2\nexit 1\n' >"$BOX/bin/chmod"; /bin/chmod 755 "$BOX/bin/chmod"
  PATH="$BOX/bin:$PATH" app "1\n$D\nn\n7\n3\n2\nyes\n8\n11\n"
fi
check "failure shown" has "[FAILED]"
check "reason shown" has "Operation not permitted"
check "summary counts failure" has "Succeeded: 0   Failed: 1"
check "failure logged" grep -q "CHMOD FAILED" "$LOGS/audit.log"
check "file unchanged" is_mode "$(ls "$F"/*.txt)" 666
record "Failed permission change" "World-writable file; failure produced by $how" "Options 1, 7 (world-writable only), apply, yes, 8" \
  "Error reported and logged, no privilege escalation, file unchanged" "$(line 'Succeeded:'); mode still $(mode "$(ls "$F"/*.txt)")"

# ---------------------------------------------------------------- EC09
new_sandbox EC09; echo a >"$D/a.txt"
app "1\n$D\nn\n8\n8\n8\n9\n1\n5\n0\n11\n"
runs=$(find "$REP" -maxdepth 1 -name 'run_*' | wc -l); count=$(find "$REP" -type f | wc -l)
check "three separate run folders" [ "$runs" -eq 3 ]
check "21 report files" [ "$count" -eq 21 ]
check "previous report can be viewed" has "SCAN REPORT"
record "Repeated report generation and viewing" "One file" "Option 8 three times quickly, option 9" \
  "No report is overwritten; old reports open" "$runs run folders, $count files"

# ---------------------------------------------------------------- EC10
new_sandbox EC10; echo a >"$D/a.txt"; chmod 666 "$D/a.txt"
app "abc\n99\n\n1\n/no/such/dir\n1\n$D/a.txt\n1\n$D\nn\n7\n9\n7\n4\n50\n7\n1\n2\nno\n11\n"
check "invalid menu choice handled" has "Invalid choice. Please enter a number from 1 to 11."
check "missing path handled" has "Path does not exist"
check "file given as directory handled" has "Not a directory"
check "invalid file number handled" has "Invalid number: 50"
check "answer other than yes cancels" has "Cancelled. Nothing was changed."
check "file unchanged" is_mode "$D/a.txt" 666
app ""
check "end of input exits cleanly" [ "$RC" -eq 0 ]
record "Invalid input and cancelled confirmation" "One 666 file" "abc, 99, blank, bad paths, bad sub-menu values, 'no' at confirmation, then end of input" \
  "Messages shown, no crash, no change without 'yes'" "invalid inputs reported; a.txt still $(mode "$D/a.txt"); exit status $RC at end of input"

# ---------------------------------------------------------------- EC11
new_sandbox EC11
echo a >"$D/suid.txt"; chmod 4777 "$D/suid.txt"
echo b >"$BOX/other_name.txt"; chmod 666 "$BOX/other_name.txt"; ln "$BOX/other_name.txt" "$D/hard.txt"
app "1\n$D\nn\n7\n1\n11\n"
check "special bits preserved" is_mode "$D/suid.txt" 4777
check "hard-linked file untouched" is_mode "$BOX/other_name.txt" 666
check "both reported as left unchanged" has "Left unchanged for safety: 2"
app "1\n/etc\nn\n7\n11\n"
check "system directory refused" has "For safety, permissions cannot be changed in /etc"
record "Safety guards: special bits, hard links, system folders" "setuid file 4777; file with a second hard link outside the folder; /etc" "Options 1, 7" \
  "None of these is modified" "suid.txt $(mode "$D/suid.txt"), hard link $(mode "$BOX/other_name.txt"); /etc refused"

# ---------------------------------------------------------------- EC12
new_sandbox EC12; mkfifo "$BOX/pipe"; mkdir "$BOX/tmp"
TMPDIR="$BOX/tmp" SFO_CONFIG="$CONF" SFO_REPORTS_DIR="$REP" SFO_LOG_DIR="$LOGS" bash "$APP_DIR/main.sh" <"$BOX/pipe" >"$BOX/out" 2>&1 &
pid=$!; exec 9>"$BOX/pipe"; sleep 1; kill -TERM "$pid"; sleep 1; exec 9>&-; wait "$pid"; RC=$?
cat "$BOX/out" >"$TRANSCRIPT"; echo "[exit status $RC]" >>"$TRANSCRIPT"
check "exit status 130" [ "$RC" -eq 130 ]
check "message shown" has "Interrupted."
check "temporary files removed" [ -z "$(ls -A "$BOX/tmp")" ]
check "interruption logged" grep -q "interrupted by signal" "$LOGS/audit.log"
record "Interrupted execution" "Program waiting at the main menu" "SIGTERM (same handler as Ctrl+C)" \
  "Clean exit, temporary files removed, event logged" "exit status $RC; temp folder empty: $([ -z "$(ls -A "$BOX/tmp")" ] && echo yes || echo no)"

# ---------------------------------------------------------------- results
{
  echo "# Test Results"; echo
  echo "- Run on: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "- System: $(. /etc/os-release; echo "$PRETTY_NAME"), Bash $BASH_VERSION, user \`$(id -un)\` (uid $(id -u))"
  echo "- Totals: $PASS passed, $FAIL failed, $SKIP skipped"; echo
  echo "TC = main test case, EC = edge or error case."; echo
  echo "| ID | Objective | Status |"; echo "|---|---|---|"; cat "$SUMMARY"; cat "$DETAILS"
} >"$OUT/Test_Results.md"
echo; echo "Passed: $PASS  Failed: $FAIL  Skipped: $SKIP"
[ "$FAIL" -eq 0 ]
````

**Creation:** `mkdir -p ~/Smart-File-Organizer/tests` then `nano ~/Smart-File-Organizer/tests/run_tests.sh`, paste, save with Ctrl+O, exit with Ctrl+X. Make it executable with `chmod +x tests/run_tests.sh`.

**Execution:** `bash tests/run_tests.sh`

**Testing:** Open tests/results/Test_Results.md.

**Explanation:** Each case builds a temporary sandbox, pipes input into main.sh and checks the result.
