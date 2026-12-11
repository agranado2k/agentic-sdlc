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
