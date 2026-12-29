function L = library(opts)
%LIBRARY  The catalogue of model components available to the app.
%
%   L = raman.model.library() returns a containers.Map from component name to
%   raman.model.Component, assembled from three sources, later ones winning:
%
%       1. built-ins        builtinComponents.m (spectra) and
%                           trendComponents.m (omega(T), Gamma(T), area(T))
%       2. user plugins     RamanSuite/userlib/{bg_,peak_,cont_}*.m
%       3. session          anything passed to raman.model.register
%
%   So a user plugin named "quadQEP" replaces the built-in of that name without
%   any edit to the app, and a session registration overrides both.
%
%   raman.model.library("Refresh", true) rescans the folders, call it after
%   dropping in a new plugin file.
%
%   T = raman.model.library("AsTable", true) lists the catalogue for display.
%
%   See also raman.model.Component, raman.model.register, raman.model.get

arguments
    opts.Refresh (1,1) logical = false
    opts.AsTable (1,1) logical = false
    opts.Kind    (1,:) string  = ""
end

persistent CACHE
if isempty(CACHE) || opts.Refresh
    CACHE = buildCatalogue();
end

L = copyMap(CACHE);

% Session registrations layer on top of the discovered ones.
S = raman.model.register();
k = keys(S);
for i = 1:numel(k)
    L(k{i}) = S(k{i});
end

if strlength(opts.Kind) > 0
    % Kind may be a list: library(Kind=["peak" "background"]).
    want = string(opts.Kind);
    names = keys(L);
    for i = 1:numel(names)
        if ~ismember(L(names{i}).Kind, want), remove(L, names{i}); end
    end
end

if opts.AsTable
    names = string(keys(L));
    if isempty(names)
        L = table(Size=[0 4], VariableTypes=["string" "string" "double" "string"], ...
            VariableNames=["Name" "Kind" "nParams" "Source"]);
        return
    end
    comps = cellfun(@(n) L(n), cellstr(names));
    L = table(names(:), [comps.Kind]', [comps.nParams]', [comps.Source]', ...
        arrayfun(@(c) strjoin(c.paramNames, ", "), comps)', ...
        [comps.Description]', ...
        VariableNames=["Name" "Kind" "nParams" "Source" "Parameters" "Description"]);
    L = sortrows(L, ["Kind" "Name"]);
end
end

% ---------------------------------------------------------------------------
function M = buildCatalogue()
M = containers.Map(KeyType="char", ValueType="any");
root = fileparts(fileparts(fileparts(mfilename("fullpath"))));   % RamanSuite/

% --- 1. built-ins ---------------------------------------------------------
for c = reshape(raman.model.builtinComponents(), 1, [])
    M(char(c{1}.Name)) = c{1};
end
for c = reshape(raman.model.trendComponents(), 1, [])
    M(char(c{1}.Name)) = c{1};
end

% --- 2. user plugins ------------------------------------------------------
userDir = fullfile(root, "userlib");
if isfolder(userDir)
    if ~contains(string(path), userDir), addpath(userDir); end
    for pre = ["bg_" "peak_" "cont_"]
        addFrom(userDir, pre + "*.m", "", "user");
    end
end

    function addFrom(folder, pat, prefix, src)
        if ~isfolder(folder), return, end
        files = dir(fullfile(folder, pat));
        for f = reshape(files, 1, [])
            [~, fname] = fileparts(f.name);
            try
                c = feval(prefix + string(fname));
            catch ME
                warning("raman:model:pluginFailed", ...
                    "Skipping component file '%s': %s", f.name, ME.message);
                continue
            end
            if ~isa(c, "raman.model.Component")
                warning("raman:model:notAComponent", ...
                    "Skipping '%s': it returned a %s, not a raman.model.Component.", ...
                    f.name, class(c));
                continue
            end
            try
                c.validate();
            catch ME
                warning("raman:model:invalidComponent", ...
                    "Skipping '%s': %s", f.name, ME.message);
                continue
            end
            c.Source = src;
            M(char(c.Name)) = c;
        end
    end
end

function N = copyMap(M)
N = containers.Map(KeyType="char", ValueType="any");
k = keys(M);
for i = 1:numel(k), N(k{i}) = M(k{i}); end
end
