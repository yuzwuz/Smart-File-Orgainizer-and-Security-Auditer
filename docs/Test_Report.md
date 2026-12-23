# Test Results

- Run on: 2026-12-05 23:56:59 PKT
- System: Ubuntu 24.04.5 LTS, Bash 5.2.21(1)-release, user `tester` (uid 30033)
- Totals: 17 passed, 0 failed, 0 skipped

TC = main test case, EC = edge or error case. EC01 (empty directory) and EC02 (filenames with spaces) are the two edge cases required by the specification.

These results were produced on Ubuntu 24.04.5 in a cloud container, not in VirtualBox. Rerun the suite in your VM before submission.

During development two checks in the test script itself were wrong on the first run: the report-viewing case opened the wrong file number, and the interrupt case wrote to a pipe after the program had already exited. Both were corrected and the whole suite rerun. The figures below are from the final run. Terminal screenshot of a suite run: `screenshots/12_tests.png` (that run, as user `student`, used the simulated chmod failure in EC08; the run recorded here used a real root-owned file).

Paths under `/tmp` in the transcripts are temporary sandboxes created by the suite and removed afterwards.

| ID | Objective | Status |
|---|---|---|
| TC01 | Normal directory scanning | PASS |
| TC02 | File type categorization | PASS |
| TC03 | File size and age analysis, including boundaries | PASS |
| TC04 | Permission auditing and world-writable detection | PASS |
| TC05 | Approved permission change with dry run and verification | PASS |
| EC01 | Edge case: empty directory | PASS |
| EC02 | Edge case: filenames with spaces and special characters | PASS |
| EC03 | Edge case: inaccessible directory | PASS |
| EC04 | Edge case: symbolic links | PASS |
| EC05 | Missing configuration file | PASS |
| EC06 | Invalid and changed configuration values | PASS |
| EC07 | Unknown, extensionless and ambiguous files | PASS |
| EC08 | Failed permission change | PASS |
| EC09 | Repeated report generation and viewing | PASS |
| EC10 | Invalid input and cancelled confirmation | PASS |
| EC11 | Safety guards: special bits, hard links, system folders | PASS |
| EC12 | Interrupted execution | PASS |

## TC01: Normal directory scanning

- **Initial conditions:** Sample tree created by create_test_files.sh
- **Input:** Option 1, sample path, y (show details)
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** All accessible files and folders are found: 19 files, 8 subdirectories
- **Actual result:** Regular files : 19; Subdirectories : 8; Access errors : 0
- **Status:** PASS
- **Evidence:** `tests/results/TC01.log`

```
    ok    file count equals independent find count (19)
    ok    directory count equals independent find count (8)
    ok    metadata shows owner
    ok    program exits cleanly
```

## TC02: File type categorization

- **Initial conditions:** Documents, images, videos, audio, scripts, an archive and unknown files
- **Input:** Options 1, 2, 5 (list Scripts), 8
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Documents=6 Images=2 Videos=3 Audio=1 Scripts=4 Archives=1 Other=2
- **Actual result:** Documents=6 Images=2 Videos=3 Audio=1 Scripts=4 Archives=1 Other=2 
- **Status:** PASS
- **Evidence:** `tests/results/TC02.log`

```
    ok    Documents count is 6
    ok    Images count is 2
    ok    Videos count is 3
    ok    Audio count is 1
    ok    Scripts count is 4
    ok    Archives count is 1
    ok    Other count is 2
    ok    script without extension is detected from content
```

## TC03: File size and age analysis, including boundaries

- **Initial conditions:** Files of 1048575, 1048576, 104857600 and 104857601 bytes; ages 6, 8 and 31 days and one future date
- **Input:** Options 1, 3, 4
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Small=5 Medium=2 Large=1; Recent=5 Older=1 VeryOld=1 Unknown=1
- **Actual result:** Small (< 1.0 MB) : 5; Medium (1.0 MB to 100.0 MB) : 2; Large (> 100.0 MB) : 1; Recent (within 7 days) : 5; Older (7 to 30 days) : 1; Very Old (more than 30 days) : 1; Unknown (future or unreadable time) : 1
- **Status:** PASS
- **Evidence:** `tests/results/TC03.log`

```
    ok    5 small files
    ok    2 medium files (both boundaries)
    ok    1 large file
    ok    total bytes correct
    ok    5 recent files
    ok    1 older file
    ok    1 very old file
    ok    future timestamp reported as unknown
```

## TC04: Permission auditing and world-writable detection

- **Initial conditions:** plain.txt 644, tool.sh 755, open.txt 777
- **Input:** Options 1, 5 (show all), 6
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** 644 and 755 are compliant; only open.txt is world-writable; nothing is modified
- **Actual result:** COMPLIANT 2; --- World-writable files: 1 ---; open.txt mode after audit 777
- **Status:** PASS
- **Evidence:** `tests/results/TC04.log`

```
    ok    two files compliant
    ok    one world-writable file
    ok    777 file is identified
    ok    644 shown symbolically
    ok    audit changed nothing
```

## TC05: Approved permission change with dry run and verification

- **Initial conditions:** notes.pdf with mode 777
- **Input:** Options 1, 7, full policy, dry run; then again with apply and 'yes'; option 8
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Dry run leaves 777; after approval chmod sets 644, verified and logged
- **Actual result:** after dry run 777; after apply 644; Succeeded: 1 Failed: 0
- **Status:** PASS
- **Evidence:** `tests/results/TC05.log`

```
    ok    dry run shows the command
    ok    dry run changes nothing
    ok    operation verified
    ok    mode is now 644
    ok    operation recorded in log
    ok    operation listed in audit_log.txt
```

## EC01: Edge case: empty directory

- **Initial conditions:** Directory with no entries
- **Input:** Options 1 to 8 in turn, then 11
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Clear message, no crash, empty reports can still be generated
- **Actual result:** Regular files : 0; No regular files were found in this directory.; exit status 0
- **Status:** PASS
- **Evidence:** `tests/results/EC01.log`

```
    ok    empty message shown
    ok    zero files
    ok    no changes offered
    ok    seven reports created
    ok    no shell errors
    ok    exit status 0
```

## EC02: Edge case: filenames with spaces and special characters

- **Initial conditions:** 10 files whose names contain spaces, quotes, comma, $( ), ;, *, leading dash, newline and =
- **Input:** Options 1, 7 (tighten), apply, yes, 8
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** All processed as single files, none executed, valid CSV escaping
- **Actual result:** Regular files : 10; Succeeded: 10 Failed: 0; files not 644: 0
- **Status:** PASS
- **Evidence:** `tests/results/EC02.log`

```
    ok    all 10 files found
    ok    all 10 changes succeeded
    ok    every file is now 644
    ok    no text in a filename was executed
    ok    CSV doubles embedded quotes
```

## EC03: Edge case: inaccessible directory

- **Initial conditions:** Subfolder 'locked' with mode 000
- **Input:** Options 1, 6, y
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Scan continues and reports the folder that could not be read
- **Actual result:** Regular files : 1; Access errors : 1; ! find: '/tmp/tmp.Dv9yOnm63h/EC03/data/locked': Permission denied
- **Status:** PASS
- **Evidence:** `tests/results/EC03.log`

```
    ok    scan finishes and finds the visible file
    ok    one access error
    ok    listed in security audit
```

## EC04: Edge case: symbolic links

- **Initial conditions:** Links to an outside file, an outside folder and a missing target
- **Input:** Options 1, 7, full policy, apply, yes
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Links are listed, not followed; nothing outside the selected folder changes
- **Actual result:** Symbolic links : 3 (listed only, never followed or changed); inside.txt 644; outside target 777
- **Status:** PASS
- **Evidence:** `tests/results/EC04.log`

```
    ok    three links counted
    ok    only the inside file is scanned
    ok    inside file fixed
    ok    file outside the selection untouched
```

## EC05: Missing configuration file

- **Initial conditions:** Configuration file removed
- **Input:** Options 1, 5, 10 (show policy)
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Warning, safe defaults used, audit works
- **Actual result:** WARNING: Configuration file not found or unreadable; safe default policy is in use; DOCUMENT_PERMISSION = 644
- **Status:** PASS
- **Evidence:** `tests/results/EC05.log`

```
    ok    warning shown
    ok    defaults loaded
    ok    audit still works
```

## EC06: Invalid and changed configuration values

- **Initial conditions:** Config with 777, abc, unsafe private mode, negative days, command text and a junk line
- **Input:** Option 10: show, change DOCUMENT to 777 (rejected) then 640
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Invalid values replaced by defaults, nothing executed, valid change saved
- **Actual result:** 6 warnings; saved line: DOCUMENT_PERMISSION=640
- **Status:** PASS
- **Evidence:** `tests/results/EC06.log`

```
    ok    world-writable policy rejected
    ok    bad value rejected
    ok    private policy protected
    ok    configuration text is never executed
    ok    valid change saved
```

## EC07: Unknown, extensionless and ambiguous files

- **Initial conditions:** blob.qqq, noext (text), fake.jpg containing a script, executable odd.sh without #!
- **Input:** Options 1, 5, 7, full policy
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** No automatic profile for unknown or doubtful files
- **Actual result:** UNCERTAIN 3; blob.qqq 640, fake.jpg 755, odd.sh 755
- **Status:** PASS
- **Evidence:** `tests/results/EC07.log`

```
    ok    unknown extension left unchanged
    ok    disguised program left for review
    ok    executable script without #! left for review
    ok    three files uncertain
```

## EC08: Failed permission change

- **Initial conditions:** World-writable file; failure produced by a real file owned by root
- **Input:** Options 1, 7 (world-writable only), apply, yes, 8
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Error reported and logged, no privilege escalation, file unchanged
- **Actual result:** Succeeded: 0 Failed: 1; mode still 666
- **Status:** PASS
- **Evidence:** `tests/results/EC08.log`

```
    ok    failure shown
    ok    reason shown
    ok    summary counts failure
    ok    failure logged
    ok    file unchanged
```

## EC09: Repeated report generation and viewing

- **Initial conditions:** One file
- **Input:** Option 8 three times quickly, option 9
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** No report is overwritten; old reports open
- **Actual result:** 3 run folders, 21 files
- **Status:** PASS
- **Evidence:** `tests/results/EC09.log`

```
    ok    three separate run folders
    ok    21 report files
    ok    previous report can be viewed
```

## EC10: Invalid input and cancelled confirmation

- **Initial conditions:** One 666 file
- **Input:** abc, 99, blank, bad paths, bad sub-menu values, 'no' at confirmation, then end of input
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Messages shown, no crash, no change without 'yes'
- **Actual result:** invalid inputs reported; a.txt still 666; exit status 0 at end of input
- **Status:** PASS
- **Evidence:** `tests/results/EC10.log`

```
    ok    invalid menu choice handled
    ok    missing path handled
    ok    file given as directory handled
    ok    invalid file number handled
    ok    answer other than yes cancels
    ok    file unchanged
    ok    end of input exits cleanly
```

## EC11: Safety guards: special bits, hard links, system folders

- **Initial conditions:** setuid file 4777; file with a second hard link outside the folder; /etc
- **Input:** Options 1, 7
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** None of these is modified
- **Actual result:** suid.txt 4777, hard link 666; /etc refused
- **Status:** PASS
- **Evidence:** `tests/results/EC11.log`

```
    ok    special bits preserved
    ok    hard-linked file untouched
    ok    both reported as left unchanged
    ok    system directory refused
```

## EC12: Interrupted execution

- **Initial conditions:** Program waiting at the main menu
- **Input:** SIGTERM (same handler as Ctrl+C)
- **Execution command:** `bash tests/run_tests.sh` (this case pipes the input into `./main.sh`)
- **Expected result:** Clean exit, temporary files removed, event logged
- **Actual result:** exit status 130; temp folder empty: yes
- **Status:** PASS
- **Evidence:** `tests/results/EC12.log`

```
    ok    exit status 130
    ok    message shown
    ok    temporary files removed
    ok    interruption logged
```
