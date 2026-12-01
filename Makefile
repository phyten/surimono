.DEFAULT_GOAL := help

CONFIGURATION ?= Debug
DERIVED_DATA ?= build/DerivedData
VERSION ?= $(shell sed -n 's/^MARKETING_VERSION = //p' Configs/Base.xcconfig)
# The app version must be X.Y.Z, so a prerelease such as 0.2.0-beta.1 keeps its suffix in VERSION (file names) only.
MARKETING_VERSION ?= $(VERSION)
BUILD_NUMBER ?= 1
FILE ?=
BENCH_THRESHOLD ?= 20
SWIFT_TEST_FLAGS ?=
SECONDS ?= 600
SEED ?= 1
FORMAT ?=
START ?= 0
COUNT ?=
REPLAY ?=
SANITIZE ?=
SHORT ?=
FIXED ?=

XCODEBUILD = xcodebuild -quiet -project Surimono.xcodeproj -scheme Surimono -derivedDataPath "$(DERIVED_DATA)" -destination 'platform=macOS'
SWIFT_TEST = swift test --package-path Packages/SurimonoKit
SWIFT_PATHS = Tools/Showcase/Package.swift Tools/Showcase/Sources Tools/Showcase/Tests Tools/PageAX/Package.swift Tools/PageAX/Sources Tools/PageAX/Tests Tools/Snapshots/Package.swift Tools/Snapshots/Sources Tools/Snapshots/Tests Tools/LaTeXCoverage/Package.swift Tools/LaTeXCoverage/Sources Tools/LaTeXCoverage/Tests App QuickLook AppTests Packages/SurimonoKit/Sources Packages/SurimonoKit/Tests
APP = $(DERIVED_DATA)/Build/Products/$(CONFIGURATION)/Surimono.app
RELEASE_APP = $(DERIVED_DATA)/Build/Products/Release/Surimono.app
# Both app targets make Surimono.app (the menu bar shows PRODUCT_NAME), so the App Store app gets derived data of its own.
APP_STORE_DERIVED_DATA ?= build/DerivedData-AppStore
APP_STORE_APP = $(APP_STORE_DERIVED_DATA)/Build/Products/Release/Surimono.app

.PHONY: help build run test test-kit test-formats test-core rst-compare math-catalog latex-dump latex-coverage latex-coverage-compare latex-line-dump latex-line-dump-webkit test-rendering test-app bench bench-compare lint format package build-appstore check-appstore clean

help:
	@echo "build      Build the app (Debug by default)"
	@echo "run        Build and launch; optionally FILE=Samples/sample.md"
	@echo "test       Run package and hosted app tests"
	@echo "test-kit   Run SurimonoKit tests (Formats, Core, then Rendering)"
	@echo "test-kit-asan / test-kit-tsan  Run Kit tests with AddressSanitizer / ThreadSanitizer"
	@echo "robustness Feed damaged documents to every reader: SECONDS=600 [FORMAT=latex] [SEED=1] [START=0 COUNT=1] [REPLAY=<file>]"
	@echo "           SHORT=1 leaves out the long hand-written cases, FIXED=1 runs only them and the regressions"
	@echo "robustness-rendering  Typeset unusual pages in the hidden WebView (few, slow)"
	@echo "test-formats Run the SurimonoFormats tests"
	@echo "test-core  Run the SurimonoCore tests"
	@echo "rst-compare Compare the Swift RST reader with rst2html5 on the fixture corpus"
	@echo "math-catalog  Regenerate SwaTexCatalog.generated.swift from the pinned SwaTex sources"
	@echo "latex-coverage  Read real manuscripts and count what the reader flags: DIR=<manuscripts> [OUT=] [BASELINE=<run>] [HTML=1]"
	@echo "latex-coverage-compare  Compare two coverage runs: BEFORE=<run> AFTER=<run>"
	@echo "test-rendering  Run the SurimonoRendering tests, one at a time"
	@echo "test-app   Run hosted app tests"
	@echo "verify-host  Run test-kit and test-app here and record the commit status local/macos-<major> (clean checkout, pushed commit)"
	@echo "record-verification  Record tests run in a VM: OS=<major> SUMMARY=\"...\" [COMMIT=<sha>]; verification-status [COMMIT=] lists them"
	@echo "snapshots-check   On demand, not CI: fetch the baseline ref, render every case and report (REF=<tag> or AGAINST=<run> compares with an older run instead)"
	@echo "snapshots-update  Render and report for a new baseline; then snapshots-approve [ONLY=] [REBASELINE=1] and snapshots-publish [CONFIRM=1] (snapshots-rebase if the remote moved)"
	@echo "           Report exit codes: 0 no difference, 1 differences, 2 tool error, 3 baseline missing or incomplete, 4 baseline from another macOS"
	@echo "snapshots  Render only; snapshots-report compares, snapshots-ref-run REF=<tag> captures a release, snapshots-verify checks the baselines without the GUI"
	@echo "showcase-run      On demand, not CI: capture SET=1|2|arxiv [DIR=<papers>] [ONLY=] [REF=<tag>] (window + reading PDF per document)"
	@echo "showcase-compare  Compare the latest showcase run of SET with the previous one [AGAINST=<run>|REF=<tag>] [RUN=]"
	@echo "           Exit codes: 0 no difference, 1 differences, failures or documents without a counterpart, 2 tool error or missing outputs, 3 nothing compared"
	@echo "bench      Record rendering benchmarks (SURIMONO_BENCH_RUNS / SURIMONO_BENCH_OUT)"
	@echo "bench-source  Measure source conversion, first/all pages and memory (bench-source-conversion skips WebKit)"
	@echo "bench-latex-class  Measure main-thread LaTeX class detection in Release"
	@echo "bench-prose  Time the writing check on generated Japanese, English and mixed texts (SURIMONO_BENCH_RUNS)"
	@echo "bench-compare  Compare medians: BASE=<json> NEW=<json> [BENCH_THRESHOLD=20]"
	@echo "lint       Check Swift formatting"
	@echo "format     Format Swift sources"
	@echo "package    Build Release, verify signing, and create DMG + ZIP with SHA-256"
	@echo "build-appstore  Build the sandboxed Mac App Store app (target Surimono App Store, Release)"
	@echo "check-appstore  Build it and check that it is sandboxed and carries no Sparkle"
	@echo "clean      Remove build products"

build:
	$(XCODEBUILD) -configuration "$(CONFIGURATION)" build

# open -a looks up a relative path as an application name and fails, so pass an absolute path.
run: build
	open -a "$$(realpath "$(APP)")" $(if $(strip $(FILE)),"$(FILE)")

# The package tests and the hosted app tests do not run at the same time. Measured locally, running test-kit beside
# test-app failed 2 of 4 runs (and 2 of 2 with test-kit niced), each time in a different hosted test that depends on
# waits (FileWatcherTests, WebPageKeyTests, PrintThemePaletteTests), against 0 of 6 sequential runs, and it saved only
# about 20% of the time.
test: test-kit test-app test-tools snapshots-verify

# CI does not run on pull requests or master, so a release is tied to locally run tests through commit statuses
# (local/macos-<major>). Tools/CI/local-status.sh refuses a dirty checkout or a commit that is not HEAD or not pushed.
.PHONY: verify-host record-verification verification-status
# The commit is fixed before the tests run, so a pull or commit during the run makes the record step refuse.
verify-host:
	sha=$$(git rev-parse HEAD) && Tools/CI/local-status.sh preflight && \
	$(MAKE) test-kit test-app && \
	Tools/CI/local-status.sh record "$$(sw_vers -productVersion | cut -d. -f1)" \
		"make test-kit + test-app passed on macOS $$(sw_vers -productVersion)" "$$sha"

record-verification:
	@test -n "$(OS)" -a -n "$(SUMMARY)" || { echo 'usage: make record-verification OS=<major> SUMMARY="..." [COMMIT=<sha>]' >&2; exit 2; }
	Tools/CI/local-status.sh record "$(OS)" "$(SUMMARY)" $(COMMIT)

verification-status:
	Tools/CI/local-status.sh check $(COMMIT)

# The Rendering tests drive WebKit against timeouts. Run alongside the CPU-heavy Core tests on a slow CI runner, they
# timed out, so the targets run one after the other. Run in parallel on a fresh CI runner, several of them still
# timed out together (on 1 of 10 runners in a comparison, against 0 of 10 run serially), so the Rendering tests also
# run one at a time; run in parallel locally, some of them also fail because they share WebKit and static state. Custom
# flags run once as given: SwiftPM joins several --filter options with "or", which would undo the split.
test-kit:
ifeq ($(strip $(SWIFT_TEST_FLAGS)),)
	$(SWIFT_TEST) --filter SurimonoFormatsTests
	$(SWIFT_TEST) --filter SurimonoCoreTests
	$(SWIFT_TEST) --filter SurimonoRenderingTests --no-parallel
else
	$(SWIFT_TEST) $(SWIFT_TEST_FLAGS)
endif

# CI runs Formats and Core on one runner and Rendering on another.
# A reader's wall-clock deadline includes time waiting for a CPU. On the hosted runner,
# run the cases individually so that the rest of the suite cannot starve that reader.
test-formats:
	$(SWIFT_TEST) --filter SurimonoFormatsTests $(if $(GITHUB_ACTIONS),--no-parallel)

test-core:
	$(SWIFT_TEST) --filter SurimonoCoreTests

rst-compare:
	SURIMONO_RST_LIVE=1 SURIMONO_RST_FIXTURES="$(abspath Packages/SurimonoKit/Tests/SurimonoFormatsTests/Fixtures/RST)" $(SWIFT_TEST) --filter 'RSTOracleTests|RSTClipboardTests'

# Needs the pinned SwaTex checkout (swift package resolve in Packages/SurimonoKit); see the script's header.
math-catalog:
	python3 Tools/MathCatalog/generate.py

latex-dump:
	@test -n "$(DIR)" || { echo "Usage: make latex-dump DIR=<directory>" >&2; exit 2; }
	SURIMONO_LATEX_DUMP="$(abspath $(DIR))" $(SWIFT_TEST) --filter LaTeXCorpusDumpTests

# DIR here is where the manuscripts are (one folder each, or a manifest.json); latex-dump's DIR is its output.
# The manuscripts stay outside the repository. OUT defaults to build/latex-coverage/<time>; BASELINE is an earlier OUT.
LATEX_COVERAGE = swift run -c release --package-path Tools/LaTeXCoverage latex-coverage
latex-coverage:
	@test -n "$(DIR)" || { echo "Usage: make latex-coverage DIR=<manuscripts> [OUT=<run>] [BASELINE=<run>] [MANIFEST=<file>] [HTML=1]" >&2; exit 2; }
	$(LATEX_COVERAGE) run "$(abspath $(DIR))" "$(abspath $(or $(OUT),build/latex-coverage/$(shell date +%Y%m%d-%H%M%S)))" \
		$(if $(MANIFEST),--manifest "$(abspath $(MANIFEST))") $(if $(BASELINE),--baseline "$(abspath $(BASELINE))") $(if $(HTML),--html)

latex-coverage-compare:
	@test -n "$(BEFORE)" -a -n "$(AFTER)" || { echo "Usage: make latex-coverage-compare BEFORE=<run> AFTER=<run>" >&2; exit 2; }
	$(LATEX_COVERAGE) compare "$(abspath $(BEFORE))" "$(abspath $(AFTER))"

# Keep the opt-in measurement harness out of normal rendering and the ordinary test run.
latex-line-dump:
	@test -n "$(DIR)" || { echo "Usage: make latex-line-dump DIR=<directory> CHROMIUM=<headless executable>" >&2; exit 2; }
	@set -e; inputs=$$(mktemp -d); trap 'rm -rf "$$inputs"' EXIT; \
	SURIMONO_LATEX_LINE_INPUTS="$$inputs" $(SWIFT_TEST) --filter LaTeXLatinCorpusInputs; \
	SURIMONO_LATEX_LINE_DUMP="$(abspath $(DIR))" node Benchmarks/dump-latex-lines.mjs "$$inputs"; \
	SURIMONO_LATEX_LINE_DUMP="$(abspath $(DIR))/timing" node Benchmarks/dump-latex-lines.mjs "$$inputs/timing"; \
	SURIMONO_LATEX_TIMING_MEASUREMENTS="$(abspath $(DIR))/timing" $(SWIFT_TEST) --filter LaTeXLatinCorpusInputs/measuredPageCounts

# The native export includes the actual page-reference passes and final document line plan.
# PDF=1 also exports each reading PDF. BOXES=1 adds the measured word boxes for diagnosis.
latex-line-dump-webkit:
	@test -n "$(DIR)" || { echo "Usage: make latex-line-dump-webkit DIR=<directory> [PDF=1] [BOXES=1]" >&2; exit 2; }
	SURIMONO_LATEX_WEBKIT_LINE_DUMP="$(abspath $(DIR))" SURIMONO_LATEX_WEBKIT_PDFS="$(PDF)" \
	SURIMONO_LATEX_WEBKIT_BOXES="$(BOXES)" $(SWIFT_TEST) --filter LaTeXWebKitLineDumpTests --no-parallel

test-rendering:
	$(SWIFT_TEST) --filter SurimonoRenderingTests --no-parallel

# Sanitized builds go to their own scratch paths, so they neither replace nor invalidate the ordinary debug build.
# Each target runs all three test targets even when one fails, and fails at the end if any did. The tests run one
# at a time: run side by side under AddressSanitizer, the Core tests took 224 to 401 seconds and several one-minute
# limits ran out (a test that needs 2.5 seconds alone took 94); one at a time they took 146 seconds.
.PHONY: test-kit-asan test-kit-tsan robustness robustness-rendering
test-kit-asan test-kit-tsan: SANITIZER = $(if $(filter test-kit-asan,$@),address,thread)
test-kit-asan test-kit-tsan:
	@status=0; \
	$(SWIFT_TEST) --sanitize=$(SANITIZER) --scratch-path build/sanitize/$(SANITIZER) --filter SurimonoFormatsTests \
		--no-parallel || status=1; \
	$(SWIFT_TEST) --sanitize=$(SANITIZER) --scratch-path build/sanitize/$(SANITIZER) --filter SurimonoCoreTests \
		--no-parallel || status=1; \
	$(SWIFT_TEST) --sanitize=$(SANITIZER) --scratch-path build/sanitize/$(SANITIZER) --filter SurimonoRenderingTests \
		--no-parallel || status=1; \
	exit $$status

# Long and local. The readers run in child test processes, so the driver can name the input that ended one.
# SANITIZE=address reads under AddressSanitizer, from the same build as test-kit-asan.
ROBUSTNESS_BUILD = $(if $(strip $(SANITIZE)),--sanitize=$(SANITIZE) --scratch-path build/sanitize/$(SANITIZE))
robustness:
	swift build --package-path Packages/SurimonoKit --build-tests $(ROBUSTNESS_BUILD)
	python3 Benchmarks/robustness.py --seconds "$(SECONDS)" --seed "$(SEED)" --start "$(START)" \
		$(if $(strip $(FORMAT)),--format "$(FORMAT)") $(if $(strip $(COUNT)),--count "$(COUNT)") \
		$(if $(strip $(REPLAY)),--replay "$(REPLAY)") $(if $(strip $(SHORT)),--short) \
		$(if $(strip $(FIXED)),--fixed-only) -- $(SWIFT_TEST) $(ROBUSTNESS_BUILD)

robustness-rendering:
	SURIMONO_ROBUSTNESS_WEB=1 $(SWIFT_TEST) --filter RenderingRobustnessTests --no-parallel

bench:
	SURIMONO_BENCH=1 swift test --package-path Packages/SurimonoKit --disable-sandbox --filter RenderingBenchmarks --no-parallel

# A fresh test process per input keeps earlier WebKit sessions out of the footprint.
.PHONY: bench-source bench-source-conversion
bench-source bench-source-conversion:
	@set -e; for input in 1000 10000 50000 over-highlight; do \
		SURIMONO_BENCH_SOURCE=$$input SURIMONO_BENCH_SOURCE_RENDER=$(if $(filter bench-source,$@),1,0) \
		$(SWIFT_TEST) --disable-sandbox --filter SourceTypesettingBenchmarks --no-parallel; \
	done

.PHONY: bench-latex-class
bench-latex-class:
	SURIMONO_BENCH_LATEX_CLASS=1 $(SWIFT_TEST) --disable-sandbox -c release -debug-info-format none --filter LaTeXClassBenchmarks --no-parallel

.PHONY: bench-large-text
bench-large-text:
	@set -e; for input in text1MB text10MB text50MB csv10k csv100k csv500k; do \
		SURIMONO_BENCH_LARGE_TEXT=$$input $(SWIFT_TEST) --filter LargeTextConversionBenchmarks --no-parallel; \
	done

.PHONY: bench-pages bench-pages-rendering bench-pages-window
bench-pages: bench-pages-rendering bench-pages-window

bench-pages-rendering:
	@set -e; for input in booklet pdf-300 deck images-20; do \
		SURIMONO_BENCH_PAGES=1 SURIMONO_BENCH_PAGE_INPUT=$$input $(SWIFT_TEST) --disable-sandbox --filter PageThumbnailBenchmarks --no-parallel; \
	done

.PHONY: bench-scrubber bench-scrubber-rendering bench-scrubber-window
bench-scrubber: bench-scrubber-rendering bench-scrubber-window

bench-scrubber-rendering:
	@set -e; for input in booklet pdf-300 pdf-2000 deck; do \
		SURIMONO_BENCH_SCRUB=1 SURIMONO_BENCH_PAGES=1 SURIMONO_BENCH_PAGE_INPUT=$$input $(SWIFT_TEST) --disable-sandbox --filter PageThumbnailBenchmarks --no-parallel; \
	done

bench-scrubber-window:
	TEST_RUNNER_SURIMONO_BENCH_SCRUB=1 $(filter-out -quiet,$(XCODEBUILD)) -configuration Debug -only-testing:SurimonoTests/PageScrubberWindowBenchmarks test

bench-pages-window:
	TEST_RUNNER_SURIMONO_BENCH_PAGES=1 $(filter-out -quiet,$(XCODEBUILD)) -configuration "$(CONFIGURATION)" -only-testing:SurimonoTests/PageDrawerWindowBenchmarks test

# The writing check alone: no WebKit, so it needs neither the sandbox off nor a serial run.
.PHONY: bench-prose
bench-prose:
	SURIMONO_BENCH_PROSE=1 $(SWIFT_TEST) --filter ProseCheckBenchmarks

bench-compare:
	python3 Benchmarks/compare.py "$(BASE)" "$(NEW)" --threshold "$(BENCH_THRESHOLD)"

test-app:
	$(XCODEBUILD) -configuration "$(CONFIGURATION)" test

lint:
	xcrun swift-format lint --strict --recursive --parallel $(SWIFT_PATHS)

format:
	xcrun swift-format format --in-place --recursive --parallel $(SWIFT_PATHS)

package:
	$(XCODEBUILD) -configuration Release MARKETING_VERSION="$(MARKETING_VERSION)" CURRENT_PROJECT_VERSION="$(BUILD_NUMBER)" build
	codesign --verify --deep --strict "$(RELEASE_APP)"
	mkdir -p build/release
	ditto -c -k --keepParent "$(RELEASE_APP)" "build/release/Surimono-$(VERSION).zip"
	cd build/release && shasum -a 256 "Surimono-$(VERSION).zip" > "Surimono-$(VERSION).zip.sha256"
# The disk image holds the app next to a link to /Applications, so installing is one drag. hdiutil on CI runners
# sometimes fails with "Resource busy", so it gets a few tries.
	rm -rf build/dmg
	set -e; trap 'rm -rf build/dmg' EXIT; \
	mkdir -p build/dmg; \
	ditto "$(RELEASE_APP)" build/dmg/Surimono.app; \
	ln -s /Applications build/dmg/Applications; \
	for attempt in 1 2 3; do \
		if hdiutil create -volname Surimono -srcfolder build/dmg -ov -format UDZO "build/release/Surimono-$(VERSION).dmg"; then break; fi; \
		[ $$attempt -lt 3 ] || exit 1; sleep 5; \
	done
	cd build/release && shasum -a 256 "Surimono-$(VERSION).dmg" > "Surimono-$(VERSION).dmg.sha256"

build-appstore:
	xcodebuild -quiet -project Surimono.xcodeproj -scheme "Surimono App Store" -derivedDataPath "$(APP_STORE_DERIVED_DATA)" -destination 'platform=macOS' -configuration Release build

# The App Store build must be sandboxed and must not carry or load Sparkle: the App Store updates the app.
check-appstore: build-appstore
	test -x "$(APP_STORE_APP)/Contents/PlugIns/SurimonoQuickLook.appex/Contents/MacOS/SurimonoQuickLook"
	@set -eu; app="$(APP_STORE_APP)/Contents/Info.plist"; ext="$(APP_STORE_APP)/Contents/PlugIns/SurimonoQuickLook.appex/Contents/Info.plist"; \
	for key in CFBundleShortVersionString CFBundleVersion; do \
		parent="$$(plutil -extract "$$key" raw "$$app")"; child="$$(plutil -extract "$$key" raw "$$ext")"; \
		test -n "$$parent" && test "$$child" = "$$parent" || { echo "Quick Look: $$key mismatch"; exit 1; }; \
	done; \
	parent="$$(plutil -extract CFBundleIdentifier raw "$$app")"; child="$$(plutil -extract CFBundleIdentifier raw "$$ext")"; \
	test "$$child" = "$$parent.QuickLook"
	@set -eu; signed="$$(codesign -d --entitlements - --xml "$(APP_STORE_APP)/Contents/PlugIns/SurimonoQuickLook.appex")"; \
	entitlements="$$(printf '%s' "$$signed" | plutil -convert json -o - -)"; \
	printf '%s' "$$entitlements" | jq -e 'type == "object" and .["com.apple.security.app-sandbox"] == true and .["com.apple.security.files.user-selected.read-only"] == true and (.["com.apple.security.network.client"] != true) and (.["com.apple.security.network.server"] != true) and all(keys[]; startswith("com.apple.security.temporary-exception") | not)' >/dev/null
	codesign -d --entitlements - --xml "$(APP_STORE_APP)" 2>/dev/null | grep -q '<key>com.apple.security.app-sandbox</key><true/>'
	frameworks="$$(find "$(APP_STORE_APP)" -name Sparkle.framework -print)" && test -z "$$frameworks"
	libraries="$$(otool -L "$(APP_STORE_APP)/Contents/MacOS/Surimono")" && ! printf '%s\n' "$$libraries" | grep -q Sparkle
	info="$$(plutil -convert json -o - "$(APP_STORE_APP)/Contents/Info.plist")" && printf '%s\n' "$$info" | jq -e 'type == "object" and all(.. | objects | keys[]; startswith("SU") | not)' >/dev/null
	plutil -lint "$(APP_STORE_APP)/Contents/Resources/PrivacyInfo.xcprivacy"
	private_api="$$(strings "$(APP_STORE_APP)/Contents/MacOS/Surimono")" && ! printf '%s\n' "$$private_api" | grep -q '_setDrawsBackground'
	@echo "AppStore build: sandboxed, no Sparkle, no private background API"

clean:
	rm -rf build "$(DERIVED_DATA)" "$(APP_STORE_DERIVED_DATA)" Packages/SurimonoKit/.build

.PHONY: snapshots snapshots-selfcheck snapshots-report snapshots-approve snapshots-reference snapshots-baseline test-tools
.PHONY: snapshots-check snapshots-update snapshots-publish snapshots-rebase snapshots-discard snapshots-ref-run snapshots-verify snapshots-fetch
SNAPSHOTS = swift run -c release --package-path Tools/Snapshots surimono-snapshots
# Runs, reference runs and the extracted visual baselines live in $(git rev-parse --git-common-dir)/surimono-snapshots,
# shared by every worktree (SNAPSHOT_STORE overrides it). The visual baselines are kept on refs/snapshots/baseline.
export ONLY REF FORCE_SCALE AGAINST REBASELINE CONFIRM RUN STRICT
SNAPSHOT_RUN ?= $(shell date -u +%Y%m%d-%H%M%S)-$(shell uuidgen | cut -c1-8 | tr A-Z a-z)

test-tools:
	swift test --package-path Tools/PageAX
	swift test --package-path Tools/Snapshots
	swift test --package-path Tools/LaTeXCoverage
	swift test --package-path Tools/Showcase

snapshots:
	$(MAKE) build CONFIGURATION=Debug
	$(SNAPSHOTS) render "$(abspath $(DERIVED_DATA))/Build/Products/Debug/Surimono.app" "$(SNAPSHOT_RUN)"

# Check: compare this checkout with the published baseline of this macOS version and scale. A missing baseline does
# not stop the capture: the report decides the exit code. With REF= or AGAINST=, compare with a reference run instead
# (snapshots-ref-run captures the full manifest first when it is missing; ONLY still narrows the current capture).
snapshots-check:
ifneq ($(strip $(REF)$(AGAINST)),)
ifneq ($(strip $(REF)),)
	$(SNAPSHOTS) ref-run-exists || $(MAKE) snapshots-ref-run ONLY=
endif
else
	$(SNAPSHOTS) fetch --allow-missing
endif
	$(MAKE) snapshots
	$(SNAPSHOTS) report

# Update: render and report against the current baseline. Approving and publishing stay separate, explicit steps.
snapshots-update:
	$(SNAPSHOTS) fetch --allow-missing
	$(MAKE) snapshots
	@status=0; $(SNAPSHOTS) report || status=$$?; \
	if [ $$status -eq 2 ]; then exit 2; fi; \
	echo; \
	echo "Read report.html above, then approve what you meant to change:"; \
	echo "  make snapshots-approve ONLY=\"id id\"   (same macOS as the baseline)"; \
	echo "  make snapshots-approve REBASELINE=1     (every case at once, after a macOS upgrade or for a new scale)"; \
	echo "Then STRICT=1 make snapshots-verify, commit the numbers under Snapshots/baseline/ with the change, and push the images: make snapshots-publish"

snapshots-fetch:
	$(SNAPSHOTS) fetch

snapshots-selfcheck:
ifneq ($(strip $(FIRST)$(SECOND)),)
	$(SNAPSHOTS) selfcheck-files "$(FIRST)" "$(SECOND)"
else
	$(MAKE) build CONFIGURATION=Debug
	$(SNAPSHOTS) selfcheck "$(abspath $(DERIVED_DATA))/Build/Products/Debug/Surimono.app" "$(SNAPSHOT_RUN)"
endif

snapshots-report:
	$(SNAPSHOTS) report

snapshots-approve:
	$(SNAPSHOTS) approve

# Prints what would replace the remote baseline ref; pushes only with CONFIRM=1. Refuses when the remote moved since
# the approval; snapshots-rebase re-applies the local approvals onto the remote's current tree.
snapshots-publish:
	$(SNAPSHOTS) publish

snapshots-rebase:
	$(SNAPSHOTS) rebase

# Drops exactly the unpublished approval a refused rebase printed (APPROVAL=<baseline OID>:<record OID>).
snapshots-discard:
	$(SNAPSHOTS) discard "$(APPROVAL)"

snapshots-reference:
	$(SNAPSHOTS) reference

snapshots-ref-run:
	@Tools/Snapshots/ref-run.sh "$(abspath $(DERIVED_DATA))"

# The old name: a ref no longer becomes a visual baseline, it becomes a reference run to compare with.
snapshots-baseline:
	@echo "snapshots-baseline is now snapshots-ref-run: it captures REF into a reference run and leaves the baselines alone."
	$(MAKE) snapshots-ref-run

# GUI-free consistency check of the numeric baselines, and of the visual baseline's meta.json when the ref is local.
# A ref that differs from this branch is a warning; STRICT=1 (right after an approval) makes it an error.
snapshots-verify:
	swift run --package-path Tools/Snapshots surimono-snapshots verify

.PHONY: math-corpus
math-corpus:
	@set -eu; files=$$(mktemp); trap 'rm -f "$$files"' EXIT; \
	git ls-files Samples AppTests Packages/SurimonoKit/Tests Snapshots/corpus Snapshots/fixtures Snapshots/specimen.md | \
		LC_ALL=C grep -Ei '\.(tex|latex|ltx|md|markdown|mdown|mkdn|mkd|qmd|rmd|rmarkdown|rst|rest|org|ipynb|asciidoc|adoc|dj|djot|textile|wiki|mediawiki|wikitext|docx)$$' | \
		grep -vE '/README\.md$$' | LC_ALL=C sort > "$$files"; \
	SURIMONO_MATH_CORPUS="$$files" $(SWIFT_TEST) --filter AppMathCorpusTests

# Showcase: the long documents in Snapshots/showcase (SET=1, SET=2) or arXiv sources outside the repository
# (SET=arxiv DIR=<one folder per paper>). On demand only. Runs live in the snapshot store under showcase-runs/.
# DIR and FROM are passed as given (relative to the repository root) so folder names may contain spaces.
.PHONY: showcase-run showcase-compare showcase-import
SHOWCASE = swift run -c release --package-path Tools/Showcase surimono-showcase
showcase-run:
ifneq ($(strip $(REF)),)
	@Tools/Showcase/ref-run.sh "$(abspath $(DERIVED_DATA))" "$(SET)" "$(DIR)"
else
	$(MAKE) build CONFIGURATION=Debug
	$(SHOWCASE) run --set "$(SET)" --dir "$(DIR)" --only "$(ONLY)" --run "$(RUN)" \
		--app "$(abspath $(DERIVED_DATA))/Build/Products/Debug/Surimono.app"
endif

showcase-compare:
	$(SHOWCASE) compare --set "$(SET)" --dir "$(DIR)" --run "$(RUN)" --against "$(AGAINST)" --ref "$(REF)"

# Converts a capture folder of the 2026-11 QA scripts (log.csv, pdf/, shots/) into a run: FROM=<folder> NAME=<run>.
showcase-import:
	$(SHOWCASE) import --set "$(SET)" --dir "$(DIR)" --from "$(FROM)" --name "$(NAME)"
