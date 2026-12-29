function startup()
%STARTUP  Put RamanSuite on the MATLAB path and report the environment.
%
%   Run this once per session from the RamanSuite folder:
%
%       >> startup
%
%   RAMANSUITE does the same path setup and opens the window in one go; this
%   is the version that also says what MATLAB has to work with.
%
%   The suite is path-independent: move or rename the folder and this still
%   works. Nothing writes outside the folder you point analyses at.

if isdeployed, return, end      % the compiled program sets up nothing here
root = fileparts(mfilename("fullpath"));
addpath(root);
ramanSuiteOnPath(root);          % and no other copy, e.g. the installed app
addpath(fullfile(root, "tests"));

fprintf("RamanSuite on the path (%s)\n", root);

% --- toolbox check --------------------------------------------------------
% Report rather than fail: most of the suite works without the optional ones.
need = [ ...
    "Optimization Toolbox",                     "lsqcurvefit"; ...
    "Curve Fitting Toolbox",                    "smooth"; ...
    "Statistics and Machine Learning Toolbox",  "nlparci"; ...
    "Parallel Computing Toolbox",               "parpool"; ...
    "Signal Processing Toolbox",                "findpeaks"];
missing = string.empty;
for k = 1:size(need,1)
    if exist(need(k,2), "file") == 0
        missing(end+1) = need(k,1); %#ok<AGROW>
    end
end
if isempty(missing)
    fprintf("  all optional toolboxes present\n");
else
    fprintf("  not installed: %s\n", strjoin(missing, ", "));
    fprintf("  (peak fitting needs Optimization; the rest degrade gracefully)\n");
end

n = numel(keys(raman.model.library(Refresh=true)));
r = numel(raman.io.importers(Refresh=true));
fprintf("  %d model components, %d file readers registered\n", n, r);
end
