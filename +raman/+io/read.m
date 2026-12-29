function S = read(file, opts)
%READ  Load a spectrum from a file, choosing the reader automatically.
%
%   S = raman.io.read(FILE) picks the highest-priority registered importer that
%   claims FILE's extension and whose content sniff passes, and returns a
%   raman.Spectrum (or a cell array, for a multi-column file).
%
%   S = raman.io.read(FILE, Reader="text") forces one.
%
%   Any other name-value pairs are passed through to the reader, so the text
%   options (XColumn, YColumn, Delimiter, HeaderLines, ...) work here too:
%
%       s = raman.io.read("spec.csv", XColumn=1, YColumn=3);
%
%   See also raman.io.importers, raman.io.readText, raman.io.scanFolder

arguments
    file (1,1) string
    opts.Reader      (1,1) string  = ""
    % Forwarded to the chosen reader. Kept explicit rather than varargin so
    % that a mistyped option is caught here, before it disappears into a
    % reader that would ignore it.
    opts.XColumn     (1,1) double  = 1
    opts.YColumn     (1,:) double  = []
    opts.Delimiter   (1,1) string  = ""
    opts.HeaderLines (1,1) double  = -1
    opts.Sort        (1,1) logical = true
    opts.Name        (1,1) string  = ""
    % A layout already worked out by raman.io.sniffText. Detecting it is by
    % far the most expensive part of reading a small text file, and every
    % file in one folder is an export from one instrument, so SCANFOLDER
    % detects it once and hands the answer to every read.
    opts.Format      struct = struct.empty
end

if ~isfile(file)
    error("raman:io:fileNotFound", "No such file: %s", file);
end

% Format is understood only by the text reader; a binary importer would
% reject it as an unknown option, so it is added only where it applies.
fwd = namedargs2cell(rmfield(opts, ["Reader" "Format"]));
fwdText = fwd;
if ~isempty(opts.Format), fwdText = [fwd {"Format", opts.Format}]; end
L = raman.io.importers();
argsFor = @(r) subsref({fwd, fwdText}, substruct('{}', {1 + (r.Name == "text")}));

if strlength(opts.Reader) > 0
    k = find([L.Name] == opts.Reader, 1);
    if isempty(k)
        error("raman:io:unknownReader", ...
            "No importer named '%s'. Available: %s", ...
            opts.Reader, strjoin([L.Name], ", "));
    end
    a = argsFor(L(k));
    S = L(k).Read(file, a{:});
    return
end

[~, ~, ext] = fileparts(file);
ext = lower(string(ext));

claimants = L(arrayfun(@(r) any(r.Extensions == ext), L));
if isempty(claimants)
    % Unknown extension: try the text reader anyway, since most oddly-named
    % exports are still delimited text.
    claimants = L([L.Name] == "text");
end

lastErr = [];
for r = claimants
    ok = false;
    if r.Name == "text" && (~isempty(opts.Format) || isscalar(claimants))
        % CanRead for the text reader is a full layout detection, done only
        % to answer whether the file is delimited text at all. A caller that
        % supplies a Format has already answered that, so asking again
        % doubles the cost of reading every file in a folder.
        % When it is the only reader that claims the file there is nothing
        % to decide between either: reading it is the test.
        ok = true;
    else
        try, ok = r.CanRead(file); catch, ok = false; end
    end
    if ~ok, continue, end
    try
        a = argsFor(r);
        S = r.Read(file, a{:});
        return
    catch ME
        lastErr = ME;
    end
end

if isempty(lastErr)
    error("raman:io:noReader", ...
        "No registered importer could read %s (extension '%s').\n" + ...
        "Registered: %s\nSee raman.io.importers for how to add one.", ...
        file, ext, strjoin([L.Name], ", "));
else
    rethrow(lastErr);
end
end
