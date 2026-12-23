#!/usr/bin/env bash
# Automated test suite. Each test drives the real program (main.sh) with
# typed input, then checks the output and the real file system.
# Run as a normal user:   bash tests/run_tests.sh
# Results: tests/results/Test_Results.md and one transcript per test.
#
# Optional: SFO_FOREIGN_DIR=/path to a folder holding a world-writable file
# owned by ANOTHER user makes EC08 use a real "Operation not permitted".
# shellcheck disable=SC2012,SC2016  # literal $( ) in test names is intended
set -u -o pipefail

APP_DIR="$(dirname -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")")"
OUT="$APP_DIR/tests/results"
WORK="$(mktemp -d)"
trap 'chmod -R u+rwx "$WORK" 2>/dev/null; rm -rf -- "$WORK"' EXIT
rm -rf -- "$OUT"; mkdir -p -- "$OUT"
PASS=0 FAIL=0 SKIP=0
SUMMARY="$WORK/summary" DETAILS="$WORK/details"
: >"$SUMMARY"; : >"$DETAILS"

new_sandbox() {                      # new_sandbox ID
    ID=$1; BOX="$WORK/$ID"; D="$BOX/data"; REP="$BOX/reports"; LOGS="$BOX/logs"; CONF="$BOX/permissions.conf"
    mkdir -p -- "$D"; cp -- "$APP_DIR/config/permissions.conf" "$CONF"
    TRANSCRIPT="$OUT/$ID.log"; : >"$TRANSCRIPT"; OK=1; CHECKS=""
}

app() {                              # app "input with \n"   -> runs main.sh
    printf '$ printf %q | ./main.sh\n' "$1" >>"$TRANSCRIPT"
    printf '%b' "$1" | SFO_CONFIG="$CONF" SFO_REPORTS_DIR="$REP" SFO_LOG_DIR="$LOGS" \
        timeout 120 bash "$APP_DIR/main.sh" >"$BOX/out" 2>&1
    RC=$?
    cat -- "$BOX/out" >>"$TRANSCRIPT"; echo "[exit status $RC]" >>"$TRANSCRIPT"
}

check() {                            # check "description" command...
    local what=$1; shift
    if "$@" >/dev/null 2>&1; then CHECKS+="    ok    $what"$'\n'
    else CHECKS+="    FAIL  $what"$'\n'; OK=0; fi
}
has()    { grep -qF -- "$1" "$BOX/out"; }
hasnt()  { ! grep -qF -- "$1" "$BOX/out"; }
mode()   { stat -c %a -- "$1"; }
is_mode(){ [ "$(mode "$1")" = "$2" ]; }
line()   { grep -m1 -F -- "$1" "$BOX/out" | tr -s ' ' | sed 's/^ //'; }

record() {   # record "objective" "initial" "input" "expected" "actual" [SKIP]
    local status
    if [ "${6:-}" = SKIP ]; then status=SKIPPED; SKIP=$((SKIP+1))
    elif [ "$OK" -eq 1 ]; then status=PASS; PASS=$((PASS+1))
    else status=FAIL; FAIL=$((FAIL+1)); fi
    printf '| %s | %s | %s |\n' "$ID" "$1" "$status" >>"$SUMMARY"
    {
        echo; echo "## $ID: $1"; echo
        echo "- **Initial conditions:** $2"
        echo "- **Input:** $3"
        echo "- **Execution command:** \`bash tests/run_tests.sh\` (this case pipes the input into \`./main.sh\`)"
        echo "- **Expected result:** $4"
        echo "- **Actual result:** $5"
        echo "- **Status:** $status"
        echo "- **Evidence:** \`tests/results/$ID.log\`"
        echo; echo '```'; printf '%s' "$CHECKS"; echo '```'
    } >>"$DETAILS"
    printf '%-6s %-8s %s\n' "$ID" "$status" "$1"
}

sample() { bash "$APP_DIR/tests/create_test_files.sh" "$D/sample" >/dev/null; S="$D/sample"; }
csv_count() { awk -F'","' -v c="$1" '$1=="\"SUMMARY" && $4==c {print $5}' "$REP"/run_*/category_report.csv; }

# ---------------------------------------------------------------- TC01
new_sandbox TC01; sample
files=$(find "$S" -type f | wc -l); dirs=$(find "$S" -mindepth 1 -type d | wc -l)
app "1\n$S\ny\n11\n"
check "file count equals independent find count ($files)" has "Regular files     : $files"
check "directory count equals independent find count ($dirs)" has "Subdirectories    : $dirs"
check "metadata shows owner" has "Owner      : $(id -un):"
check "program exits cleanly" [ "$RC" -eq 0 ]
record "Normal directory scanning" "Sample tree created by create_test_files.sh" "Option 1, sample path, y (show details)" \
  "All accessible files and folders are found: $files files, $dirs subdirectories" \
  "$(line 'Regular files'); $(line 'Subdirectories'); $(line 'Access errors')"

# ---------------------------------------------------------------- TC02
new_sandbox TC02; sample
app "1\n$S\nn\n2\n5\n0\n8\n11\n"
actual=""
for pair in Documents:6 Images:2 Videos:3 Audio:1 Scripts:4 Archives:1 Other:2; do
  c=${pair%:*}; want=${pair#*:}; got=$(csv_count "$c"); actual+="$c=$got "
  check "$c count is $want" [ "$got" = "$want" ]
done
check "script without extension is detected from content" grep -q '"FILE".*"Scripts".*scripts/runme"' "$REP"/run_*/category_report.csv
record "File type categorization" "Documents, images, videos, audio, scripts, an archive and unknown files" "Options 1, 2, 5 (list Scripts), 8" \
  "Documents=6 Images=2 Videos=3 Audio=1 Scripts=4 Archives=1 Other=2" "$actual"

# ---------------------------------------------------------------- TC03
new_sandbox TC03
truncate -s 1048575 "$D/s_just_under"; truncate -s 1048576 "$D/m_at_1mb"
truncate -s 104857600 "$D/m_at_100mb";  truncate -s 104857601 "$D/l_over_100mb"
echo a >"$D/recent"; echo b >"$D/older"; echo c >"$D/very_old"; echo d >"$D/future"
touch -d '6 days ago' "$D/recent"; touch -d '8 days ago' "$D/older"
touch -d '31 days ago' "$D/very_old"; touch -d '10 days' "$D/future"
app "1\n$D\nn\n3\n4\n11\n"
check "5 small files" has "Small  (< 1.0 MB)     : 5"
check "2 medium files (both boundaries)" has "Medium (1.0 MB to 100.0 MB) : 2"
check "1 large file" has "Large  (> 100.0 MB)   : 1"
check "total bytes correct" has "Total size of files   : $((1048575+1048576+104857600+104857601+8)) bytes"
check "5 recent files" has "Recent   (within 7 days)        : 5"
check "1 older file" has "Older    (7 to 30 days)          : 1"
check "1 very old file" has "Very Old (more than 30 days)   : 1"
check "future timestamp reported as unknown" has "Unknown  (future or unreadable time) : 1"
record "File size and age analysis, including boundaries" "Files of 1048575, 1048576, 104857600 and 104857601 bytes; ages 6, 8 and 31 days and one future date" "Options 1, 3, 4" \
  "Small=5 Medium=2 Large=1; Recent=5 Older=1 VeryOld=1 Unknown=1" \
  "$(line 'Small  (<'); $(line 'Medium ('); $(line 'Large  (>'); $(line 'Recent   ('); $(line 'Older    ('); $(line 'Very Old ('); $(line 'Unknown  (')"

# ---------------------------------------------------------------- TC04
new_sandbox TC04
echo x >"$D/plain.txt"; printf '#!/bin/bash\necho hi\n' >"$D/tool.sh"; echo y >"$D/open.txt"
chmod 644 "$D/plain.txt"; chmod 755 "$D/tool.sh"; chmod 777 "$D/open.txt"
app "1\n$D\nn\n5\n1\n0\n6\nn\n11\n"
check "two files compliant" has "COMPLIANT        2"
check "one world-writable file" has "World-writable files: 1"
check "777 file is identified" has "File        : $D/open.txt"
check "644 shown symbolically" has "rw-r--r--"
check "audit changed nothing" is_mode "$D/open.txt" 777
record "Permission auditing and world-writable detection" "plain.txt 644, tool.sh 755, open.txt 777" "Options 1, 5 (show all), 6" \
  "644 and 755 are compliant; only open.txt is world-writable; nothing is modified" \
  "$(line 'COMPLIANT        '); $(line 'World-writable files:'); open.txt mode after audit $(mode "$D/open.txt")"

# ---------------------------------------------------------------- TC05
new_sandbox TC05
printf '%%PDF-1.4\n' >"$D/notes.pdf"; chmod 777 "$D/notes.pdf"
app "1\n$D\nn\n7\n2\n1\n11\n"
after_dry=$(mode "$D/notes.pdf")
check "dry run shows the command" has "would run: chmod 644"
check "dry run changes nothing" [ "$after_dry" = 777 ]
app "1\n$D\nn\n7\n2\n2\nyes\n8\n11\n"
check "operation verified" has "(verified)"
check "mode is now 644" is_mode "$D/notes.pdf" 644
check "operation recorded in log" grep -q "CHMOD OK 777 -> 644" "$LOGS/audit.log"
check "operation listed in audit_log.txt" grep -q "777 -> 644" "$REP"/run_*/audit_log.txt
record "Approved permission change with dry run and verification" "notes.pdf with mode 777" "Options 1, 7, full policy, dry run; then again with apply and 'yes'; option 8" \
  "Dry run leaves 777; after approval chmod sets 644, verified and logged" \
  "after dry run $after_dry; after apply $(mode "$D/notes.pdf"); $(line 'Succeeded:')"

# ---------------------------------------------------------------- EC01
new_sandbox EC01
app "1\n$D\n2\n0\n3\n4\n5\n0\n6\nn\n7\n1\n8\n11\n"
check "empty message shown" has "No regular files were found"
check "zero files" has "Regular files     : 0"
check "no changes offered" has "No changes are needed or allowed"
check "seven reports created" [ "$(ls "$REP"/run_*/ | wc -l)" -eq 7 ]
check "no shell errors" hasnt "unbound variable"
check "exit status 0" [ "$RC" -eq 0 ]
record "Edge case: empty directory" "Directory with no entries" "Options 1 to 8 in turn, then 11" \
  "Clear message, no crash, empty reports can still be generated" "$(line 'Regular files'); $(line 'No regular files'); exit status $RC"

# ---------------------------------------------------------------- EC02
new_sandbox EC02
names=("my file.txt" "  leading and trailing  .txt" "quote\"and,comma.txt" "it's.txt" '$(touch PWNED).txt' "semi;colon & star*.txt" "-dash.txt" $'two\nlines.txt' "=1+1.txt")
for n in "${names[@]}"; do echo z >"$D/$n"; chmod 666 "$D/$n"; done
mkdir "$D/folder with space"; echo z >"$D/folder with space/inner file.txt"; chmod 666 "$D/folder with space/inner file.txt"
app "1\n$D\nn\n7\n1\n2\nyes\n8\n11\n"
total=$(( ${#names[@]} + 1 ))
bad=$(find "$D" -type f ! -perm 644 -printf x | wc -c)
check "all $total files found" has "Regular files     : $total"
check "all $total changes succeeded" has "Succeeded: $total   Failed: 0"
check "every file is now 644" [ "$bad" -eq 0 ]
check "no text in a filename was executed" [ -z "$(find "$BOX" "$APP_DIR" -name PWNED -print -quit)" ]
check "CSV doubles embedded quotes" grep -qF 'quote""and,comma.txt' "$REP"/run_*/category_report.csv
record "Edge case: filenames with spaces and special characters" "$total files whose names contain spaces, quotes, comma, \$( ), ;, *, leading dash, newline and =" "Options 1, 7 (tighten), apply, yes, 8" \
  "All processed as single files, none executed, valid CSV escaping" "$(line 'Regular files'); $(line 'Succeeded:'); files not 644: $bad"

# ---------------------------------------------------------------- EC03
new_sandbox EC03
echo a >"$D/visible.txt"; mkdir "$D/locked"; echo s >"$D/locked/hidden.txt"; chmod 000 "$D/locked"
if [ "$(id -u)" -eq 0 ]; then
  record "Edge case: inaccessible directory" "Needs a normal user" "-" "-" "Suite was run as root" SKIP
else
  app "1\n$D\nn\n6\ny\n11\n"
  check "scan finishes and finds the visible file" has "Regular files     : 1"
  check "one access error" has "Access errors     : 1"
  check "listed in security audit" has "Permission denied"
  record "Edge case: inaccessible directory" "Subfolder 'locked' with mode 000" "Options 1, 6, y" \
    "Scan continues and reports the folder that could not be read" "$(line 'Regular files'); $(line 'Access errors'); $(line 'Permission denied')"
fi
chmod 755 "$D/locked"

# ---------------------------------------------------------------- EC04
new_sandbox EC04
mkdir "$BOX/outside"; echo o >"$BOX/outside/target.txt"; chmod 777 "$BOX/outside/target.txt"
ln -s "$BOX/outside/target.txt" "$D/file_link"; ln -s "$BOX/outside" "$D/dir_link"; ln -s /nonexistent "$D/broken"
echo i >"$D/inside.txt"; chmod 666 "$D/inside.txt"
app "1\n$D\nn\n7\n2\n2\nyes\n11\n"
check "three links counted" has "Symbolic links    : 3"
check "only the inside file is scanned" has "Regular files     : 1"
check "inside file fixed" is_mode "$D/inside.txt" 644
check "file outside the selection untouched" is_mode "$BOX/outside/target.txt" 777
record "Edge case: symbolic links" "Links to an outside file, an outside folder and a missing target" "Options 1, 7, full policy, apply, yes" \
  "Links are listed, not followed; nothing outside the selected folder changes" "$(line 'Symbolic links'); inside.txt $(mode "$D/inside.txt"); outside target $(mode "$BOX/outside/target.txt")"

# ---------------------------------------------------------------- EC05
new_sandbox EC05; rm "$CONF"; echo a >"$D/a.txt"; chmod 666 "$D/a.txt"
app "1\n$D\nn\n5\n1\n0\n10\n1\n0\n11\n"
check "warning shown" has "safe default policy is in use"
check "defaults loaded" has "DOCUMENT_PERMISSION  = 644"
check "audit still works" has "WORLD-WRITABLE   1"
record "Missing configuration file" "Configuration file removed" "Options 1, 5, 10 (show policy)" \
  "Warning, safe defaults used, audit works" "$(line 'WARNING:'); $(line 'DOCUMENT_PERMISSION  =')"

# ---------------------------------------------------------------- EC06
new_sandbox EC06
printf 'DOCUMENT_PERMISSION=777\nIMAGE_PERMISSION=abc\nPRIVATE_PERMISSION=644\nRECENT_DAYS=-3\nSCRIPT_PERMISSION=$(touch %s/PWNED)\ngarbage line\n' "$BOX" >"$CONF"
app "10\n1\n2\n1\n777\n2\n1\n640\n0\n11\n"
check "world-writable policy rejected" has "may not make files world-writable"
check "bad value rejected" has "must be a three digit octal mode"
check "private policy protected" has "private files may not give group or others"
check "configuration text is never executed" [ ! -e "$BOX/PWNED" ]
check "valid change saved" grep -qx 'DOCUMENT_PERMISSION=640' "$CONF"
record "Invalid and changed configuration values" "Config with 777, abc, unsafe private mode, negative days, command text and a junk line" "Option 10: show, change DOCUMENT to 777 (rejected) then 640" \
  "Invalid values replaced by defaults, nothing executed, valid change saved" "$(grep -c '^WARNING' "$BOX/out") warnings; saved line: $(grep '^DOCUMENT_PERMISSION' "$CONF")"

# ---------------------------------------------------------------- EC07
new_sandbox EC07
printf '\x00\x01' >"$D/blob.qqq"; echo t >"$D/noext"; printf '#!/bin/sh\necho x\n' >"$D/fake.jpg"
printf '# notes\n' >"$D/odd.sh"; chmod 640 "$D/blob.qqq"; chmod 644 "$D/noext"; chmod 755 "$D/fake.jpg" "$D/odd.sh"
app "1\n$D\nn\n5\n1\n0\n7\n2\n2\nyes\n11\n"
check "unknown extension left unchanged" is_mode "$D/blob.qqq" 640
check "disguised program left for review" is_mode "$D/fake.jpg" 755
check "executable script without #! left for review" is_mode "$D/odd.sh" 755
check "three files uncertain" has "UNCERTAIN        3"
record "Unknown, extensionless and ambiguous files" "blob.qqq, noext (text), fake.jpg containing a script, executable odd.sh without #!" "Options 1, 5, 7, full policy" \
  "No automatic profile for unknown or doubtful files" "$(line 'UNCERTAIN        '); blob.qqq $(mode "$D/blob.qqq"), fake.jpg $(mode "$D/fake.jpg"), odd.sh $(mode "$D/odd.sh")"

# ---------------------------------------------------------------- EC08
new_sandbox EC08
if [ -n "${SFO_FOREIGN_DIR:-}" ]; then
  F="$SFO_FOREIGN_DIR"; how="a real file owned by $(stat -c %U "$F"/*.txt)"
  app "1\n$F\nn\n7\n3\n2\nyes\n8\n11\n"
else
  F="$D"; how="a stand-in chmod command that always refuses (simulation)"
  echo f >"$D/foreign.txt"; chmod 666 "$D/foreign.txt"; mkdir "$BOX/bin"
  printf '#!/bin/sh\necho "chmod: Operation not permitted" >&2\nexit 1\n' >"$BOX/bin/chmod"; /bin/chmod 755 "$BOX/bin/chmod"
  PATH="$BOX/bin:$PATH" app "1\n$D\nn\n7\n3\n2\nyes\n8\n11\n"
fi
check "failure shown" has "[FAILED]"
check "reason shown" has "Operation not permitted"
check "summary counts failure" has "Succeeded: 0   Failed: 1"
check "failure logged" grep -q "CHMOD FAILED" "$LOGS/audit.log"
check "file unchanged" is_mode "$(ls "$F"/*.txt)" 666
record "Failed permission change" "World-writable file; failure produced by $how" "Options 1, 7 (world-writable only), apply, yes, 8" \
  "Error reported and logged, no privilege escalation, file unchanged" "$(line 'Succeeded:'); mode still $(mode "$(ls "$F"/*.txt)")"

# ---------------------------------------------------------------- EC09
new_sandbox EC09; echo a >"$D/a.txt"
app "1\n$D\nn\n8\n8\n8\n9\n1\n5\n0\n11\n"
runs=$(find "$REP" -maxdepth 1 -name 'run_*' | wc -l); count=$(find "$REP" -type f | wc -l)
check "three separate run folders" [ "$runs" -eq 3 ]
check "21 report files" [ "$count" -eq 21 ]
check "previous report can be viewed" has "SCAN REPORT"
record "Repeated report generation and viewing" "One file" "Option 8 three times quickly, option 9" \
  "No report is overwritten; old reports open" "$runs run folders, $count files"

# ---------------------------------------------------------------- EC10
new_sandbox EC10; echo a >"$D/a.txt"; chmod 666 "$D/a.txt"
app "abc\n99\n\n1\n/no/such/dir\n1\n$D/a.txt\n1\n$D\nn\n7\n9\n7\n4\n50\n7\n1\n2\nno\n11\n"
check "invalid menu choice handled" has "Invalid choice. Please enter a number from 1 to 11."
check "missing path handled" has "Path does not exist"
check "file given as directory handled" has "Not a directory"
check "invalid file number handled" has "Invalid number: 50"
check "answer other than yes cancels" has "Cancelled. Nothing was changed."
check "file unchanged" is_mode "$D/a.txt" 666
app ""
check "end of input exits cleanly" [ "$RC" -eq 0 ]
record "Invalid input and cancelled confirmation" "One 666 file" "abc, 99, blank, bad paths, bad sub-menu values, 'no' at confirmation, then end of input" \
  "Messages shown, no crash, no change without 'yes'" "invalid inputs reported; a.txt still $(mode "$D/a.txt"); exit status $RC at end of input"

# ---------------------------------------------------------------- EC11
new_sandbox EC11
echo a >"$D/suid.txt"; chmod 4777 "$D/suid.txt"
echo b >"$BOX/other_name.txt"; chmod 666 "$BOX/other_name.txt"; ln "$BOX/other_name.txt" "$D/hard.txt"
app "1\n$D\nn\n7\n1\n11\n"
check "special bits preserved" is_mode "$D/suid.txt" 4777
check "hard-linked file untouched" is_mode "$BOX/other_name.txt" 666
check "both reported as left unchanged" has "Left unchanged for safety: 2"
app "1\n/etc\nn\n7\n11\n"
check "system directory refused" has "For safety, permissions cannot be changed in /etc"
record "Safety guards: special bits, hard links, system folders" "setuid file 4777; file with a second hard link outside the folder; /etc" "Options 1, 7" \
  "None of these is modified" "suid.txt $(mode "$D/suid.txt"), hard link $(mode "$BOX/other_name.txt"); /etc refused"

# ---------------------------------------------------------------- EC12
new_sandbox EC12; mkfifo "$BOX/pipe"; mkdir "$BOX/tmp"
TMPDIR="$BOX/tmp" SFO_CONFIG="$CONF" SFO_REPORTS_DIR="$REP" SFO_LOG_DIR="$LOGS" bash "$APP_DIR/main.sh" <"$BOX/pipe" >"$BOX/out" 2>&1 &
pid=$!; exec 9>"$BOX/pipe"; sleep 1; kill -TERM "$pid"; sleep 1; exec 9>&-; wait "$pid"; RC=$?
cat "$BOX/out" >"$TRANSCRIPT"; echo "[exit status $RC]" >>"$TRANSCRIPT"
check "exit status 130" [ "$RC" -eq 130 ]
check "message shown" has "Interrupted."
check "temporary files removed" [ -z "$(ls -A "$BOX/tmp")" ]
check "interruption logged" grep -q "interrupted by signal" "$LOGS/audit.log"
record "Interrupted execution" "Program waiting at the main menu" "SIGTERM (same handler as Ctrl+C)" \
  "Clean exit, temporary files removed, event logged" "exit status $RC; temp folder empty: $([ -z "$(ls -A "$BOX/tmp")" ] && echo yes || echo no)"

# ---------------------------------------------------------------- results
{
  echo "# Test Results"; echo
  echo "- Run on: $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo "- System: $(. /etc/os-release; echo "$PRETTY_NAME"), Bash $BASH_VERSION, user \`$(id -un)\` (uid $(id -u))"
  echo "- Totals: $PASS passed, $FAIL failed, $SKIP skipped"; echo
  echo "TC = main test case, EC = edge or error case."; echo
  echo "| ID | Objective | Status |"; echo "|---|---|---|"; cat "$SUMMARY"; cat "$DETAILS"
} >"$OUT/Test_Results.md"
echo; echo "Passed: $PASS  Failed: $FAIL  Skipped: $SKIP"
[ "$FAIL" -eq 0 ]
