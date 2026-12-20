# Distribution

The kit's living spec for the **distribution** area: how the kit reaches a
person — the `agentic-sdlc` program that carries it, and, as later slices
land, its install, its nudge and its update. ADR-0050 is the decision the
program stands on; the file's format is the starter a consumer gets,
`templates/docs/specs/README.md`.

Seeded by T-106 from PRD-17's Requirements (factory item, D-05), keeping its
numbers; each requirement joins this file with the ticket that delivers it.
Outside this file a requirement is cited as `distribution/R<n>`, and the docs
gate fails one that no suite under `tests/` names. The kit's own: bootstrap
strips it, so no consumer inherits a spec whose tests it does not have.

R1. The kit SHALL publish, for each release tag, the program built for linux-x86_64, linux-aarch64, macos-x86_64 and macos-aarch64, and one `SHA256SUMS` file covering them. [UC6 3]
R2. The program SHALL run with no Rust toolchain and no language runtime installed. [UC1 4]
R3. The program SHALL carry the kit's files for the version it reports, and SHALL report that version with `agentic-sdlc version`. [UC4 2]
R4. WHEN the program is built with `cargo install --git <the kit> --tag <version>`, it SHALL report that version and carry the same kit files as the ready-built file of that tag. [UC4 Accept]
R5. WHEN the operator runs `agentic-sdlc bootstrap`, the program SHALL unpack the kit files it carries and run their own `bootstrap.sh`, producing the same project, file for file, that running that `bootstrap.sh` from a clone of the same tag produces. [UC1 5]
R12. WHEN a kit command runs and the program has not checked the release feed that calendar day, the program SHALL check it and, if a newer release exists, print one nudge line on stderr naming both versions and the update command. [UC2 2]
R13. The program SHALL check the release feed at most once per calendar day. [UC2 3]
R14. IF the release feed cannot be reached, THEN the program SHALL print nothing about releases, and the command's output and exit status SHALL be unchanged. [UC2 2a]
R15. IF the project's shared-layer version is newer than the program's, THEN the program SHALL print one warning naming both versions. [UC2 2b]
R16. WHEN the developer runs `agentic-sdlc update`, the program SHALL print the releases between the project's version and the newest, their notes and their migrations, and SHALL change nothing before the developer answers `yes`. [UC3 2, 3a]
R17. WHEN the developer answers `yes`, the program SHALL download the new program, check its checksum, and replace itself only when it matches. [UC3 4, 4a]
R18. WHEN the program has replaced itself, it SHALL create a branch named for the new version and run each release's migration in version order on it, committing each migration separately. [UC3 5, 6]
R19. IF a shared-layer file a migration would overwrite differs from the copy its old release shipped, THEN the migration SHALL stop, name the file, show the difference, and commit nothing for that migration. [UC3 5a]
R20. IF the project is older than the first release that ships the program, THEN `update` SHALL name the last release whose `UPDATING.md` recipe applies by hand, and stop. [UC3 5b]
R21. WHEN `sh scripts/trace.sh emit` runs, it SHALL forward its arguments to `agentic-sdlc trace emit`, which SHALL write the same event and exit with the same status the sh writer did. [UC5 2, 3]
R22. IF the program is not installed, THEN `sh scripts/trace.sh emit` SHALL print one line naming the install command and exit non-zero, writing no event. [UC5 2a]
R23. The trace's existing suite SHALL pass unchanged against the forwarding `trace.sh`. [UC5 Accept]
R24. WHEN a merge lands on the project's default branch, the program SHALL check the release feed and, if a newer release exists, offer `agentic-sdlc update`, changing nothing before a `yes`. [UC2 1a]
