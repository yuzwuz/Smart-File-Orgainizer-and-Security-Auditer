# Operating Systems Concepts and Where They Appear

| Concept | Plain explanation | In the code |
|---|---|---|
| Linux file system | One tree starting at `/`. Names in directories point to inodes. | `resolve_directory` in scanner.sh |
| Directory traversal | Visiting a folder and everything below it. | `find -P` in `scan_directory` |
| File metadata | Information about a file: size, owner, mode, times. | `stat --printf` in `scan_directory` |
| File permissions | Bits that say who may do what. | permissions.sh |
| Read, write, execute | 4, 2, 1. On a directory they mean list, change entries, enter. | `describe_digit`, `show_permission_help` |
| Owner, group, others | Three sets of users, checked in that order. | `explain_mode` |
| Octal notation | One digit per set: 6 = 4+2 = rw. | `perm_string` |
| chmod | Changes the mode. Only the owner or root may do it. | `apply_one` in permission_manager.sh |
| stat | Reads the inode information. | scanner.sh and the verification in `apply_one` |
| Access control | The kernel refuses operations the user has no right to. | error handling in `apply_one`, access errors in the scan |
| Shell scripting | Functions, arrays, case, pipes, redirection, traps. | main.sh, utils.sh |
| File handling | Reading line by line, safe writing, temporary files. | `load_config`, `save_config` |
| Security auditing | Comparing the real state with a rule and explaining differences. | security_audit.sh |
| Directory management | Creating unique report folders. | `new_run_directory` |
| Links | A symbolic link stores a path. Hard links are extra names for one inode. | `SYMLINKS`, `F_LINKS` |
| Signals | Messages to a process, such as Ctrl+C (SIGINT). | `trap` in `init_runtime` |
