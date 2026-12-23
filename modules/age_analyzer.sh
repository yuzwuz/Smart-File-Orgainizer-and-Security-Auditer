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
