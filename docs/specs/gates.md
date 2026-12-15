# Gates

The kit's living spec for the **gates** area: each kit gate's **gate mode**,
`off`, `observe` or `enforce`, read from the **gates policy** at the base;
the **gate escape** in `enforce`; and the **verification stamp** every commit
carries, held by the **commit gate** against the **suite runner**'s record.
ADR-0058 is the schema the area stands on; the file's format is the starter a
consumer gets, `templates/docs/specs/README.md`.

Seeded by T-133 from PRD-19's Requirements (factory item, D-05), keeping its
numbers R1 to R24; each requirement joins this file with the ticket that
delivers it — R7 and R8 with T-137, R9 with T-138, R10 to R12, R14, R15 and
R24 with T-134, R13 with T-136, R16, R17 and R23 with T-139, R18 to R20 with
T-140, R21 and R22 with T-135. Outside this file a requirement is cited as
`gates/R<n>`, and the docs gate fails one that no suite under `tests/` names.
The kit's own: bootstrap strips it, so no consumer inherits a spec whose
tests it does not have.

R1. The kit SHALL keep one gates policy naming each gate's mode, one of `off`, `observe` or `enforce`. [UC1 1]
R2. A gate SHALL read its mode from the gates policy at the base branch, through the policy reader. [UC1 1]
R3. IF the gates policy cannot be read at the base, or names a mode outside the three, THEN the gate SHALL run in `enforce` and say so on stderr. [UC1 1b]
R4. WHILE a gate is `off`, it SHALL let every change through and record nothing. [UC1 1a]
R5. WHILE a gate is `observe`, it SHALL let every change through, and SHALL record one `gate.observe` event naming the gate, the subject and the reason for each change it would have blocked. [UC1 3; UC3 3]
R6. WHILE a gate is `enforce`, it SHALL refuse each change it judges blocked and record one `gate.block` event naming the gate, the branch and the reason. [UC2 2, 3; UC3 1a]
