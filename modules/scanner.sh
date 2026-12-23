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
