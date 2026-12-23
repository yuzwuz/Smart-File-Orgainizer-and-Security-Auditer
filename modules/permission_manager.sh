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
