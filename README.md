# Smart File Organizer with Permission Auditing

CSC322 Operating Systems, Project #2. COMSATS University Islamabad, Department of Computer Science. Marks: 25.

Members: Yousaf Samiullah (FA24-BCS-122), Anas Khalid (FA24-BCS-018)

## Description
An offline Bash application that scans a directory tree, categorizes files by type, size and age, audits permissions, applies permission profiles after approval and reports world-writable files.

## Problem statement
Files often carry wrong permissions, such as documents at 777. Checking them one by one is slow and easy to get wrong.

## Objectives
Scan real directories, categorize files, audit and fix permissions safely, and produce reports.

## Features
Recursive scan with metadata; seven type categories; size and age analysis; permission audit with explanations; world-writable detection; editable policy; dry run, confirmation and verification; seven reports per run; permanent audit log.

## Technologies and prerequisites
Ubuntu Linux (tested on 24.04.5), Bash 4.3 or newer, and `find stat chmod file du awk grep sort date mkdir cp mv xargs realpath mktemp`.

## Installation
Copy the zip into your Ubuntu **home folder**. Do not run it from a VirtualBox shared folder or a Windows drive, because `chmod` may have no effect there.

```bash
cd ~
unzip Smart-File-Organizer.zip
cd Smart-File-Organizer
chmod +x main.sh tests/*.sh
command -v file || sudo apt install file     # only if missing; needs internet once
bash tests/create_test_files.sh              # rebuilds sample data with correct modes and dates
```

## Execution
```bash
./main.sh              # normal use
./main.sh --dry-run    # applying changes is disabled
./main.sh --help
```

## Usage
| Option | Action |
|---|---|
| 1 | Scan a directory, for example `test_files` |
| 2 | Category counts and file lists |
| 3, 4 | Size and age analysis |
| 5 | Permission audit, per-file explanation, rwx help |
| 6 | World-writable files and full security audit |
| 7 | Apply permissions: choose a mode, read the preview, dry run or type `yes` |
| 8, 9 | Generate and view reports |
| 10 | Show or change the policy |
| 11 | Exit |

Modes in option 7: **tighten only** (removes permissions, never adds), **full policy** (sets the recommended mode; additions are labelled), **world-writable only**, and **choose files**.

## Configuration
Edit `config/permissions.conf` or use option 10. The file is parsed, never executed. Invalid values are replaced by safe defaults with a warning.

| Setting | Default |
|---|---|
| DOCUMENT, IMAGE, VIDEO, AUDIO, ARCHIVE, SOURCE `_PERMISSION` | 644 |
| SCRIPT_PERMISSION (needs a `#!` line) | 755 |
| PRIVATE_PERMISSION | 600 |
| PRIVATE_PATTERNS | id_rsa, id_ed25519, *.key, *.pem, .env, *secret*, *password*, *private* |
| SMALL_LIMIT_BYTES, LARGE_LIMIT_BYTES | 1048576, 104857600 |
| RECENT_DAYS, OLD_DAYS, TOP_N | 7, 30, 5 |

Policies that are world-writable, remove owner read, or give others access to private files are rejected.

### Audit statuses
COMPLIANT (matches), WORLD-WRITABLE (others can write), PERMISSIVE (more than policy), RESTRICTIVE (stricter, not a risk), UNCERTAIN (needs a human decision).

## Safety rules
Nothing changes without typing `yes`. Contents and ownership are never changed and nothing is deleted from scanned folders. Symbolic links are not followed. Files with several hard links or with setuid, setgid or sticky bits are skipped. Changes in `/`, `/home`, your home folder itself and system directories are refused. No sudo is needed.

## Testing
```bash
bash tests/run_tests.sh          # run as a normal user
```
17 cases; results in `tests/results/Test_Results.md`, recorded copy in `docs/Test_Report.md`. The rerun overwrites `tests/results`.

Optional, to make EC08 use a real permission error instead of a simulated one:
```bash
mkdir -p ~/foreign && echo x | sudo tee ~/foreign/root_file.txt >/dev/null
sudo chmod 666 ~/foreign/root_file.txt
SFO_FOREIGN_DIR=~/foreign bash tests/run_tests.sh
sudo rm ~/foreign/root_file.txt && rmdir ~/foreign
```

## Project structure
```
main.sh                  menu and start-up
config/permissions.conf  policy
modules/                 utils, config, scanner, categorizer, size_analyzer,
                         age_analyzer, permissions, security_audit,
                         permission_manager, report_generator
test_files/              sample data
tests/                   create_test_files.sh, run_tests.sh, results/
reports/                 one folder per run (two examples included)
logs/audit.log           created on first run
screenshots/             terminal captures
docs/                    design, diagrams, test report, guides
Project_Report.pdf       final report (.docx is the editable copy)
```

## Sample output
```
--- Permission audit summary ---
  COMPLIANT        12
  WORLD-WRITABLE   4
  PERMISSIVE       1
  RESTRICTIVE      1
  UNCERTAIN        1
  TOTAL            19
```

## Known limitations
- Directory permissions, ACLs and mount options are not audited.
- Age uses modification time only.
- 5,000 small files took about 14 seconds on a two-core test machine.
- Do not apply changes to a folder that an untrusted user is modifying at the same time.
- Sample media files are tiny stand-ins with correct file headers. The two large ones are sparse files.
- Tested on Ubuntu 24.04.5 in a cloud container. It has not been run inside VirtualBox by the author of these results.
