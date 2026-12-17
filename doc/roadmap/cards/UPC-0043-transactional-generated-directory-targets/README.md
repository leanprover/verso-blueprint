# UPC-0043 Transactional Generated Directory Targets

Status: open
Kind: upstream-api
Priority: medium
Origin: upstream-lake
Last reviewed: 2026-12-17
Owner: none
Issue: none linked
PR: none linked
Upstream timing: next supported-toolchain bump
Removal target: publication and rollback in `src/VersoBlueprint/OutputTransaction.lean` and the CLI-to-generator lock handoff
Related cards: UPC-0039, UPC-0041

## Summary

Let a Lake target build a directory in a fresh location and publish it only
after the complete build action succeeds. A project can then render a site,
copy its assets and run its own checks before replacing the previous site.

## Impact

A generator can finish writing HTML and then fail a project check. Publishing
at the end of rendering would expose the rejected site. A late asset-copy
failure can likewise leave a slide deck pointing at missing preview chunks.

## Roadmap Decision

Propose this contract for Lake. Keep Blueprint's implementation until a build
system can provide the same guarantees for the entry points we support.

## Reproduction Status

The CLI regression builds a site with an old chapter, renders a replacement
and exits with code 17. It compares every published file with the previous
build, then retries successfully. The Lean tests distinguish a conflict
caught before publication from a failed third install after two replacements.
They also force a recovery failure and check that independent formats are
restored and the remaining backup survives. A separate test covers a failed
slide asset copy.

## Preliminary Analysis

The build action knows when all project checks have passed. A renderer sees
only its own output. The smallest useful target owns one directory exclusively.
Projects can put user files outside that directory or declare them as inputs
to copy into each generation. Blueprint applies this rule per format and
requires an explicit migration for existing unmarked directories.

## Scope Boundary

- [UPC-0039](../UPC-0039-atomic-file-staging-and-nofollow-io/README.md) covers portable Lean filesystem primitives.
- [UPC-0041](../UPC-0041-clean-multi-page-html-emission/README.md) covers Verso's section routes and HTML emission.
- Blueprint selects the outputs and validates their semantics. Lake would
  coordinate writers and publish the completed target.

## Related implementations

Beam's `Transaction.run` collects failures from a prepared recovery plan.
VIR's `NativePayload.promote` can replace a single verified directory.
Blueprint journals completed renames across multiple outputs. Compare these
approaches before choosing a shared Lean primitive. Verso's `manualMain`
can use it for standalone builds, while an embedding project needs to keep
publication pending until its own checks finish.

## Expected Behavior

- Prepare dependencies before taking the output lock. Serialize writers to
  the same resolved destination, including aliases.
- Give the action a fresh directory. Keep reusable caches outside it.
- On a nonzero exit, exception or failed validation, leave the previous
  target unchanged. A failed first build leaves no published target.
- On success, replace the declared output as a unit. A retry removes obsolete
  files in that target and leaves sibling targets alone.
- Roll back publication errors. Specify separately what concurrent readers
  can observe and what recovery is possible after process termination.

## Evidence

- [Blueprint PR #643](https://github.com/leanprover/verso-blueprint/pull/643) introduces the local transaction.
- [CLI failure and retry](../../../../tests/integration/check_vbp_failure_protocol.py)
- [Multi-format preflight and rollback](../../../../tests/VersoBlueprintTests/BlueprintMainWrapper.lean)
- [Slide asset failure](../../../../tests/VersoBlueprintTests/BlueprintSlides.lean)

## Current Workaround

[OutputTransaction](../../../../src/VersoBlueprint/OutputTransaction.lean)
stages output and reverses renames on failure. Readers can observe a rename
gap. The CLI holds the destination lock until the generator exits.

Remove the CLI handoff once the build system runs the complete action under
one lock. Retire local staging and rollback when direct generators and slide
decks also use that boundary. Preserve the refusal to replace
unmarked directories and warnings about user additions during migration.
