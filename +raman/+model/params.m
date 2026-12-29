function T = params(names, defaults, lower, upper, opts)
%PARAMS  Build the parameter table a raman.model.Component expects.
%
%   T = raman.model.params(NAMES, DEFAULTS, LOWER, UPPER) returns a table with
%   one row per parameter. LOWER and UPPER default to -Inf / +Inf.
%
%   Name-value options:
%       Fixed        logical vector, parameters held at their default
%       Unit         string vector, for display only
%       Description  string vector, shown in the UI parameter table
%
%   Example:
%       T = raman.model.params(["A" "tau" "c0"], [500 150 20], ...
%                              [0 1 0], [1e5 1e4 1e4], ...
%                              Unit=["a.u." "cm^-1" "a.u."]);
%
%   See also raman.model.Component, raman.model.fromExpression

arguments
    names    (1,:) string
    defaults (1,:) double
    lower    (1,:) double = -inf(1, numel(names))
    upper    (1,:) double =  inf(1, numel(names))
    opts.Fixed       (1,:) logical = false(1, numel(names))
    opts.Unit        (1,:) string  = strings(1, numel(names))
    opts.Description (1,:) string  = strings(1, numel(names))
end

n = numel(names);
check = @(v, what) assert(numel(v) == n, "raman:model:params:size", ...
    "%s has %d entries but there are %d parameter names.", what, numel(v), n);
check(defaults, "Defaults");
check(lower, "Lower");
check(upper, "Upper");
check(opts.Fixed, "Fixed");
check(opts.Unit, "Unit");
check(opts.Description, "Description");

if numel(unique(names)) ~= n
    dupNames = unique(names(histcounts(categorical(names), categorical(unique(names))) > 1));
    error("raman:model:params:duplicate", ...
        "Duplicate parameter name(s): %s.", strjoin(dupNames, ", "));
end

T = table(names(:), defaults(:), lower(:), upper(:), opts.Fixed(:), ...
    opts.Unit(:), opts.Description(:), ...
    VariableNames=["Name" "Default" "Lower" "Upper" "Fixed" "Unit" "Description"]);
end
