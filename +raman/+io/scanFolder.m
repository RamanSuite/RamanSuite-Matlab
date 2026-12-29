function [S, report] = scanFolder(target, opts)
%SCANFOLDER  Load a folder of spectra into a raman.SpectrumSet.
%
%   S = raman.io.scanFolder(FOLDER) reads every readable file, extracts
%   metadata with raman.io.MetaRules, and returns a set.
%
%   [S, report] = ... also returns a table of every file considered and what
%   happened to it, including the ones that were skipped and why. Look at the
%   report: a folder that silently loads 18 of 19 spectra is the classic way an
%   analysis goes wrong.
%
%   Options:
%       Pattern     glob for the files (default "*.*")
%       Recursive   descend into subfolders (default false)
%       Rules       a raman.io.MetaRules (default MetaRules.default())
%       ReadHeader  also match rules against the file header (default false)
%       SortBy      metadata variable to sort by, e.g. "Temperature"
%       Regrid      put everything on a common abscissa (default false)
%       Name        name for the set
%       Verbose     print progress (default true)
%       plus any option accepted by the reader (XColumn, Delimiter, ...)
%
%   Example
%       [S, rep] = raman.io.scanFolder("Data/out/Bose Corrected", ...
%                      Pattern="*.txt", SortBy="Temperature");
%
%   See also raman.io.read, raman.io.MetaRules, raman.SpectrumSet

arguments
    target
    opts.Pattern    (1,1) string  = "*.*"
    opts.Recursive  (1,1) logical = false
    opts.Rules                    = raman.io.MetaRules.default()
    opts.ReadHeader (1,1) logical = false
    opts.SortBy     (1,1) string  = ""
    opts.Regrid     (1,1) logical = false
    opts.Name       (1,1) string  = ""
    opts.Verbose    (1,1) logical = true
    opts.Reader     (1,1) string  = ""
    opts.XColumn    (1,1) double  = 1
    opts.YColumn    (1,:) double  = []
    opts.Delimiter  (1,1) string  = ""
    opts.HeaderLines (1,1) double = -1
end

files = raman.io.MetaRules.resolveFiles(target, opts.Pattern, opts.Recursive);
% Skip things that are obviously not spectra.
files = files(~endsWith(lower(files), [".png" ".jpg" ".jpeg" ".tif" ".tiff" ".pdf" ...
    ".fig" ".mat" ".m" ".mlx" ".mlapp" ".docx" ".pptx" ".rar" ".zip" ".opju"]));

if isempty(files)
    error("raman:io:noFiles", ...
        "No candidate files in %s matching '%s'.", string(target), opts.Pattern);
end

if strlength(opts.Name) == 0 && (isstring(target) || ischar(target)) && isfolder(target)
    [~, opts.Name] = fileparts(string(target));
end

fwd = {};
if strlength(opts.Reader) > 0,     fwd = [fwd {"Reader", opts.Reader}]; end
if opts.XColumn ~= 1,              fwd = [fwd {"XColumn", opts.XColumn}]; end
if ~isempty(opts.YColumn),         fwd = [fwd {"YColumn", opts.YColumn}]; end
if strlength(opts.Delimiter) > 0,  fwd = [fwd {"Delimiter", opts.Delimiter}]; end
if opts.HeaderLines >= 0,          fwd = [fwd {"HeaderLines", opts.HeaderLines}]; end

n = numel(files);
spectra = {};
status  = strings(n,1);
detail  = strings(n,1);
nPts    = nan(n,1);

% One folder is one instrument's export, so the layout is the same in every
% file. Working it out costs far more than reading the numbers, so it is
% worked out once, from the first file, and handed to every read. A file that
% does not match is read on its own terms below, so a mixed folder still
% loads; it just pays the detection cost for the files that differ.
shared = struct.empty;
if strlength(opts.Reader) == 0 || opts.Reader == "text"
    try
        shared = raman.io.sniffText(files(1), Delimiter=opts.Delimiter);
    catch
        shared = struct.empty;
    end
end
fwdShared = fwd;
if ~isempty(shared), fwdShared = [fwd {"Format", shared}]; end

for k = 1:n
    f = files(k);
    try
        try
            s = raman.io.read(f, fwdShared{:});
        catch
            % This file is not laid out like the first one. Let it say so
            % for itself rather than failing the whole scan.
            s = raman.io.read(f, fwd{:});
        end
        if ~iscell(s), s = {s}; end

        hdr = "";
        if opts.ReadHeader, hdr = raman.io.MetaRules.peekHeader(f); end
        m = opts.Rules.apply(f, hdr);

        for j = 1:numel(s)
            sj = s{j};
            mj = m;
            if numel(s) > 1, mj.Column = j; end
            fn = fieldnames(mj);
            for i = 1:numel(fn), sj = sj.setMeta(string(fn{i}), mj.(fn{i})); end
            spectra{end+1} = sj; %#ok<AGROW>
        end

        status(k) = "ok";
        nPts(k) = s{1}.n;
        if numel(s) > 1
            detail(k) = sprintf("%d spectra", numel(s));
        else
            vars = string(fieldnames(m));
            if isempty(vars), detail(k) = "no metadata matched";
            else, detail(k) = strjoin(vars, ", ");
            end
        end
    catch ME
        status(k) = "skipped";
        detail(k) = string(ME.message);
        detail(k) = strtrim(extractBefore(detail(k) + newline, newline));
    end
    if opts.Verbose && mod(k, 25) == 0
        fprintf("  scanned %d/%d\n", k, n);
    end
end

[~, base, ext] = arrayfun(@(f) fileparts(f), files, UniformOutput=false);
report = table(string(base(:)) + string(ext(:)), status, nPts, detail, ...
    VariableNames=["File" "Status" "Points" "Detail"]);

nOK = sum(status == "ok");
if nOK == 0
    error("raman:io:nothingLoaded", ...
        "None of the %d candidate files could be read.\nFirst problem: %s", ...
        n, detail(1));
end

S = raman.SpectrumSet(spectra, Name=opts.Name);
if opts.Regrid, S = S.regrid(); end
if strlength(opts.SortBy) > 0, S = S.sortBy(opts.SortBy); end
S = S.addHistory("scanFolder", struct('target', string(target), ...
    'pattern', opts.Pattern, 'nFiles', n, 'nLoaded', nOK));

if opts.Verbose
    fprintf("Loaded %d of %d file(s) from %s\n", nOK, n, string(target));
    if nOK < n
        fprintf("  %d skipped; inspect the second output for why.\n", n - nOK);
    end
    if ~S.isShared
        fprintf("  Grids differ between spectra; call regrid() before set-wide maths.\n");
    end
end
end
