---
title: "Demonstration and Viva Guide"
subtitle: "Smart File Organizer with Permission Auditing, CSC322"
---

# Before the demo
Run these in your VirtualBox Ubuntu, from your home folder, and practise once.

```
cd ~/Smart-File-Organizer
bash tests/create_test_files.sh
bash tests/run_tests.sh
```

Recreate the sample files again just before presenting, so the unsafe permissions are back.

# Demonstration sequence (about 7 minutes)

| Step | Do | Say |
|---|---|---|
| 1 | Open Ubuntu and a terminal | Normal user, no internet needed |
| 2 | `cd ~/Smart-File-Organizer`, then `ls -l test_files/documents` | Point at notes.pdf with rwxrwxrwx |
| 3 | `./main.sh` | Eleven options, each backed by a module |
| 4 | 1, `test_files`, n | find walks the tree, stat reads metadata |
| 5 | 2, then 5 to list Scripts, then 0 | runme has no extension but is detected from content |
| 6 | 3, then 4 | Sizes compared in bytes; age from modification time |
| 7 | 5, 2, then 3 and a file number, then 0 | Explain rwx for owner, group, others |
| 8 | 6, n | Four world-writable files and why each is risky |
| 9 | 7, 1, 1 | Tighten only, dry run: nothing changes |
| 10 | 7, 1, 2, `yes` | Applied and verified with stat |
| 11 | 8, then 9, choose the run and security_audit.txt, 0, 0 | Reports are time-stamped |
| 12 | 11, then `ls -l test_files/documents` and `tail logs/audit.log` | Show the real change and the log |

If asked for a script to become 755: run option 7, full policy, and point at the line marked as adding permissions.

# Suggested contribution split
This is only a suggestion. Change it to match what each of you really did, and make sure both can explain every module.

- Yousaf: scanner, categorizer, size and age analysis, testing.
- Anas: permissions, security audit, permission manager, configuration, reports.

# Viva questions and answers

**1. What does the project do?** It scans a directory tree, categorizes files, audits their permissions, applies approved changes and reports world-writable files.

**2. How is it structured?** main.sh loads ten modules, each with one job. Only permission_manager.sh calls chmod.

**3. How is data shared between modules?** Through parallel Bash arrays. Index i in every array describes the same file.

**4. How does directory traversal work here?** `find -P` visits every entry below the chosen folder without following symbolic links.

**5. Why NUL separators?** A filename may contain spaces or newlines but never a NUL byte, so names cannot be split wrongly.

**6. What does stat give you?** Mode, size, modification time, owner, group, link count and name.

**7. What does the file command add?** It looks at content, so a script without an extension is still recognised.

**8. What do 644 and 755 mean?** 644 is rw- for the owner and r-- for group and others. 755 is rwx for the owner and r-x for the rest.

**9. How do you detect a world-writable file?** A bitwise AND of the mode with octal 002. A non-zero result means others may write.

**10. Is every world-writable file exploitable?** Not necessarily. A user must also be able to reach it through the parent directories, and ACLs or mount options matter.

**11. Why is 777 dangerous?** Any user who can reach the file may change it, and it is marked executable for everyone.

**12. Who can run chmod on a file?** Its owner or root.

**13. What happens if chmod fails?** The error is shown and logged, the file is left as it is and the program continues. It never uses sudo.

**14. How do you know a change worked?** The program reads the mode again with stat and compares it with the target.

**15. Why not give every .sh file 755?** An extension does not prove intent. We require a `#!` line; a library file stays 644.

**16. What happens to unknown file types?** No automatic profile. Only others-write is removed if present.

**17. What is the difference between tighten only and full policy?** Tighten uses current AND recommended, so bits can only be removed. Full policy sets the recommended mode and may add bits.

**18. Why skip symbolic links and hard links?** chmod on a link would affect its target, and a hard-linked inode may have a name outside the selected folder.

**19. What are setuid, setgid and the sticky bit?** Setuid and setgid run a program with the file owner's or group's identity (setgid on a folder makes new files inherit the group). Sticky on a folder lets users delete only their own files. We leave such files for manual review.

**20. Why is the configuration file not sourced?** Sourcing would execute any command written in it. We read KEY=VALUE lines and validate each.

**21. Why not use eval?** It would let data such as a filename be run as code.

**22. What does `set -u -o pipefail` do?** It makes unset variables an error and makes a pipeline fail if any part fails. We avoid set -e so one bad file does not close the menu.

**23. What is trap used for?** To remove temporary files on exit and to record an interruption from Ctrl+C or SIGTERM.

**24. How was it tested?** An automated script pipes input into the real program and checks output and file modes: 17 cases including empty folders, awkward names, symlinks and failed changes.

**25. Is there any race condition?** A very small one between the last check and chmod. We recheck type, location, mode and link count immediately before the change.

**26. How are reports protected from overwriting?** Each run creates a new time-stamped folder, with a counter if two runs share a second.

**27. What would you improve?** Audit directory permissions and ACLs, add undo from the log, exclusion patterns and faster scanning.

**28. What is the difference between modification time and change time?** mtime changes when contents change. ctime changes when the inode changes, for example after chmod. We use mtime for age.
