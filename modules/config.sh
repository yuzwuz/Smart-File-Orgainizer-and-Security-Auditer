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
