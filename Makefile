CC ?= cc

symbols:
	bash tests/symbols.sh

arena-reclaim:
	bash tests/arena_reclaim.sh

task-arena:
	bash tests/task_arena.sh

task-allocator:
	bash tests/task_allocator.sh

tasks-threads:
	bash tests/tasks_threads.sh

parallel-for:
	bash tests/parallel_for.sh

beginner-kit:
	bash tests/beginner_kit.sh

parked:
	bash tests/parked.sh

surface-coverage:
	sh tools/surface_coverage.sh

surface-audit:
	bash tools/surface_audit.sh --strict

diagnostics:
	bash tests/diagnostics.sh

# The branch-codegen control pins this load-independent instruction invariant:
# a regression would return the same answer but emit more instructions.
codegen-branch:
	bash tests/codegen_branch.sh

# The bounds-fact elimination must preserve program meaning. Every case compiles
# twice — with the fact proven and refused — and the two outputs must agree.
codegen-bce:
	bash tests/codegen_bce.sh

# The literal-byte store control checks the immediate instruction and unchanged
# output; a runtime-only oracle would not detect a missed codegen optimization.
codegen-stori:
	bash tests/codegen_stori.sh

# A proven constant-byte fill becomes a movdqu run plus a byte tail. The range
# is the whole claim, so
# the gate checks the bytes back through a read loop and counts the vector, the tail and
# the surviving byte loops of every shape the analysis has to refuse.
codegen-sse2:
	bash tests/codegen_sse2.sh

llm-refs:
	bash tests/llm_refs.sh

llm-baseline:
	./tools/llm_baseline.sh

.PHONY: symbols arena-reclaim task-arena task-allocator tasks-threads parallel-for beginner-kit parked surface-coverage surface-audit diagnostics codegen-branch codegen-bce codegen-stori codegen-sse2 test-native surface-exists install-check intersections runtime-limits truncation mutation limits boot control-native budget docs seedc-io seedc-net seedc-alloc codegen-native gates gates-fast r8 r8-cold r8-nodeps r8-control r8h5 fuzz-native seedbuild seed-deps libs

test-native:
	bash tests/run_tests_native.sh

surface-exists:
	bash tests/surface_exists.sh

install-check:
	bash tests/install.sh

intersections:
	bash tests/intersections.sh

runtime-limits:
	bash tests/runtime_limits.sh

truncation:
	bash tests/truncation.sh

mutation:
	bash tests/mutation.sh

limits:
	bash tests/limits.sh

boot:
	bash tests/boot.sh

# Aggregate gate: everything cheap enough to run on every change.
# The prototype-era legs (test, control, parser, fuzz, simt-opencl,
# thread-errors) were retired with Python removal slice N9-P7: the native
# twins run_tests_native.sh, negative_control_native.sh and fuzz_native.sh
# cover the same contracts, codegen_division.sh holds the division bytes
# claims, and the codegen invariants sit in tests/codegen_*.sh.
gates-fast:
	+@$(MAKE) --no-print-directory -j1 test-native surface-exists install-check intersections runtime-limits truncation mutation limits symbols arena-reclaim task-arena task-allocator tasks-threads parallel-for beginner-kit parked surface-coverage surface-audit diagnostics codegen-branch codegen-bce codegen-stori codegen-sse2 llm-refs control-native seed0-diff fuzz-native seedc-io seedc-net seedc-alloc ffi codegen-native r8-control seed-deps
	@echo "gates-fast: ok"

# Full gate: includes R8 and self-host, both compiled by the native seedc
# built from this tree (cache hit: a few minutes; cold build: the chain
# cc -> seed0 -> S1 runs in seconds, not the old Python cocoon).
gates: gates-fast
	+@$(MAKE) --no-print-directory -j1 r8 r8h5 seedbuild
	@echo "gates: ok"

fuzz-native:
	bash tests/fuzz_native.sh

# stage-0 differential gate (P2d): seed0 vs reviewed goldens, direct runs,
# negatives and the seedc corpus. Wired back in 2026-11-10 after it sat
# un-wired while the corpus was translated, which let the goldens rot.
seed0-diff:
	+@$(MAKE) --no-print-directory -C bootstrap seed0
	bash bootstrap/tests/run_diff.sh

control-native:
	bash tests/negative_control_native.sh

budget:
	bash tools/concept_budget.sh

docs:
	bash tools/doc_consistency.sh

seedc-io:
	bash tests/seedc_io.sh

seedc-net:
	bash tests/seedc_net.sh

ffi:
	bash tests/ffi.sh

codegen-native:
	bash tests/codegen_division.sh

seedc-alloc:
	bash tests/seedc_alloc.sh

# N0.3 — store/cache integrity of tools/seedbuild.sh (shell twins of the
# Python-era regressions retired in N9 P7). Cold-chain cost: ~1 min.
seedbuild:
	bash tests/seedbuild.sh

# N0.3 — dependency ancestry, divergent lock and store integrity (shell twin).
seed-deps:
	bash tests/seeddeps.sh

# Consumer libraries (optional sibling). Their tests drive the resource and
# error surfaces; skipped when the checkout has no ../seed-libs.
libs:
	@if [ -x ../seed-libs/run-tests.sh ]; then \
	  bash ../seed-libs/run-tests.sh; \
	else \
	  echo "libs: ../seed-libs not present (skipped)"; \
	fi

r8:
	bash experiments/r8/run.sh

r8-control:
	bash tests/test_r8_gate.sh

# N9 P3/P4 — cold bootstrap chain gate (Milestone A): cc -> seed0 -> S1 ->
# S2 -> S3 with no Python in the chain, corpus through the chain, provenance.
r8-cold:
	bash experiments/r8/coldchain.sh

# N9 P6 — Milestone B gate: the required paths (r8, test-native,
# control-native, r8-cold) run inside a PATH sandbox with no Python binary.
r8-nodeps:
	bash experiments/r8/nodeps.sh

# R8h5 — self-host gate: seedc compiles itself and the generated binary
# compiles the corpus.
r8h5:
	bash experiments/r8/selfhost.sh

