CC ?= cc
JOBS ?= 1

# One toolchain build shared by the gate tiers. The cold chain is still a
# separate gate (cold-chain); the behavior gates reuse these binaries.
BUILD_DIR := .build
UNAME_S := $(shell uname -s)
SEED0_BIN := $(abspath $(BUILD_DIR)/seed0)
SEEDC_BIN := $(abspath $(BUILD_DIR)/seedc)
SEEDC_SELF := $(abspath $(BUILD_DIR)/seedc-self)
SEEDBUILD_SD := $(abspath tools/seed/seedbuild.sd)
SEED_PROJECT_BIN := $(abspath $(BUILD_DIR)/seed_project)
SEEDDEPS_BIN := $(abspath $(BUILD_DIR)/seeddeps)
SEED_RUN_BIN := $(abspath $(BUILD_DIR)/seed_run)
SEED_TEST_BIN := $(abspath $(BUILD_DIR)/seed_test)
SEED_CONTROL_BIN := $(abspath $(BUILD_DIR)/seed_control)
SEED_NATIVE_BIN := $(abspath $(BUILD_DIR)/seed_native)
SEED_MUTATION_BIN := $(abspath $(BUILD_DIR)/seed_mutation)
SEED_FUZZ_BIN := $(abspath $(BUILD_DIR)/seed_fuzz)
SEED_LIMITS_BIN := $(abspath $(BUILD_DIR)/seed_limits)
SEED_INTERSECTIONS_BIN := $(abspath $(BUILD_DIR)/seed_intersections)
SEED_TRUNCATION_BIN := $(abspath $(BUILD_DIR)/seed_truncation)
SEED_PARKED_BIN := $(abspath $(BUILD_DIR)/seed_parked)
SEED_CODEGEN_BRANCH_BIN := $(abspath $(BUILD_DIR)/seed_codegen_branch)
SEED_FRAMELESS_BIN := $(abspath $(BUILD_DIR)/seed_frameless)
SEED_CODEGEN_BCE_BIN := $(abspath $(BUILD_DIR)/seed_codegen_bce)
SEED_CODEGEN_DIVISION_BIN := $(abspath $(BUILD_DIR)/seed_codegen_division)
SEED_CODEGEN_STORI_BIN := $(abspath $(BUILD_DIR)/seed_codegen_stori)
SEED_CODEGEN_SSE2_BIN := $(abspath $(BUILD_DIR)/seed_codegen_sse2)
SEED_BOOT_BIN := $(abspath $(BUILD_DIR)/seed_boot)
SEED_SYMBOLS_BIN := $(abspath $(BUILD_DIR)/seed_symbols)
SEED_SURFACE_EXISTS_BIN := $(abspath $(BUILD_DIR)/seed_surface_exists)
SEED_DIAGNOSTICS_BIN := $(abspath $(BUILD_DIR)/seed_diagnostics)
SEED_INSTALL_TEST_BIN := $(abspath $(BUILD_DIR)/seed_install_test)
SEED_IO_BIN := $(abspath $(BUILD_DIR)/seed_seedc_io)
SEED_ALLOC_BIN := $(abspath $(BUILD_DIR)/seed_seedc_alloc)
SEED_TASKS_THREADS_BIN := $(abspath $(BUILD_DIR)/seed_tasks_threads)
SEED_ARENA_RECLAIM_BIN := $(abspath $(BUILD_DIR)/seed_arena_reclaim)
SEED_RUNTIME_LIMITS_BIN := $(abspath $(BUILD_DIR)/seed_runtime_limits)
SEED_PARALLEL_FOR_BIN := $(abspath $(BUILD_DIR)/seed_parallel_for)
SEED_TASK_ARENA_BIN := $(abspath $(BUILD_DIR)/seed_task_arena)
SEED_TASK_ALLOCATOR_BIN := $(abspath $(BUILD_DIR)/seed_task_allocator)
SEED_LLM_REFS_BIN := $(abspath $(BUILD_DIR)/seed_llm_refs)
SEED_FFI_BIN := $(abspath $(BUILD_DIR)/seed_ffi)
SEED_HTTP_ADOPTION_BIN := $(abspath $(BUILD_DIR)/seed_http_adoption)
SEED_NET_WAIT_BIN := $(abspath $(BUILD_DIR)/seed_net_wait_readable)
SEED_NET_TRY_BIN := $(abspath $(BUILD_DIR)/seed_net_try_read)
SEED_SHARED_LIB_BIN := $(abspath $(BUILD_DIR)/seed_shared_lib)
SEED_BEGINNER_KIT_BIN := $(abspath $(BUILD_DIR)/seed_beginner_kit)
SEED_TEST_RUNNER_BIN := $(abspath $(BUILD_DIR)/seed_test_runner)
SEED_NEW_PROJECT_BIN := $(abspath $(BUILD_DIR)/seed_new_project)
SEED_DOC_TOOL_BIN := $(abspath $(BUILD_DIR)/seed_doc_tool_test)
SEED_SEEDBUILD_TEST_BIN := $(abspath $(BUILD_DIR)/seed_seedbuild_test)
SEED_NET_BIN := $(abspath $(BUILD_DIR)/seed_seedc_net)
SEED_MACOS_ARM64_SMOKE_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_smoke)
SEED_MACOS_X86_64_SMOKE_BIN := $(abspath $(BUILD_DIR)/seed_macos_x86_64_smoke)
SEED_MACOS_ARM64_CORPUS_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_corpus)
SEED_MACOS_X86_64_CORPUS_BIN := $(abspath $(BUILD_DIR)/seed_macos_x86_64_corpus)
SEED_MACOS_ARM64_SELFHOST_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_selfhost)
SEED_MACOS_X86_64_SELFHOST_BIN := $(abspath $(BUILD_DIR)/seed_macos_x86_64_selfhost)
SEED_MACOS_ARM64_FS_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_fs)
SEED_MACOS_ARM64_NET_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_net)
SEED_MACOS_ARM64_FFI_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_ffi)
SEED_MACOS_ARM64_TLS_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_tls)
SEED_SHARED_LIB_MACOS_BIN := $(abspath $(BUILD_DIR)/seed_shared_lib_macos)
SEED_MACOS_ARM64_LIBS_BIN := $(abspath $(BUILD_DIR)/seed_macos_arm64_libs)
SEED_RUN_BROAD_MACOS_BIN := $(abspath $(BUILD_DIR)/seed_run_broad_macos)
SEED_MACOS_X86_64_INTEL_BIN := $(abspath $(BUILD_DIR)/seed_macos_x86_64_intel_evidence)
SEED_SEEDDEPS_TEST_BIN := $(abspath $(BUILD_DIR)/seed_seeddeps_test)
SEED_LLM_BASELINE_BIN := $(abspath $(BUILD_DIR)/seed_llm_baseline)
SEED_WIN64_DIS_BIN := $(abspath $(BUILD_DIR)/win64_dis)
SEED_MACOS_SEEDC_BIN := $(abspath $(BUILD_DIR)/macos_seedc)
SEED_BOOTSTRAP_DIFF_BIN := $(abspath $(BUILD_DIR)/seed_bootstrap_diff)
SEED_BOOTSTRAP_RECORD_BIN := $(abspath $(BUILD_DIR)/seed_bootstrap_record)
SEED_BOOTSTRAP_MEM_BIN := $(abspath $(BUILD_DIR)/seed_bootstrap_mem)
SEED_SCRIPTING_TEST_BIN := $(abspath $(BUILD_DIR)/seed_scripting_test)
SEED_SCRIPTING_WIN_BIN := $(abspath $(BUILD_DIR)/seed_scripting_win)
SEED_PILOTS_TEST_BIN := $(abspath $(BUILD_DIR)/seed_pilots_test)
SEED_REAL_PILOTS_TEST_BIN := $(abspath $(BUILD_DIR)/seed_real_pilots_test)
SEED_COMPILER_REPRO_BIN := $(abspath $(BUILD_DIR)/seed_compiler_repro)
SEED_COMPILER_NODEPS_BIN := $(abspath $(BUILD_DIR)/seed_compiler_nodeps)
SEED_COMPILER_CHECKGATE_BIN := $(abspath $(BUILD_DIR)/seed_compiler_checkgate)
SEED_COMPILER_COLDCHAIN_BIN := $(abspath $(BUILD_DIR)/seed_compiler_coldchain)
SEED_COMPILER_SELFHOST_BIN := $(abspath $(BUILD_DIR)/seed_compiler_selfhost)
SEED_COMPILER_RUN_BIN := $(abspath $(BUILD_DIR)/seed_compiler_run)
SEED_DEVTIME_BIN := $(abspath $(BUILD_DIR)/seed_devtime)
SEED_WINDOWS_CORPUS_BIN := $(abspath $(BUILD_DIR)/seed_windows_corpus)
SEED_GATES_BIN := $(abspath $(BUILD_DIR)/seed_gates)
SEED_WINDOWS_IMPORT_PATH_BIN := $(abspath $(BUILD_DIR)/seed_windows_import_path)
SEED_SXS_MAJORS_BIN := $(abspath $(BUILD_DIR)/seed_sxs_majors)
SEED_WINDOWS_HTTP_SIGNAL_BIN := $(abspath $(BUILD_DIR)/seed_windows_http_signal)
SEED_MACHINE_BIN := $(abspath $(BUILD_DIR)/seed_machine)
SEED_PACK_BIN := $(abspath $(BUILD_DIR)/seed_pack)
SEED_PACK_TEST_WIN_BIN := $(abspath $(BUILD_DIR)/seed_pack_test_win)
SEED_RELEASE_WINDOWS_BIN := $(abspath $(BUILD_DIR)/seed_release_windows)
SEED_RELEASE_TOOLCHAIN_WIN_BIN := $(abspath $(BUILD_DIR)/seed_release_toolchain_win)
SEED_RELEASE_MANIFEST_BIN := $(abspath $(BUILD_DIR)/seed_release_manifest)
SEED_RELEASE_TEST_WIN_BIN := $(abspath $(BUILD_DIR)/seed_release_test_win)
SEED_CHECK_LINKS_BIN := $(abspath $(BUILD_DIR)/seed_check_links)
SEED_GENERATE_LLMS_BIN := $(abspath $(BUILD_DIR)/seed_generate_llms)
SEED_GENERATE_LIBS_BIN := $(abspath $(BUILD_DIR)/seed_generate_libs)
SEED_SYNC_DOCS_BIN := $(abspath $(BUILD_DIR)/seed_sync_docs)
SEED_SCRIPT_GATE_BIN := $(abspath $(BUILD_DIR)/seed_script_gate)
SEED_TOOL_ENV = SEED_ROOT=$(abspath .) SEED0=$(SEED0_BIN) SEEDC=$(SEEDC_BIN) SEEDC_BIN=$(SEEDC_BIN) SEEDC_SELF=$(SEEDC_SELF) SEEDDEPS=$(SEEDDEPS_BIN) \
	SEED_TEST_RUNNER=$(SEED_TEST_BIN) SEED_RUNNER=$(SEED_RUN_BIN) \
	SEED_DOC_TOOL=$(abspath tools/seed_doc.sd)
SEED_BUILD_CACHE := $(abspath $(BUILD_DIR)/seedc-cache)
GATE_ENV = SEED0=$(SEED0_BIN) SEEDC=$(SEEDC_BIN) SEEDC_SELF=$(SEEDC_SELF) SEEDC_NATIVE=$(SEEDC_BIN) SEED_NATIVE_CACHE=$(SEED_BUILD_CACHE)

$(SEED0_BIN): bootstrap/Makefile $(wildcard bootstrap/*.c) $(wildcard bootstrap/*.h)
	@mkdir -p $(BUILD_DIR)
	$(MAKE) -C bootstrap seed0
	cp bootstrap/seed0 $(SEED0_BIN)

UNAME_M := $(shell uname -m)
# Seed apps emitted on macOS need the Mach-O mode word and a signature: arm64
# uses the native arm64 writer, Intel uses the macOS x86-64 writer.
SEED_APP_TARGET := $(if $(and $(filter Darwin,$(UNAME_S)),$(filter arm64,$(UNAME_M))),macos-arm64,$(if $(and $(filter Darwin,$(UNAME_S)),$(filter x86_64,$(UNAME_M))),macos-x86-64))
ifeq ($(UNAME_S),Darwin)
SIGN_SEED_APP = codesign --force --sign - $(1) 2>/dev/null || true
else
SIGN_SEED_APP = :
endif

# macOS arm64 can build the stage-0 interpreter and a cross x86-64 seedc, but it
# cannot execute the generated x86-64 seedc for the self-host step. On arm64 the
# native Mach-O backend emits a seedc that runs on this host, so the toolchain
# (and the script runner) work locally. Intel macOS mirrors that with the
# macos-x86-64 writer, so `make toolchain` also yields a runnable compiler there.
ifeq ($(UNAME_S),Darwin)
ifeq ($(UNAME_M),arm64)
$(SEEDC_BIN): $(SEED0_BIN) $(wildcard compiler/*.sd) $(SEEDBUILD_SD)
	@mkdir -p $(BUILD_DIR)
	@mkdir -p -m 700 $(SEED_BUILD_CACHE)
	@chmod 700 $(SEED_BUILD_CACHE)
	$(SEED0_BIN) $(SEEDBUILD_SD) -- build compiler/seedc.sd --out $(SEEDC_BIN) --cache $(SEED_BUILD_CACHE) --target macos-arm64
	chmod +x $(SEEDC_BIN)
	codesign --force --sign - $(SEEDC_BIN) 2>/dev/null || true

$(SEEDC_SELF): $(SEEDC_BIN) $(wildcard compiler/*.sd)
	@mkdir -p $(BUILD_DIR)
	cd compiler && $(SEEDC_BIN) seedc.sd $(SEEDC_SELF) macos-arm64
	chmod +x $(SEEDC_SELF)
	codesign --force --sign - $(SEEDC_SELF) 2>/dev/null || true
TOOLCHAIN_DEPS := $(SEED0_BIN) $(SEEDC_BIN) $(SEEDC_SELF)
TOOLCHAIN_READY := $(SEEDC_BIN)
else
$(SEEDC_BIN): $(SEED0_BIN) $(wildcard compiler/*.sd) $(SEEDBUILD_SD)
	@mkdir -p $(BUILD_DIR)
	@mkdir -p -m 700 $(SEED_BUILD_CACHE)
	@chmod 700 $(SEED_BUILD_CACHE)
	$(SEED0_BIN) $(SEEDBUILD_SD) -- build compiler/seedc.sd --out $(SEEDC_BIN) --cache $(SEED_BUILD_CACHE) --target macos-x86-64
	chmod +x $(SEEDC_BIN)
	codesign --force --sign - $(SEEDC_BIN) 2>/dev/null || true

$(SEEDC_SELF): $(SEEDC_BIN) $(wildcard compiler/*.sd)
	@mkdir -p $(BUILD_DIR)
	cd compiler && $(SEEDC_BIN) seedc.sd $(SEEDC_SELF) macos-x86-64
	chmod +x $(SEEDC_SELF)
	codesign --force --sign - $(SEEDC_SELF) 2>/dev/null || true
TOOLCHAIN_DEPS := $(SEED0_BIN) $(SEEDC_BIN) $(SEEDC_SELF)
TOOLCHAIN_READY := $(SEEDC_BIN)
endif
else
$(SEEDC_BIN): $(SEED0_BIN) $(wildcard compiler/*.sd) $(SEEDBUILD_SD)
	@mkdir -p $(BUILD_DIR)
	@mkdir -p -m 700 $(SEED_BUILD_CACHE)
	@chmod 700 $(SEED_BUILD_CACHE)
	$(SEED0_BIN) $(SEEDBUILD_SD) -- build compiler/seedc.sd --out $(SEEDC_BIN) --cache $(SEED_BUILD_CACHE)

$(SEEDC_SELF): $(SEEDC_BIN) $(wildcard compiler/*.sd)
	@mkdir -p $(BUILD_DIR)
	cd compiler && $(SEEDC_BIN) seedc.sd $(SEEDC_SELF)
	chmod +x $(SEEDC_SELF)
TOOLCHAIN_DEPS := $(SEED0_BIN) $(SEEDC_BIN) $(SEEDC_SELF)
TOOLCHAIN_READY := $(SEEDC_BIN)
endif

toolchain: $(TOOLCHAIN_DEPS)
	@echo "toolchain: ready ($(TOOLCHAIN_READY))"

$(SEEDDEPS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seeddeps.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seeddeps.sd $(SEEDDEPS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEEDDEPS_BIN)
	@$(call SIGN_SEED_APP,$(SEEDDEPS_BIN))

$(SEED_PROJECT_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_project.sd \
		$(wildcard tools/seed/templates/project/*) $(wildcard tools/seed/templates/project/*/*)
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_project.sd $(SEED_PROJECT_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_PROJECT_BIN)
	@$(call SIGN_SEED_APP,$(SEED_PROJECT_BIN))

$(SEED_RUN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_run.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_run.sd $(SEED_RUN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RUN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RUN_BIN))

$(SEED_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_test.sd $(SEED_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_TEST_BIN))

$(SEED_CONTROL_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_control.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_control.sd $(SEED_CONTROL_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CONTROL_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CONTROL_BIN))

$(SEED_NATIVE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_native.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_native.sd $(SEED_NATIVE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_NATIVE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_NATIVE_BIN))

$(SEED_MUTATION_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_mutation.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_mutation.sd $(SEED_MUTATION_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MUTATION_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MUTATION_BIN))

$(SEED_FUZZ_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_fuzz.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_fuzz.sd $(SEED_FUZZ_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_FUZZ_BIN)
	@$(call SIGN_SEED_APP,$(SEED_FUZZ_BIN))

$(SEED_LIMITS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_limits.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_limits.sd $(SEED_LIMITS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_LIMITS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_LIMITS_BIN))

$(SEED_INTERSECTIONS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_intersections.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_intersections.sd $(SEED_INTERSECTIONS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_INTERSECTIONS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_INTERSECTIONS_BIN))

$(SEED_TRUNCATION_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_truncation.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_truncation.sd $(SEED_TRUNCATION_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_TRUNCATION_BIN)
	@$(call SIGN_SEED_APP,$(SEED_TRUNCATION_BIN))

$(SEED_PARKED_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_parked.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_parked.sd $(SEED_PARKED_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_PARKED_BIN)
	@$(call SIGN_SEED_APP,$(SEED_PARKED_BIN))

$(SEED_CODEGEN_BRANCH_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_codegen_branch.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_codegen_branch.sd $(SEED_CODEGEN_BRANCH_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CODEGEN_BRANCH_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CODEGEN_BRANCH_BIN))

$(SEED_FRAMELESS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_frameless.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_frameless.sd $(SEED_FRAMELESS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_FRAMELESS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_FRAMELESS_BIN))

$(SEED_CODEGEN_BCE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_codegen_bce.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_codegen_bce.sd $(SEED_CODEGEN_BCE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CODEGEN_BCE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CODEGEN_BCE_BIN))

$(SEED_CODEGEN_DIVISION_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_codegen_division.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_codegen_division.sd $(SEED_CODEGEN_DIVISION_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CODEGEN_DIVISION_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CODEGEN_DIVISION_BIN))

$(SEED_CODEGEN_STORI_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_codegen_stori.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_codegen_stori.sd $(SEED_CODEGEN_STORI_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CODEGEN_STORI_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CODEGEN_STORI_BIN))

$(SEED_CODEGEN_SSE2_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_codegen_sse2.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_codegen_sse2.sd $(SEED_CODEGEN_SSE2_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CODEGEN_SSE2_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CODEGEN_SSE2_BIN))

$(SEED_BOOT_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_boot.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_boot.sd $(SEED_BOOT_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_BOOT_BIN)
	@$(call SIGN_SEED_APP,$(SEED_BOOT_BIN))

$(SEED_SYMBOLS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_symbols.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_symbols.sd $(SEED_SYMBOLS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SYMBOLS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SYMBOLS_BIN))

$(SEED_SURFACE_EXISTS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_surface_exists.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_surface_exists.sd $(SEED_SURFACE_EXISTS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SURFACE_EXISTS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SURFACE_EXISTS_BIN))

$(SEED_DIAGNOSTICS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_diagnostics.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_diagnostics.sd $(SEED_DIAGNOSTICS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_DIAGNOSTICS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_DIAGNOSTICS_BIN))

$(SEED_INSTALL_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_install_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_install_test.sd $(SEED_INSTALL_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_INSTALL_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_INSTALL_TEST_BIN))

$(SEED_IO_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_seedc_io.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_seedc_io.sd $(SEED_IO_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_IO_BIN)
	@$(call SIGN_SEED_APP,$(SEED_IO_BIN))

$(SEED_ALLOC_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_seedc_alloc.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_seedc_alloc.sd $(SEED_ALLOC_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_ALLOC_BIN)
	@$(call SIGN_SEED_APP,$(SEED_ALLOC_BIN))

$(SEED_TASKS_THREADS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_tasks_threads.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_tasks_threads.sd $(SEED_TASKS_THREADS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_TASKS_THREADS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_TASKS_THREADS_BIN))

$(SEED_ARENA_RECLAIM_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_arena_reclaim.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_arena_reclaim.sd $(SEED_ARENA_RECLAIM_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_ARENA_RECLAIM_BIN)
	@$(call SIGN_SEED_APP,$(SEED_ARENA_RECLAIM_BIN))

$(SEED_RUNTIME_LIMITS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_runtime_limits.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_runtime_limits.sd $(SEED_RUNTIME_LIMITS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RUNTIME_LIMITS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RUNTIME_LIMITS_BIN))

$(SEED_PARALLEL_FOR_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_parallel_for.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_parallel_for.sd $(SEED_PARALLEL_FOR_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_PARALLEL_FOR_BIN)
	@$(call SIGN_SEED_APP,$(SEED_PARALLEL_FOR_BIN))

$(SEED_TASK_ARENA_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_task_arena.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_task_arena.sd $(SEED_TASK_ARENA_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_TASK_ARENA_BIN)
	@$(call SIGN_SEED_APP,$(SEED_TASK_ARENA_BIN))

$(SEED_TASK_ALLOCATOR_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_task_allocator.sd tests/task_allocator/hook.txt
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_task_allocator.sd $(SEED_TASK_ALLOCATOR_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_TASK_ALLOCATOR_BIN)
	@$(call SIGN_SEED_APP,$(SEED_TASK_ALLOCATOR_BIN))

$(SEED_LLM_REFS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_llm_refs.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_llm_refs.sd $(SEED_LLM_REFS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_LLM_REFS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_LLM_REFS_BIN))

$(SEED_FFI_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_ffi.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_ffi.sd $(SEED_FFI_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_FFI_BIN)
	@$(call SIGN_SEED_APP,$(SEED_FFI_BIN))

$(SEED_HTTP_ADOPTION_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_http_adoption.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_http_adoption.sd $(SEED_HTTP_ADOPTION_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_HTTP_ADOPTION_BIN)
	@$(call SIGN_SEED_APP,$(SEED_HTTP_ADOPTION_BIN))

$(SEED_NET_WAIT_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_net_wait_readable.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_net_wait_readable.sd $(SEED_NET_WAIT_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_NET_WAIT_BIN)
	@$(call SIGN_SEED_APP,$(SEED_NET_WAIT_BIN))

$(SEED_NET_TRY_BIN): $(SEEDC_BIN) tests/net_try_read_eagain.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tests/net_try_read_eagain.sd $(SEED_NET_TRY_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_NET_TRY_BIN)
	@$(call SIGN_SEED_APP,$(SEED_NET_TRY_BIN))

$(SEED_SHARED_LIB_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_shared_lib.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_shared_lib.sd $(SEED_SHARED_LIB_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SHARED_LIB_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SHARED_LIB_BIN))

$(SEED_BEGINNER_KIT_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_beginner_kit.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_beginner_kit.sd $(SEED_BEGINNER_KIT_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_BEGINNER_KIT_BIN)
	@$(call SIGN_SEED_APP,$(SEED_BEGINNER_KIT_BIN))

$(SEED_TEST_RUNNER_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_test_runner.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_test_runner.sd $(SEED_TEST_RUNNER_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_TEST_RUNNER_BIN)
	@$(call SIGN_SEED_APP,$(SEED_TEST_RUNNER_BIN))

$(SEED_NEW_PROJECT_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_new_project.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_new_project.sd $(SEED_NEW_PROJECT_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_NEW_PROJECT_BIN)
	@$(call SIGN_SEED_APP,$(SEED_NEW_PROJECT_BIN))

$(SEED_DOC_TOOL_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_doc_tool.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_doc_tool.sd $(SEED_DOC_TOOL_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_DOC_TOOL_BIN)
	@$(call SIGN_SEED_APP,$(SEED_DOC_TOOL_BIN))

$(SEED_SEEDBUILD_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_seedbuild_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_seedbuild_test.sd $(SEED_SEEDBUILD_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SEEDBUILD_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SEEDBUILD_TEST_BIN))

$(SEED_NET_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_seedc_net.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_seedc_net.sd $(SEED_NET_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_NET_BIN)
	@$(call SIGN_SEED_APP,$(SEED_NET_BIN))

$(SEED_MACOS_ARM64_SMOKE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_smoke.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_smoke.sd $(SEED_MACOS_ARM64_SMOKE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_SMOKE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_SMOKE_BIN))

$(SEED_MACOS_X86_64_SMOKE_BIN): $(SEED0_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_x86_64_smoke.sd
	@mkdir -p $(BUILD_DIR)
	@if [ -x $(SEEDC_BIN) ]; then $(SEEDC_BIN) tools/seed/seed_macos_x86_64_smoke.sd $(SEED_MACOS_X86_64_SMOKE_BIN) $(SEED_APP_TARGET); chmod +x $(SEED_MACOS_X86_64_SMOKE_BIN); else $(SEED0_BIN) compiler/seedc.sd -- tools/seed/seed_macos_x86_64_smoke.sd $(SEED_MACOS_X86_64_SMOKE_BIN) macos-x86-64; chmod +x $(SEED_MACOS_X86_64_SMOKE_BIN); fi
	@$(call SIGN_SEED_APP,$(SEED_MACOS_X86_64_SMOKE_BIN))

$(SEED_MACOS_ARM64_CORPUS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_corpus.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_corpus.sd $(SEED_MACOS_ARM64_CORPUS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_CORPUS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_CORPUS_BIN))

$(SEED_MACOS_X86_64_CORPUS_BIN): $(SEED0_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_x86_64_corpus.sd
	@mkdir -p $(BUILD_DIR)
	@if [ -x $(SEEDC_BIN) ]; then $(SEEDC_BIN) tools/seed/seed_macos_x86_64_corpus.sd $(SEED_MACOS_X86_64_CORPUS_BIN) $(SEED_APP_TARGET); chmod +x $(SEED_MACOS_X86_64_CORPUS_BIN); else $(SEED0_BIN) compiler/seedc.sd -- tools/seed/seed_macos_x86_64_corpus.sd $(SEED_MACOS_X86_64_CORPUS_BIN) macos-x86-64; chmod +x $(SEED_MACOS_X86_64_CORPUS_BIN); fi
	@$(call SIGN_SEED_APP,$(SEED_MACOS_X86_64_CORPUS_BIN))

$(SEED_MACOS_ARM64_SELFHOST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_selfhost.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_selfhost.sd $(SEED_MACOS_ARM64_SELFHOST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_SELFHOST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_SELFHOST_BIN))

$(SEED_MACOS_X86_64_SELFHOST_BIN): $(SEED0_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_x86_64_selfhost.sd
	@mkdir -p $(BUILD_DIR)
	@if [ -x $(SEEDC_BIN) ]; then $(SEEDC_BIN) tools/seed/seed_macos_x86_64_selfhost.sd $(SEED_MACOS_X86_64_SELFHOST_BIN) $(SEED_APP_TARGET); chmod +x $(SEED_MACOS_X86_64_SELFHOST_BIN); else $(SEED0_BIN) compiler/seedc.sd -- tools/seed/seed_macos_x86_64_selfhost.sd $(SEED_MACOS_X86_64_SELFHOST_BIN) macos-x86-64; chmod +x $(SEED_MACOS_X86_64_SELFHOST_BIN); fi
	@$(call SIGN_SEED_APP,$(SEED_MACOS_X86_64_SELFHOST_BIN))

$(SEED_MACOS_ARM64_FS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_fs.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_fs.sd $(SEED_MACOS_ARM64_FS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_FS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_FS_BIN))

$(SEED_MACOS_ARM64_NET_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_net.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_net.sd $(SEED_MACOS_ARM64_NET_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_NET_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_NET_BIN))

$(SEED_MACOS_ARM64_FFI_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_ffi.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_ffi.sd $(SEED_MACOS_ARM64_FFI_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_FFI_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_FFI_BIN))

$(SEED_MACOS_ARM64_TLS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_tls.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_tls.sd $(SEED_MACOS_ARM64_TLS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_TLS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_TLS_BIN))

$(SEED_SHARED_LIB_MACOS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_shared_lib_macos.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_shared_lib_macos.sd $(SEED_SHARED_LIB_MACOS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SHARED_LIB_MACOS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SHARED_LIB_MACOS_BIN))

$(SEED_MACOS_ARM64_LIBS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_arm64_libs.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_macos_arm64_libs.sd $(SEED_MACOS_ARM64_LIBS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_ARM64_LIBS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_ARM64_LIBS_BIN))

$(SEED_RUN_BROAD_MACOS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_run_broad_macos.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_run_broad_macos.sd $(SEED_RUN_BROAD_MACOS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RUN_BROAD_MACOS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RUN_BROAD_MACOS_BIN))

$(SEED_MACOS_X86_64_INTEL_BIN): $(SEED0_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_macos_x86_64_intel_evidence.sd
	@mkdir -p $(BUILD_DIR)
	@if [ -x $(SEEDC_BIN) ]; then $(SEEDC_BIN) tools/seed/seed_macos_x86_64_intel_evidence.sd $(SEED_MACOS_X86_64_INTEL_BIN) $(SEED_APP_TARGET); chmod +x $(SEED_MACOS_X86_64_INTEL_BIN); else $(SEED0_BIN) compiler/seedc.sd -- tools/seed/seed_macos_x86_64_intel_evidence.sd $(SEED_MACOS_X86_64_INTEL_BIN) macos-x86-64; chmod +x $(SEED_MACOS_X86_64_INTEL_BIN); fi
	@$(call SIGN_SEED_APP,$(SEED_MACOS_X86_64_INTEL_BIN))

$(SEED_SEEDDEPS_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_seeddeps_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_seeddeps_test.sd $(SEED_SEEDDEPS_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SEEDDEPS_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SEEDDEPS_TEST_BIN))

$(SEED_LLM_BASELINE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_llm_baseline.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_llm_baseline.sd $(SEED_LLM_BASELINE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_LLM_BASELINE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_LLM_BASELINE_BIN))

$(SEED_WIN64_DIS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/win64_dis.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/win64_dis.sd $(SEED_WIN64_DIS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_WIN64_DIS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_WIN64_DIS_BIN))

$(SEED_MACOS_SEEDC_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/macos_seedc.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/macos_seedc.sd $(SEED_MACOS_SEEDC_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACOS_SEEDC_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACOS_SEEDC_BIN))

$(SEED_BOOTSTRAP_DIFF_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_bootstrap_diff.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_bootstrap_diff.sd $(SEED_BOOTSTRAP_DIFF_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_BOOTSTRAP_DIFF_BIN)
	@$(call SIGN_SEED_APP,$(SEED_BOOTSTRAP_DIFF_BIN))

$(SEED_BOOTSTRAP_RECORD_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_bootstrap_record.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_bootstrap_record.sd $(SEED_BOOTSTRAP_RECORD_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_BOOTSTRAP_RECORD_BIN)
	@$(call SIGN_SEED_APP,$(SEED_BOOTSTRAP_RECORD_BIN))

$(SEED_BOOTSTRAP_MEM_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_bootstrap_mem.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_bootstrap_mem.sd $(SEED_BOOTSTRAP_MEM_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_BOOTSTRAP_MEM_BIN)
	@$(call SIGN_SEED_APP,$(SEED_BOOTSTRAP_MEM_BIN))

$(SEED_SCRIPTING_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_scripting_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_scripting_test.sd $(SEED_SCRIPTING_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SCRIPTING_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SCRIPTING_TEST_BIN))

$(SEED_SCRIPTING_WIN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_scripting_win.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_scripting_win.sd $(SEED_SCRIPTING_WIN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SCRIPTING_WIN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SCRIPTING_WIN_BIN))

$(SEED_PILOTS_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_pilots_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_pilots_test.sd $(SEED_PILOTS_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_PILOTS_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_PILOTS_TEST_BIN))

$(SEED_REAL_PILOTS_TEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_real_pilots_test.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_real_pilots_test.sd $(SEED_REAL_PILOTS_TEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_REAL_PILOTS_TEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_REAL_PILOTS_TEST_BIN))

$(SEED_COMPILER_REPRO_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_compiler_repro.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_compiler_repro.sd $(SEED_COMPILER_REPRO_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_COMPILER_REPRO_BIN)
	@$(call SIGN_SEED_APP,$(SEED_COMPILER_REPRO_BIN))

$(SEED_COMPILER_NODEPS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_compiler_nodeps.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_compiler_nodeps.sd $(SEED_COMPILER_NODEPS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_COMPILER_NODEPS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_COMPILER_NODEPS_BIN))

$(SEED_COMPILER_CHECKGATE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_compiler_checkgate.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_compiler_checkgate.sd $(SEED_COMPILER_CHECKGATE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_COMPILER_CHECKGATE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_COMPILER_CHECKGATE_BIN))

$(SEED_COMPILER_COLDCHAIN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_compiler_coldchain.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_compiler_coldchain.sd $(SEED_COMPILER_COLDCHAIN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_COMPILER_COLDCHAIN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_COMPILER_COLDCHAIN_BIN))

$(SEED_COMPILER_SELFHOST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_compiler_selfhost.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_compiler_selfhost.sd $(SEED_COMPILER_SELFHOST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_COMPILER_SELFHOST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_COMPILER_SELFHOST_BIN))

$(SEED_COMPILER_RUN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_compiler_run.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_compiler_run.sd $(SEED_COMPILER_RUN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_COMPILER_RUN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_COMPILER_RUN_BIN))

$(SEED_DEVTIME_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_devtime.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_devtime.sd $(SEED_DEVTIME_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_DEVTIME_BIN)
	@$(call SIGN_SEED_APP,$(SEED_DEVTIME_BIN))

$(SEED_WINDOWS_CORPUS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_windows_corpus.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_windows_corpus.sd $(SEED_WINDOWS_CORPUS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_WINDOWS_CORPUS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_WINDOWS_CORPUS_BIN))

$(SEED_GATES_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_gates.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_gates.sd $(SEED_GATES_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_GATES_BIN)
	@$(call SIGN_SEED_APP,$(SEED_GATES_BIN))

$(SEED_WINDOWS_IMPORT_PATH_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_windows_import_path.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_windows_import_path.sd $(SEED_WINDOWS_IMPORT_PATH_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_WINDOWS_IMPORT_PATH_BIN)
	@$(call SIGN_SEED_APP,$(SEED_WINDOWS_IMPORT_PATH_BIN))

$(SEED_SXS_MAJORS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_sxs_majors.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_sxs_majors.sd $(SEED_SXS_MAJORS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SXS_MAJORS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SXS_MAJORS_BIN))

$(SEED_WINDOWS_HTTP_SIGNAL_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_windows_http_signal.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_windows_http_signal.sd $(SEED_WINDOWS_HTTP_SIGNAL_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_WINDOWS_HTTP_SIGNAL_BIN)
	@$(call SIGN_SEED_APP,$(SEED_WINDOWS_HTTP_SIGNAL_BIN))

$(SEED_MACHINE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_machine.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_machine.sd $(SEED_MACHINE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_MACHINE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_MACHINE_BIN))

$(SEED_PACK_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_pack.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_pack.sd $(SEED_PACK_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_PACK_BIN)
	@$(call SIGN_SEED_APP,$(SEED_PACK_BIN))

$(SEED_PACK_TEST_WIN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_pack_test_win.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_pack_test_win.sd $(SEED_PACK_TEST_WIN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_PACK_TEST_WIN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_PACK_TEST_WIN_BIN))

$(SEED_RELEASE_WINDOWS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_release_windows.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_release_windows.sd $(SEED_RELEASE_WINDOWS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RELEASE_WINDOWS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RELEASE_WINDOWS_BIN))

$(SEED_RELEASE_TOOLCHAIN_WIN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_release_toolchain_win.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_release_toolchain_win.sd $(SEED_RELEASE_TOOLCHAIN_WIN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RELEASE_TOOLCHAIN_WIN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RELEASE_TOOLCHAIN_WIN_BIN))

$(SEED_RELEASE_MANIFEST_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_release_manifest.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_release_manifest.sd $(SEED_RELEASE_MANIFEST_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RELEASE_MANIFEST_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RELEASE_MANIFEST_BIN))

$(SEED_RELEASE_TEST_WIN_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_release_test_win.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_release_test_win.sd $(SEED_RELEASE_TEST_WIN_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_RELEASE_TEST_WIN_BIN)
	@$(call SIGN_SEED_APP,$(SEED_RELEASE_TEST_WIN_BIN))

$(SEED_CHECK_LINKS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_check_links.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_check_links.sd $(SEED_CHECK_LINKS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_CHECK_LINKS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_CHECK_LINKS_BIN))

$(SEED_GENERATE_LLMS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_generate_llms.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_generate_llms.sd $(SEED_GENERATE_LLMS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_GENERATE_LLMS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_GENERATE_LLMS_BIN))

$(SEED_GENERATE_LIBS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_generate_libs.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_generate_libs.sd $(SEED_GENERATE_LIBS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_GENERATE_LIBS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_GENERATE_LIBS_BIN))

$(SEED_SYNC_DOCS_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_sync_docs.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_sync_docs.sd $(SEED_SYNC_DOCS_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SYNC_DOCS_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SYNC_DOCS_BIN))

$(SEED_SCRIPT_GATE_BIN): $(SEEDC_BIN) $(wildcard tools/seed/vendor/*.sd) tools/seed/seed_script_gate.sd
	@mkdir -p $(BUILD_DIR)
	$(SEEDC_BIN) tools/seed/seed_script_gate.sd $(SEED_SCRIPT_GATE_BIN) $(SEED_APP_TARGET)
	chmod +x $(SEED_SCRIPT_GATE_BIN)
	@$(call SIGN_SEED_APP,$(SEED_SCRIPT_GATE_BIN))

seed-tools: $(SEEDDEPS_BIN) $(SEED_PROJECT_BIN) $(SEED_RUN_BIN) $(SEED_TEST_BIN) $(SEED_CONTROL_BIN) $(SEED_NATIVE_BIN) $(SEED_MUTATION_BIN) $(SEED_FUZZ_BIN) $(SEED_LIMITS_BIN) $(SEED_INTERSECTIONS_BIN) $(SEED_TRUNCATION_BIN) $(SEED_PARKED_BIN) $(SEED_CODEGEN_BRANCH_BIN) $(SEED_FRAMELESS_BIN) $(SEED_CODEGEN_BCE_BIN) $(SEED_CODEGEN_DIVISION_BIN) $(SEED_CODEGEN_STORI_BIN) $(SEED_CODEGEN_SSE2_BIN) $(SEED_BOOT_BIN) $(SEED_SYMBOLS_BIN) $(SEED_SURFACE_EXISTS_BIN) $(SEED_DIAGNOSTICS_BIN) $(SEED_INSTALL_TEST_BIN) $(SEED_IO_BIN) $(SEED_ALLOC_BIN) $(SEED_TASKS_THREADS_BIN) $(SEED_ARENA_RECLAIM_BIN) $(SEED_RUNTIME_LIMITS_BIN) $(SEED_PARALLEL_FOR_BIN) $(SEED_TASK_ARENA_BIN) $(SEED_TASK_ALLOCATOR_BIN) $(SEED_LLM_REFS_BIN) $(SEED_FFI_BIN) $(SEED_HTTP_ADOPTION_BIN) $(SEED_NET_WAIT_BIN) $(SEED_SHARED_LIB_BIN) $(SEED_BEGINNER_KIT_BIN) $(SEED_TEST_RUNNER_BIN) $(SEED_NEW_PROJECT_BIN) $(SEED_DOC_TOOL_BIN) $(SEED_SEEDBUILD_TEST_BIN) $(SEED_NET_BIN) $(SEED_MACOS_ARM64_SMOKE_BIN) $(SEED_MACOS_X86_64_SMOKE_BIN) $(SEED_MACOS_ARM64_CORPUS_BIN) $(SEED_MACOS_X86_64_CORPUS_BIN) $(SEED_MACOS_ARM64_SELFHOST_BIN) $(SEED_MACOS_X86_64_SELFHOST_BIN) $(SEED_MACOS_ARM64_FS_BIN) $(SEED_MACOS_ARM64_NET_BIN) $(SEED_MACOS_ARM64_FFI_BIN) $(SEED_MACOS_ARM64_TLS_BIN) $(SEED_SHARED_LIB_MACOS_BIN) $(SEED_MACOS_ARM64_LIBS_BIN) $(SEED_RUN_BROAD_MACOS_BIN) $(SEED_MACOS_X86_64_INTEL_BIN) $(SEED_SEEDDEPS_TEST_BIN) $(SEED_LLM_BASELINE_BIN) $(SEED_WIN64_DIS_BIN) $(SEED_MACOS_SEEDC_BIN) $(SEED_BOOTSTRAP_DIFF_BIN) $(SEED_BOOTSTRAP_RECORD_BIN) $(SEED_BOOTSTRAP_MEM_BIN) $(SEED_SCRIPTING_TEST_BIN) $(SEED_PILOTS_TEST_BIN) $(SEED_REAL_PILOTS_TEST_BIN) $(SEED_COMPILER_REPRO_BIN) $(SEED_COMPILER_NODEPS_BIN) $(SEED_COMPILER_CHECKGATE_BIN) $(SEED_COMPILER_COLDCHAIN_BIN) $(SEED_COMPILER_SELFHOST_BIN) $(SEED_COMPILER_RUN_BIN) $(SEED_DEVTIME_BIN) $(SEED_WINDOWS_CORPUS_BIN) $(SEED_GATES_BIN) $(SEED_WINDOWS_IMPORT_PATH_BIN) $(SEED_SXS_MAJORS_BIN) $(SEED_WINDOWS_HTTP_SIGNAL_BIN) $(SEED_MACHINE_BIN) $(SEED_PACK_BIN) $(SEED_SCRIPTING_WIN_BIN) $(SEED_PACK_TEST_WIN_BIN) $(SEED_RELEASE_WINDOWS_BIN) $(SEED_RELEASE_TOOLCHAIN_WIN_BIN) $(SEED_RELEASE_MANIFEST_BIN) $(SEED_RELEASE_TEST_WIN_BIN) $(SEED_CHECK_LINKS_BIN) $(SEED_GENERATE_LLMS_BIN) $(SEED_GENERATE_LIBS_BIN) $(SEED_SYNC_DOCS_BIN) $(SEED_SCRIPT_GATE_BIN)
	@echo "seed-tools: ready"

symbols: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_SYMBOLS_BIN)

arena-reclaim: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_ARENA_RECLAIM_BIN)

task-arena: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_TASK_ARENA_BIN)

task-allocator: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_TASK_ALLOCATOR_BIN)

tasks-threads: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_TASKS_THREADS_BIN)

parallel-for: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_PARALLEL_FOR_BIN)

beginner-kit: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_BEGINNER_KIT_BIN)

parked: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_PARKED_BIN)

frameless: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_FRAMELESS_BIN)

surface-coverage: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_PROJECT_BIN) run tools/seed/surface_coverage.sd

surface-audit: toolchain seed-tools
	$(SEED_TOOL_ENV) SEED_LIBS="$(SEED_LIBS)" $(SEED_PROJECT_BIN) run tools/seed/surface_audit.sd -- --strict

diagnostics: toolchain seed-tools
	$(SEED_TOOL_ENV) SEED_TEST_TARGET=$(SEED_APP_TARGET) $(SEED_DIAGNOSTICS_BIN)

# The branch-codegen control pins this load-independent instruction invariant:
# a regression would return the same answer but emit more instructions.
codegen-branch: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_CODEGEN_BRANCH_BIN)

# The bounds-fact elimination must preserve program meaning. Every case compiles
# twice — with the fact proven and refused — and the two outputs must agree.
codegen-bce: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_CODEGEN_BCE_BIN)

# The literal-byte store control checks the immediate instruction and unchanged
# output; a runtime-only oracle would not detect a missed codegen optimization.
codegen-stori: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_CODEGEN_STORI_BIN)

# A proven constant-byte fill becomes a movdqu run plus a byte tail. The range
# is the whole claim, so
# the gate checks the bytes back through a read loop and counts the vector, the tail and
# the surviving byte loops of every shape the analysis has to refuse.
codegen-sse2: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_CODEGEN_SSE2_BIN)

llm-refs: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_LLM_REFS_BIN)

llm-baseline: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_LLM_BASELINE_BIN)

.PHONY: vendor-check macos-arm64-selfhost macos-x86-64-smoke macos-x86-64-corpus macos-x86-64-selfhost macos-x86-64-intel macos-x86-64-gates macos-arm64-smoke macos-arm64-corpus macos-arm64-net macos-arm64-fs macos-arm64-ffi macos-arm64-tls macos-arm64-libs macos-arm64-shared macos-arm64-gates test-native-macos gates-fast-macos gates-broad-macos symbols arena-reclaim task-arena task-allocator tasks-threads parallel-for beginner-kit parked frameless surface-coverage surface-audit diagnostics codegen-branch codegen-bce codegen-division codegen-stori codegen-sse2 test-native test-runner test-new-project test-doc surface-exists shared-lib install install-check intersections runtime-limits truncation mutation limits boot control-native budget docs seedc-io seedc-net seedc-alloc http-adoption codegen-native toolchain seed-tools gates gates-smoke gates-fast gates-broad cold-chain gates-full compiler compiler-cold compiler-nodeps compiler-control compiler-selfhost fuzz-native seedbuild seed-deps libs bench-devtime bench-devtime-all bench-compare

test-native: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_NATIVE_BIN)

test-runner: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_TEST_RUNNER_BIN)

test-new-project: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_NEW_PROJECT_BIN)

test-doc: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_DOC_TOOL_BIN)

test-native-macos: toolchain seed-tools
	$(SEED_TOOL_ENV) SEED_TEST_TARGET=macos-arm64 $(SEED_NATIVE_BIN)

macos-x86-64-smoke: toolchain
	@if [ -x $(SEEDC_BIN) ]; then $(MAKE) --no-print-directory $(SEED_MACOS_X86_64_SMOKE_BIN) && $(SEED_TOOL_ENV) $(SEED_MACOS_X86_64_SMOKE_BIN); else $(SEED_TOOL_ENV) $(SEED0_BIN) tools/seed/seed_macos_x86_64_smoke.sd --; fi

macos-x86-64-corpus: toolchain
	@if [ -x $(SEEDC_BIN) ]; then $(MAKE) --no-print-directory $(SEED_MACOS_X86_64_CORPUS_BIN) && $(SEED_TOOL_ENV) $(SEED_MACOS_X86_64_CORPUS_BIN); else $(SEED_TOOL_ENV) $(SEED0_BIN) tools/seed/seed_macos_x86_64_corpus.sd --; fi

macos-x86-64-selfhost: toolchain
	@if [ -x $(SEEDC_BIN) ]; then $(MAKE) --no-print-directory $(SEED_MACOS_X86_64_SELFHOST_BIN) && $(SEED_TOOL_ENV) $(SEED_MACOS_X86_64_SELFHOST_BIN); else $(SEED_TOOL_ENV) $(SEED0_BIN) tools/seed/seed_macos_x86_64_selfhost.sd --; fi

macos-x86-64-intel: toolchain
	@if [ -x $(SEEDC_BIN) ]; then $(MAKE) --no-print-directory $(SEED_MACOS_X86_64_INTEL_BIN) && $(SEED_TOOL_ENV) $(SEED_MACOS_X86_64_INTEL_BIN); else $(SEED_TOOL_ENV) $(SEED0_BIN) tools/seed/seed_macos_x86_64_intel_evidence.sd --; fi

macos-x86-64-gates: macos-x86-64-smoke macos-x86-64-corpus macos-x86-64-selfhost
	@echo "macos-x86-64-gates: ok"

surface-exists: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_SURFACE_EXISTS_BIN)

script-gate: toolchain $(SEED_SCRIPT_GATE_BIN)
	$(SEED_TOOL_ENV) $(SEED_SCRIPT_GATE_BIN)

shared-lib: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_SHARED_LIB_BIN)

install:
	+@$(MAKE) --no-print-directory -C bootstrap seed0
	./bootstrap/seed0 tools/seed/seed_install.sd -- $(PREFIX)

install-check: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_INSTALL_TEST_BIN)

intersections: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_INTERSECTIONS_BIN)

runtime-limits: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_RUNTIME_LIMITS_BIN)

truncation: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_TRUNCATION_BIN)

mutation: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MUTATION_BIN)

limits: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_LIMITS_BIN)

boot: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_BOOT_BIN)

# Vendor gate: the seed-libs copies under tools/seed/vendor must match the
# sibling checkout (revision and per-file hashes); run vendor.sd to regenerate.
VENDOR_LIBS := $(if $(SEED_LIBS),$(SEED_LIBS),../seed-libs)

vendor-check: $(SEED0_BIN)
	@if [ -d "$(VENDOR_LIBS)" ]; then \
	  $(SEED0_BIN) tools/seed/vendor.sd -- --check --source "$(VENDOR_LIBS)"; \
	else echo "vendor-check: seed-libs not present (skipped)"; fi

# Gate tiers. smoke is documentation/spec only; fast is the core compiler
# corpus with a shared toolchain; broad is the complete behavior matrix; full
# adds the cold-chain bootstrap, compiler corpus and self-host validation. The cold chain is
# still a gate, but it runs once in full instead of in every test.
gates-smoke:
	+@$(MAKE) --no-print-directory -j1 docs budget surface-audit vendor-check
	@echo "gates-smoke: ok"

gates-fast-macos: gates-smoke test-native-macos toolchain seed-tools
	SEED_SURFACE_HOST=macos $(SEED_TOOL_ENV) $(SEED_SURFACE_EXISTS_BIN)
	@echo "gates-fast-macos: ok"

# The broad matrix is host-tooling heavy: the remaining targets inspect x86-64
# ELF headers, readelf/objdump output or run the self-host compiler. The
# behavior half runs natively here through the arm64 Mach-O backend; the
# ELF/x86-only targets are listed in docs/PLATFORMS.md.
gates-broad-macos: gates-fast-macos toolchain
	@if [ -x $(SEEDC_BIN) ]; then $(MAKE) --no-print-directory $(SEED_RUN_BROAD_MACOS_BIN) && $(SEED_TOOL_ENV) $(SEED_RUN_BROAD_MACOS_BIN); else $(SEED_TOOL_ENV) $(SEED0_BIN) tools/seed/seed_run_broad_macos.sd --; fi
	@echo "gates-broad-macos: ok (native behavior gates)"

gates-fast: gates-smoke toolchain
	+@env $(GATE_ENV) $(MAKE) --no-print-directory -j$(JOBS) test-native surface-exists shared-lib script-gate
	@echo "gates-fast: ok"

gates-broad: gates-fast
	+@env $(GATE_ENV) $(MAKE) --no-print-directory -j$(JOBS) install-check intersections runtime-limits truncation mutation limits symbols arena-reclaim task-arena task-allocator tasks-threads parallel-for beginner-kit parked frameless surface-coverage diagnostics codegen-branch codegen-bce codegen-division codegen-stori codegen-sse2 llm-refs control-native seed0-diff fuzz-native seedc-io seedc-net seedc-alloc http-adoption ffi codegen-native compiler-control seed-deps
	@echo "gates-broad: ok"

cold-chain:
	+@env -u SEED0 -u SEEDC -u SEEDC_SELF -u SEEDC_NATIVE COLD_CHAIN_ONLY=1 $(MAKE) --no-print-directory -j1 test-native
	@echo "cold-chain: ok"

gates-full: gates-broad
	+@env $(GATE_ENV) $(MAKE) --no-print-directory -j$(JOBS) cold-chain compiler compiler-selfhost seedbuild
	@echo "gates-full: ok"

gates: gates-full

fuzz-native: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_FUZZ_BIN)

# stage-0 differential gate (P2d): seed0 vs reviewed goldens, direct runs,
# negatives and the seedc corpus. Wired back in 2026-11-10 after it sat
# un-wired while the corpus was translated, which let the goldens rot.
seed0-diff: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_BOOTSTRAP_DIFF_BIN)

control-native: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_CONTROL_BIN)

budget: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_PROJECT_BIN) run tools/seed/concept_budget.sd

docs: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_PROJECT_BIN) run tools/seed/doc_consistency.sd

# Development-time bench (tests/devtime): builds the Seed entry and runs
# the 22 acceptance cases plus the 100k-line check. Not a runtime benchmark.
bench-devtime: toolchain seed-tools
	$(SEED_TOOL_ENV) SEED_DEVTIME_BIN=$(SEED_DEVTIME_BIN) $(SEED_DEVTIME_BIN) run seed

bench-devtime-all: toolchain seed-tools
	$(SEED_TOOL_ENV) SEED_DEVTIME_BIN=$(SEED_DEVTIME_BIN) $(SEED_DEVTIME_BIN) run c go rust seed

# Comparative runtime bench (experiments/comparative): same program in
# C/Rust/Go/Zig/Seed, oracle-checked. Full record: make bench-compare
# with BENCH_EXTRA="--tier all --samples 9"; default is a quick core run.
BENCH_EXTRA ?=
bench-compare: toolchain
	bash experiments/comparative/run.sh --quick $(BENCH_EXTRA)

seedc-io: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_IO_BIN)

seedc-net: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_NET_BIN)

http-adoption: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_HTTP_ADOPTION_BIN)

net-wait-readable: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_NET_WAIT_BIN)

net-try-read: toolchain $(SEED_NET_TRY_BIN)
	timeout 10 $(SEED_NET_TRY_BIN)

ffi: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_FFI_BIN)

codegen-division: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_CODEGEN_DIVISION_BIN)

codegen-native: codegen-division
	@echo "codegen-native: ok"

seedc-alloc: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_ALLOC_BIN)

# N0.3 — store/cache integrity of tools/seed/seedbuild.sd (shell twins of the
# Python-era regressions retired in N9 P7). Cold-chain cost: ~1 min.
seedbuild: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_SEEDBUILD_TEST_BIN)

# N0.3 — dependency ancestry, divergent lock and store integrity (shell twin).
macos-arm64-smoke: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_SMOKE_BIN)

macos-arm64-corpus: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_CORPUS_BIN)

macos-arm64-net: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_NET_BIN)

macos-arm64-fs: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_FS_BIN)

macos-arm64-libs: toolchain
	@if [ -x $(SEEDC_BIN) ]; then $(MAKE) --no-print-directory $(SEED_MACOS_ARM64_LIBS_BIN) && $(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_LIBS_BIN); else $(SEED_TOOL_ENV) $(SEED0_BIN) tools/seed/seed_macos_arm64_libs.sd --; fi

macos-arm64-selfhost: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_SELFHOST_BIN)

macos-arm64-shared: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_SHARED_LIB_MACOS_BIN)

macos-arm64-ffi: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_FFI_BIN)

macos-arm64-tls: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_MACOS_ARM64_TLS_BIN)

macos-arm64-gates: macos-arm64-smoke macos-arm64-corpus macos-arm64-fs macos-arm64-net macos-arm64-ffi macos-arm64-tls macos-arm64-libs macos-arm64-shared
	@echo "macos-arm64-gates: ok"

seed-deps: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_SEEDDEPS_TEST_BIN)

# Consumer libraries (optional sibling). Their tests drive the resource and
# error surfaces; skipped when the checkout has no ../seed-libs.
SEED_LIBS_DIR ?= ../seed-libs
libs: toolchain
	@if [ -f "$(SEED_LIBS_DIR)/run-tests.sd" ]; then \
	  cd "$(SEED_LIBS_DIR)" && "$(CURDIR)/.build/seedc" run-tests.sd run-tests && \
	  chmod +x run-tests && ./run-tests; \
	else \
	  echo "libs: $(SEED_LIBS_DIR) not present (skipped)"; \
	fi

compiler: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_COMPILER_RUN_BIN)

compiler-control: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_PROJECT_BIN) run tests/test_compiler_gate.sd

# N9 P3/P4 — cold bootstrap chain gate (Milestone A): cc -> seed0 -> S1 ->
# S2 -> S3 with no Python in the chain, corpus through the chain, provenance.
compiler-cold: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_COMPILER_COLDCHAIN_BIN)

# N9 P6 — Milestone B gate: the required paths (compiler, test-native,
# control-native, compiler-cold) run inside a PATH sandbox with no Python binary.
compiler-nodeps: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_COMPILER_NODEPS_BIN) $(SEED_COMPILER_CHECKGATE_BIN)

# compiler-selfhost — self-host gate: seedc compiles itself and the generated binary
# compiles the corpus.
compiler-selfhost: toolchain seed-tools
	$(SEED_TOOL_ENV) $(SEED_COMPILER_SELFHOST_BIN)

