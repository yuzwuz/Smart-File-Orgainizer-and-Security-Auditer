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
