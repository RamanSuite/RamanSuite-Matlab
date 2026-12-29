function root = ramanSuiteOnPath(root)
%RAMANSUITEONPATH  Make ROOT the one and only RamanSuite on the MATLAB path.
%
%   ramanSuiteOnPath(root)
%
%   The source folder and the installed app are two copies of the same code.
%   With both on the path, MATLAB takes RamanApp from one and +raman from
%   whichever it meets first, so a fix made in one copy silently runs against
%   the other. This puts ROOT (and its userlib) first and takes every other
%   folder holding a RamanApp.m, and everything beneath it, off the path.
%
%   Called by RamanSuite and startup; nothing else needs it.
%
%   See also RamanSuite, startup

if nargin < 1, root = fileparts(mfilename("fullpath")); end
root = char(root);
norm = @(p) lower(strip(strrep(char(p), "/", "\"), "right", "\"));
if ~ispc, norm = @(p) strip(char(p), "right", "/"); end

entries = strsplit(path, pathsep);
others = {};
for k = 1:numel(entries)
    e = entries{k};
    if isfile(fullfile(e, "RamanApp.m")) && ~strcmp(norm(e), norm(root))
        others{end+1} = e; %#ok<AGROW>
    end
end
if ~isempty(others)
    drop = false(size(entries));
    for o = others
        base = norm(o{1});
        for k = 1:numel(entries)
            ek = norm(entries{k});
            drop(k) = drop(k) || strcmp(ek, base) || ...
                startsWith(ek, [base filesep]);
        end
    end
    rmpath(entries{drop});
    fprintf("RamanSuite: using %s\n  (took the other copy off the path: %s)\n", ...
        root, strjoin(others, ", "));
end

% Prepend, so this copy wins even over anything added after it was.
lib = fullfile(root, "userlib");
if isfolder(lib), addpath(lib); end
addpath(root);
end
