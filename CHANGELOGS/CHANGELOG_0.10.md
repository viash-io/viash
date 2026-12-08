# Viash 0.10.0 (yyyy-MM-dd): TODO Add title

TODO add summary

## NEW FUNCTIONALITY

* `ns build`, `build`, `test`, `ns test`: The `.build.yaml` file now contains the package config used for the build under `.package_config`, with `__merge__`s resolved and command line overrides such as `--src`, `--target` and `--config_mods` applied (PR #948).
  This file is written to the target folder for `ns build`, the output folder for `build`, and each component's temporary test folder for `test` and `ns test`.
  Each `ns build` overwrites the file, so after a partial build (e.g. with `--query`) it reflects the settings of the most recent build, not necessarily those of every component in the target folder.

## MINOR CHANGES

* `bash_script` resource: The deprecation warning for an unset `use_jq` now includes an example config (PR #949).

## BUG FIXES

* `docker`: Fix output files getting the wrong owner (e.g. uid `100999`) when using rootless podman or rootless Docker as the `docker` command (PR #951).
  The output files are now only chowned when they are not already owned by the current user, and the new owner is determined inside the container, so it is also correct for rootless engines and images with a non-root `USER`.
  Set the `VIASH_DOCKER_CHOWN` environment variable to `false` or `0` to skip the chown step altogether.

* `config`: Fix crash ("Could not find placeholder for text field") when building a component with multiple inline `text` resources that share a filename (PR #939).
  Inline text resources in different folders, e.g. `dest: a/notes.txt` and `dest: b/notes.txt`, now build correctly.
  Different resources with the same destination now give a clear config error instead of overwriting each other. Identical resources, e.g. added twice through `__merge__`, are still allowed.

* `ns test`: Fix only the first engine being tested for components with multiple engines and a remote dependency. The other engines failed to copy the dependency, yet the command still exited with code 0 (PR #937).
  The dependency checkouts are now removed once all engines have been tested. `ns test` now exits with a non-zero code when it aborts on an unexpected error.
  A checkout that cannot be removed now logs a warning instead of failing an otherwise successful build or test.

* `ns test`: Fix the command exiting with code 0 when a test failed or a Docker image failed to build (PR #946).
  It now exits with code 1 if any test or build fails. Components without tests still exit with code 0.

* `executable` runner: Fix the `min`/`max` check of `double` arguments rejecting values like `+1` and `1e0`, and using the wrong bound for very small or large limits such as `100000000` (PR #940).
  Also fix the "has be" typo in `min`/`max` error messages, and numbers like `+1`, `.5` and `007` not reaching the script.

* `Nextflow` runner: Fix optional output files with `must_exist: false` and `required: false` always getting a default path such as `$id.$key.output.txt`, so the script always received a value for them (PR #945).
  Such outputs are now only passed to the script when a value is given.

* `viash run`: Fix package bundles hanging for namespaced components (e.g. `vsh://openpipeline@v4.2.0/qc/calculate_qc_metrics`), and run the bundle's prebuilt executable instead of rebuilding it, which failed for components with a script file (PR #943).

* `Nextflow` runner: Fix unset optional arguments and unset `meta` values (e.g. `meta["memory_gb"]` when no memory is set) being left out of `par` and `meta` (PR #944).
  They are now passed as `null` (e.g. `None` in Python), as in the `executable` runner and in Viash 0.9, so scripts that do `par["arg"]` or `meta["memory_gb"]` no longer fail with a `KeyError`.

* `Nextflow` runner: Fix non-file arguments with `multiple: true` reaching the script as a single string joined by `multiple_sep` (e.g. `"a;b;c"`) instead of a list (PR #952).
  Multiple output files are now passed as a list as well, as in the `executable` runner.
  Upgrading from 0.10.0-RC1: scripts that split `par["x"]` on `multiple_sep` themselves now receive a list instead of a joined string. Bash scripts without `use_jq: true` still receive a joined string.
  Also fix `boolean` values given as strings, e.g. `--booleans "true;false"`, all being read as `true`. They are now parsed as in the `executable` runner: only `true`, `false`, `yes` and `no` are accepted, in lowercase, capitalized or all caps.
  This can break existing pipelines: other strings, such as `"1"`, `"0"` or `"y"` from a CSV samplesheet loaded through `fromState`, used to be read as `true` and now give a type error.

# Viash 0.10.0-RC1 (2026-11-02): JSON-based parameter passing and removal of deprecated functionality

This release changes how argument values reach your scripts. Viash no longer injects values directly into the script code. It now writes them to a JSON file that each language parses at runtime.
This fixes a long list of bugs with special characters such as backticks, quotes, dollar signs and newlines. It also lets you unset arguments and computational requirements at runtime using `UNDEFINED`.
In Bash scripts, `multiple: true` arguments are now real bash arrays instead of semicolon-separated strings.

The deprecated `functionality` and `platforms` fields have been removed together with the old Nextflow helper functions and `map`/`mapId`/`mapData`/... arguments.
The `repository`/`repositories` dependency keys are renamed to `package`/`packages`. The old keys still work but now give a deprecation warning.
Components can now be run straight from a ViashHub package bundle without building them first (`viash run vsh://...`).

Running the Viash jar now requires Java 17 or newer.

## NEW FEATURES

* `Nextflow` runner: Add support for the `secret` directive (PR #886).
  This allows Nextflow secrets to be injected into a process as environment variables, e.g. `secret "MY_SECRET"`.

* `Nextflow` runner: specifying a non-existent argument as a hashmap key for `fromState` and `toState` now raises an error (PR #793).

* `config run`: Add option to run a component using a package bundle downloaded from ViashHub (PR #816).
  This allows for running a component without having to build it first.
  Example: `viash run vsh://toolbox@v0.1.0/yq -- --input input.yaml --output output.yaml`.

* `Parameter passing`: Add support for unsetting argument values and computational requirements at runtime (PR #762, fixes #375).
  * Pass the literal `UNDEFINED` (unquoted) to set a single-value argument to undefined/null: `./my_component --arg UNDEFINED`
  * Pass `UNDEFINED_ITEM` as a value in a multi-value argument to represent a missing item: `./my_component --args "value1;UNDEFINED_ITEM;value3"`
  * Unset computational requirements with `---cpus UNDEFINED` or `---memory UNDEFINED`
  * Quote the values (`'"UNDEFINED"'` or `"'UNDEFINED'"`) to pass the literal string `UNDEFINED` instead of null.

## BREAKING CHANGES

* `Viash`: Bump Scala to 3.9.0, which raises the minimum Java version required to run the Viash jar from Java 11 to Java 17 (PR #925).
  The native binary is not affected.

* `Dependencies`: Rename the `repository`/`repositories` nomenclature to `package`/`packages` (PR #920).
  The old `repository`/`repositories` keys are deprecated but remain supported for backwards compatibility and will be removed in a future release; when both the old and new key are used together, the new key wins and a dedicated warning is printed (in addition to the regular deprecation warning) so the old key isn't silently ignored.
  The local cache of checked-out git dependencies also moved from `~/.viash/repositories` to `~/.viash/packages`; the first build after upgrading re-clones every git dependency (existing caches under the old path are no longer used and can be deleted), so expect a slower first CI run.
  As with previous deprecated-field renames, `config_mods` are not rewritten: a postparse mod (e.g. in a `_viash.yaml`) that still targets `.repositories` or `.dependencies[...].repository` will silently no longer match anything and should be updated to `.packages`/`.package`.

* `Nextflow` runner: remove deprecated `map`, `mapId`, `mapData`, `mapPassthrough` and `renameKeys` arguments (PR #792).

* `Nextflow` runner: remove helper functions: `setWorkflowArguments`, `getWorkflowArguments`, `strictMap`, `passthroughMap`, `passthroughFlatMap`,  `passthroughFilter`, `channelFromParams`, `runComponents` (PRs #792, #811).

* Remove deprecated functionality `functionality` and `platforms` (PR #832).

* `Bash scripts`: Arguments with `multiple: true` are now stored as bash arrays instead of semicolon-separated strings (PR #762).
  Update scripts to use array syntax: `for item in "${par_inputs[@]}"; do ...` instead of IFS splitting.

## BUG FIXES

* `config view`, `ns list` and `.config.vsh.yaml`: Keep `null` values inside `info` fields instead of stripping them (PR #930).
  Empty objects and arrays inside the top-level `info` field are now kept as well, and a blank top-level `info: {}` is no longer removed.

* `Config parsing`: Fix an empty or comment-only `.vsh.yaml` config file causing a `NullPointerException` or an opaque decode error; this now raises a clear "config file is empty" error instead (PR #895).

* `NextflowRunner`: Automatically convert integers to doubles when argument type is `double` (port of PR #824, PR #825).

* `Parameter passing`: Fix handling of special characters in argument values (PR #762, fixes #619, #705, #763, #821, #840).
  * Backticks in argument values no longer cause command substitution
  * Backslash-quote sequences (`\'`) no longer break Python syntax
  * Dollar signs, newlines, and other special characters are properly preserved

* `Dependencies`: Provide a clear error message when a dependency's config fails to parse instead of an opaque `NoSuchElementException` (PR #896).
  This can happen when running Viash with Java 17 and a non-UTF-8 default file encoding (e.g. `-Dfile.encoding=ascii`).

* `Config build`: Strip credentials from the git remote URL before storing it in `.build_info.git_remote`, even when the
  username contains characters outside `\w` (e.g. `x-access-token`) (PR #897).

* `testBenches`: set `-ansi-log false` when running Nextflow in order to test against all captured sequential output (PR #911).

* `Dependencies`: Clean up the temporary directories used to check out remote (git/github/vsh) dependency repositories; previously these were never removed, so repeated builds/tests would accumulate them under `/tmp` (PR #916).

* `ns build`: Build local dependencies of the selected components when filtering with a query (PR #927).
  Components that do not match the query but are (transitively) required as a local dependency are now built as well, including `--setup` and `--push` of their containers, and are counted in the build summary.
  `ns test` and `ns exec` are not affected.

* `viash run`: Fix `---debug` failing with "the input device is not a TTY" when using the Docker engine (PR #917). stdin, stdout and stderr are now inherited directly from the real terminal for this interactive session, matching the behaviour of running a built executable directly.

* `Nextflow` runner: Fix a bug where a script line starting with `|` (e.g. `|| echo_exit_code="$?"`) was mangled or dropped from the generated `rawScript`, because it was mistaken for a Scala (or, at Nextflow runtime, Groovy) `stripMargin` delimiter (PR #915).

* `BashWrapper` (native, executable and Docker runners): Fix the same `|`-mangling bug (e.g. `|| echo_exit_code="$?"`) in the generated wrapper script, and fix a bash syntax error that could occur when checking a `multiple: true` argument that also has a `min`/`max`/type constraint (PR #915).

* `BashWrapper`: Fix defaults of `multiple: true` arguments being stored as a single joined string instead of an array (PR #922).
  Defaults are now handled the same way as values passed on the command line: e.g. `default: [1, 2, 3]` on an `integer` argument passes type validation, and a script receives `default: [a, b]` as `['a', 'b']` instead of `['a;b']`.

* `Config mods`: Fix whole numbers outside of the integer range (e.g. `.default := [934812383453]`) crashing the config mod parser with a `NumberFormatException` (PR #922).

* `viash`: Suppress the "terminally deprecated method in sun.misc.Unsafe" warning printed on every invocation when running Viash with Java 23 or newer (PR #926).

## MINOR CHANGES

* `Executable`: Add more info to the --help (PR #802).

* `ANC`: Improve error handling and reduce log spamming (PR #890).

* `Arguments`: Fix inconsistent `multiple_sep` documentation and examples, clarify that output file arguments with `multiple: true` require a pattern containing the wildcard character `*`, and improve the related error message (PR #923).

## INTERNAL CHANGES

* `Parameter passing`: Switch from code injection to JSON-based parameter passing (PR #762).
  Instead of injecting argument values directly into script code, values are now stored in a JSON file
  (`params.json`) and parsed at runtime using language-specific JSON parsers. This approach is more
  robust, easier to debug, and handles special characters (backticks, quotes, newlines) correctly.

* `Regex`: Rewrite regexes with potentially incomplete matches so they no longer need to be marked `@unchecked` (PR #895).

* `Circe`: Add a helper method for combined encoding & decoding of top-level sealed traits, reducing the chance of errors in this pattern (PR #895).

* `NextflowRunner`: Removed internal `CustomTraceObserver` class and `collectTraces` method for nextflow runner (PR #909)
