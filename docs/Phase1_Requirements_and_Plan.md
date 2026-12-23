# Phase 1: Requirements and Plan

## Understanding
A local, offline Bash tool that scans real directories, categorizes files by type, size and age, audits and applies permission profiles, and reports world-writable files.

## Functional requirements
FR1 menu; FR2 recursive scan and metadata; FR3 type categories; FR4 size analysis; FR5 age analysis; FR6 permission audit; FR7 configurable policy; FR8 approved chmod with dry run, verification and log; FR9 security audit; FR10 seven reports.

## Non-functional requirements
Offline; runs as a normal user on Ubuntu; modular and commented; safe with unusual names; no symlink following; no silent changes; handles errors without crashing.

## Architecture, folders and modules
See `System_Design.pdf`, `diagrams/` and the README.

## Permission policy
See the configuration table in the README. Execute permission needs a `#!` line; private files get 600; unknown types get no profile.

## Development and testing strategy
Module by module, then integration, then automated tests as a non-root user, then a rerun from a clean copy.

## Traceability
| Component (marks) | Evidence |
|---|---|
| Design and planning (5) | docs/diagrams, docs/System_Design.pdf, this file |
| Implementation (10) | main.sh, modules, config |
| Testing and validation (5) | tests/, docs/Test_Report.md |
| Documentation and report (3) | code comments, README.md, Project_Report.pdf, screenshots |
| Demo and viva (2) | docs/Demo_and_Viva_Guide |
