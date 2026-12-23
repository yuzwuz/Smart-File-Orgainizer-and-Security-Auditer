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
