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
