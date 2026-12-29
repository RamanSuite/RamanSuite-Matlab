function run_ci()
%RUN_CI  The test suites that need no window, as continuous integration runs
%   them: errors out if any check fails.
%
%       >> cd MATLAB, addpath tests, run_ci
%
%   The window suites (test_fit_app, test_stages_app, ...) need a display and
%   are run by hand.

root = fileparts(fileparts(mfilename("fullpath")));
addpath(root);
ramanSuiteOnPath;
addpath(fullfile(root, "tests"));

suites = ["test_fit_engine" "test_baseline" "test_clean" "test_physics"];
bad = 0;
for k = 1:numel(suites)
    r = feval(suites(k));
    bad = bad + sum(~[r.pass]);
    fprintf("CI %s: %d of %d passed\n", suites(k), sum([r.pass]), numel(r));
end
close all force
assert(bad == 0, "raman:ci:failed", "%d check(s) failed", bad);
end
