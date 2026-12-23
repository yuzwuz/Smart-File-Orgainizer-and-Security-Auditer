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
