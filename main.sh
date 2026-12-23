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
