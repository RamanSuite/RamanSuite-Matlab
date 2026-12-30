# Contributing

## Report a problem

* In the add-on: **Help > Report a problem**, or open an issue here.
* Say what you did, what you expected, what happened, and your MATLAB release.

## Change the code

1. MATLAB R2024b; in this folder run `ramanSuiteOnPath`.
2. Work on your own branch.
3. Run the tests: `addpath tests, run_ci` (no window), and the window suites such as `test_app_shell`.
4. Open a pull request: what changed and why.

## Rules

* `+raman` holds the analysis; the window is in `+raman/+app` and `RamanApp.m`.
* Plain words in the interface; no long dashes or double hyphens anywhere.
* No personal information (names, e-mail addresses, own folder paths).
* The version is stated in `RamanApp.m`, `Contents.m` and `docs/CHANGELOG.md`; they must agree.

## Releases

* Tests run on every push and pull request (while the repository is public).
* Push a tag (`v0.1.0`) to build both installers (`RamanSuite-R2024b.mlappinstall`, `RamanSuite-R2025b.mlappinstall`) and publish a release.

## Help pages

After changing the window: `tools/makeHelpImages`, then `tools/makeGuide`.
