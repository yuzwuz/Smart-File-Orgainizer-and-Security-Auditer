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
