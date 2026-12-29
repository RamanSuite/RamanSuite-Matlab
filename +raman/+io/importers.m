function L = importers(opts)
%IMPORTERS  The catalogue of file readers the app can use.
%
%   Each importer is a struct with fields:
%
%       Name         short identifier, e.g. "text"
%       Extensions   file extensions it claims, e.g. [".txt" ".csv"]
%       Priority     higher wins when several claim a file (text is lowest)
%       CanRead      @(file) -> logical, a content sniff
%       Read         @(file, nvpairs) -> raman.Spectrum | cell of them
%       Description  one line, shown in the UI
%
%   ADDING A READER FOR YOUR OWN INSTRUMENT
%   ---------------------------------------
%   Drop a file named reader_*.m into RamanSuite/userlib that returns such a
%   struct. It is discovered automatically and, with a Priority above 0, takes
%   precedence over the generic text reader for the extensions it claims:
%
%       % userlib/reader_myRig.m
%       function r = reader_myRig()
%           r = struct( ...
%               Name        = "myRig", ...
%               Extensions  = ".dat", ...
%               Priority    = 10, ...
%               CanRead     = @(f) startsWith(string(fileread(f)), "MYRIG"), ...
%               Read        = @readMyRig, ...
%               Description = "My spectrometer's native export");
%       end
%       function s = readMyRig(file, varargin)
%           ...
%           s = raman.Spectrum(x, y, Source=file);
%       end
%
%   raman.io.importers(Refresh=true) rescans after you add one.
%
%   See also raman.io.read, raman.io.readText

arguments
    opts.Refresh (1,1) logical = false
    opts.AsTable (1,1) logical = false
end

persistent CACHE
if isempty(CACHE) || opts.Refresh
    CACHE = build();
end
L = CACHE;

if opts.AsTable
    L = struct2table(L, AsArray=true);
    L.CanRead = []; L.Read = [];
    L.Extensions = arrayfun(@(r) strjoin(r.Extensions, " "), CACHE)';
    L = sortrows(L, "Priority", "descend");
end
end

% ===========================================================================
function L = build()
L = struct('Name', {}, 'Extensions', {}, 'Priority', {}, ...
    'CanRead', {}, 'Read', {}, 'Description', {});

% --- generic text: the fallback, claims nothing strongly ------------------
L(end+1) = struct( ...
    'Name', "text", ...
    'Extensions', [".txt" ".csv" ".dat" ".asc" ".prn" ".tsv" ".xy" ".spa"], ...
    'Priority', 0, ...
    'CanRead', @canReadText, ...
    'Read', @(f, varargin) raman.io.readText(f, varargin{:}), ...
    'Description', "Any delimited text; layout auto-detected");

% --- vendor binaries: registered but not yet implemented ------------------
% They are listed so the app can say something useful instead of failing with
% a parse error, and so the plugin point is visible.
L(end+1) = stub("labspec6", ".l6s", ...
    "HORIBA LabSpec6 native", ...
    "Export to .txt from LabSpec6 (File > Save As > Text) and load that.");
L(end+1) = stub("renishaw", ".wdf", ...
    "Renishaw WiRE", ...
    "Export to .txt from WiRE, or use a .wdf reader from File Exchange.");
L(end+1) = stub("witec", [".wip" ".wid"], ...
    "WITec Project", ...
    "Export to ASCII from WITec Project.");
L(end+1) = stub("bruker", [".opus" ".0"], ...
    "Bruker OPUS", ...
    "Export to .dpt or .csv from OPUS.");
L(end+1) = stub("spc", ".spc", ...
    "Thermo Galactic SPC", ...
    "Convert to text, or use an SPC reader from File Exchange.");
L(end+1) = stub("jcamp", [".jdx" ".dx"], ...
    "JCAMP-DX", ...
    "Convert to text.");
L(end+1) = stub("spe", ".spe", ...
    "Princeton Instruments WinSpec/LightField", ...
    "Export to text from LightField.");

% --- user plugins ---------------------------------------------------------
root = fileparts(fileparts(fileparts(mfilename("fullpath"))));
userDir = fullfile(root, "userlib");
if isfolder(userDir)
    if ~contains(string(path), userDir), addpath(userDir); end
    files = dir(fullfile(userDir, "reader_*.m"));
    for f = reshape(files, 1, [])
        [~, fname] = fileparts(f.name);
        try
            r = feval(fname);
            r = normaliseReader(r, f.name);
            L(end+1) = r; %#ok<AGROW>
        catch ME
            warning("raman:io:readerPluginFailed", ...
                "Skipping reader plugin '%s': %s", f.name, ME.message);
        end
    end
end

[~, k] = sort([L.Priority], "descend");
L = L(k);
end

function r = stub(name, ext, desc, hint)
r = struct( ...
    'Name', string(name), ...
    'Extensions', string(ext), ...
    'Priority', 5, ...
    'CanRead', @(f) true, ...
    'Read', @(f, varargin) notImplemented(name, desc, hint, f), ...
    'Description', string(desc) + " (not yet implemented)");
end

function varargout = notImplemented(name, desc, hint, file)
error("raman:io:formatNotImplemented", ...
    "%s is a %s file. That reader is registered but not implemented yet.\n" + ...
    "Workaround: %s\n" + ...
    "You can also supply your own reader; see the help for raman.io.importers.", ...
    file, desc, hint);
end

function tf = canReadText(file)
try
    raman.io.sniffText(file, SampleLines=60);
    tf = true;
catch
    tf = false;
end
end

function r = normaliseReader(r, fname)
need = ["Name" "Extensions" "Read"];
miss = setdiff(need, string(fieldnames(r))');
if ~isempty(miss)
    error("reader struct is missing field(s) %s", strjoin(miss, ", "));
end
if ~isfield(r, "Priority"),    r.Priority = 10; end
if ~isfield(r, "CanRead"),     r.CanRead = @(f) true; end
if ~isfield(r, "Description"), r.Description = "user reader (" + fname + ")"; end
r.Name = string(r.Name);
r.Extensions = lower(string(r.Extensions));
r.Description = string(r.Description);
r = orderfields(r, ["Name" "Extensions" "Priority" "CanRead" "Read" "Description"]);
end
