function S = readText(file, opts)
%READTEXT  Read spectra from any delimited text file.
%
%   S = raman.io.readText(FILE) auto-detects the layout (see raman.io.sniffText)
%   and returns a raman.Spectrum, or a cell array of them when the file holds
%   several ordinate columns.
%
%   Column handling, which is where most real files differ:
%
%     2 columns          x, y                          -> one spectrum
%     N columns, N>2     x, y1, y2, ... yN-1           -> N-1 spectra
%                        (set YColumn to take just one)
%     3 columns + XYI    a mapping export of the form  -> use MapColumns to say
%                        posX, posY, shift, intensity     which is which
%
%   Options:
%       XColumn      index of the abscissa (default 1)
%       YColumn      index or vector of ordinate columns (default: all others)
%       Format       a struct from raman.io.sniffText, to skip re-detection
%       Delimiter    force a delimiter
%       HeaderLines  force a header line count
%       Sort         sort ascending in x, averaging duplicates (default true)
%       Name         name for the resulting spectrum
%
%   Descending abscissa (common in raw CCD exports) is handled by Sort.
%
%   See also raman.io.sniffText, raman.io.read, raman.io.scanFolder

arguments
    file (1,1) string
    opts.XColumn     (1,1) double = 1
    opts.YColumn     (1,:) double = []
    opts.Format      struct = struct.empty
    opts.Delimiter   (1,1) string = ""
    opts.HeaderLines (1,1) double = -1
    opts.Sort        (1,1) logical = true
    opts.Name        (1,1) string = ""
end

% Most exports are plain columns of numbers under at most a header line;
% those are read in one pass, which is hundreds of times quicker than the
% full layout detection. Anything else falls through to the detector.
M = [];
if strlength(opts.Delimiter) == 0 && opts.HeaderLines < 0 && ...
        (isempty(opts.Format) || ~opts.Format.DecimalComma)
    [M, fmt] = fastNumeric(file);
end
if isempty(M)
    if isempty(opts.Format)
        fmt = raman.io.sniffText(file, Delimiter=opts.Delimiter);
    else
        fmt = opts.Format;
    end
    if opts.HeaderLines >= 0
        fmt.HeaderLines = opts.HeaderLines;
    end
    M = readNumeric(file, fmt);
end

if isempty(M)
    error("raman:io:noData", "No numeric rows read from %s.", file);
end
if size(M,2) < 2
    error("raman:io:tooFewColumns", ...
        "%s parsed as %d column(s); a spectrum needs at least an x and a y. " + ...
        "Detected delimiter was '%s'; override it with Delimiter= if that is wrong.", ...
        file, size(M,2), fmt.Delimiter);
end

xc = opts.XColumn;
if xc < 1 || xc > size(M,2)
    error("raman:io:badColumn", ...
        "XColumn %d is out of range; the file has %d columns.", xc, size(M,2));
end
yc = opts.YColumn;
if isempty(yc)
    yc = setdiff(1:size(M,2), xc);
end
bad = yc < 1 | yc > size(M,2);
if any(bad)
    error("raman:io:badColumn", ...
        "YColumn %s is out of range; the file has %d columns.", ...
        mat2str(yc(bad)), size(M,2));
end

[~, base] = fileparts(file);
baseName = opts.Name;
if strlength(baseName) == 0, baseName = string(base); end

x = M(:, xc);
out = cell(1, numel(yc));
for k = 1:numel(yc)
    nm = baseName;
    if numel(yc) > 1
        if ~isempty(fmt.ColumnNames) && yc(k) <= numel(fmt.ColumnNames)
            nm = baseName + " / " + fmt.ColumnNames(yc(k));
        else
            nm = baseName + sprintf(" / col%d", yc(k));
        end
    end
    s = raman.Spectrum(x, M(:, yc(k)), Name=nm, Source=file);
    if ~isempty(fmt.ColumnNames) && xc <= numel(fmt.ColumnNames)
        u = unitFromLabel(fmt.ColumnNames(xc));
        if strlength(u) > 0, s.xUnit = u; end
    end
    if opts.Sort, s = s.sortx(); end
    s = s.addHistory("readText", struct( ...
        'file', file, 'delimiter', fmt.Delimiter, 'headerLines', fmt.HeaderLines, ...
        'decimalComma', fmt.DecimalComma, 'xColumn', xc, 'yColumn', yc(k)));
    out{k} = s;
end

if isscalar(out), S = out{1}; else, S = out; end
end

% ===========================================================================
function [M, fmt] = fastNumeric(file)
% The quick read: whitespace- or tab-separated numbers, a dot as the decimal
% mark, and at most a few header lines of text. Returns M = [] whenever the
% file is anything else, so the caller can run the full detection instead.
M = []; fmt = struct.empty;
txt = fileread(file);
% A byte-order mark (Notepad's "UTF-8 with BOM") would make the first data
% row look like a header line, and that point would be lost.
if ~isempty(txt) && txt(1) == char(65279), txt = txt(2:end); end
if isempty(txt) || any(txt == ',') || any(txt == ';') || any(txt == '|')
    return
end
% Header: leading lines that do not start with a number (at most five).
nl = [0, find(txt == newline), numel(txt) + 1];
hdr = 0; names = string.empty(1,0);
while hdr < min(5, numel(nl) - 1)
    line = strtrim(txt(nl(hdr+1)+1 : nl(hdr+2)-1));
    if ~isempty(line) && ~isempty(regexp(line, "^[-+]?(\d|\.\d)", "once")), break, end
    if any(line == sprintf('\t'))
        names = strtrim(string(strsplit(line, '\t')));
    elseif ~isempty(line)
        names = string(strsplit(line));
    end
    hdr = hdr + 1;
end
if hdr == min(5, numel(nl) - 1), return, end
body = txt(nl(hdr+1)+1 : end);
first = strtrim(body(1 : find([body newline] == newline, 1) - 1));
nCols = numel(sscanf(first, "%f"));
if nCols < 2, return, end
[v, ~, ~, nextIdx] = sscanf(body, "%f");
% Stopped early (text in the data) or ragged rows: not this simple layout.
if nextIdx <= numel(body) && ~isempty(strtrim(body(nextIdx:end))), return, end
if mod(numel(v), nCols) ~= 0, return, end
M = reshape(v, nCols, []).';
M = M(all(isfinite(M(:,1)), 2), :);
delim = " "; if any(first == sprintf('\t')), delim = "\t"; end
if numel(names) ~= nCols, names = string.empty(1,0); end
fmt = struct('Delimiter', delim, 'HeaderLines', hdr, 'CommentChar', "", ...
    'DecimalComma', false, 'nColumns', nCols, 'ColumnNames', names, ...
    'nDataLines', size(M,1), 'Encoding', "", 'Confidence', 1, 'File', string(file));
end

function M = readNumeric(file, fmt)
% Read the data block. readmatrix handles the common cases quickly; the manual
% path covers decimal commas and files whose header count readmatrix disputes.
if fmt.DecimalComma
    M = readNumericManual(file, fmt);
    return
end
% SNIFFTEXT has already established the delimiter, the header count and the
% comment character, so detectImportOptions would be paying to derive what we
% already know, and on a folder of small files that detection costs several
% times as much as reading the numbers. Hand readmatrix the layout directly.
try
    % Only the three cheap arguments. ExtraColumnsRule, EmptyLineRule and
    % OutputType look harmless but each one makes readmatrix build a full
    % import-options object, which costs about nine times as much as the
    % read itself. What they were for is done below anyway: the column
    % truncation and the finite-row filter that follow.
    args = {"FileType", "text", ...
            "Delimiter", delimForOptions(fmt.Delimiter), ...
            "NumHeaderLines", fmt.HeaderLines};
    if strlength(fmt.CommentChar) > 0
        args = [args, {"CommentStyle", char(fmt.CommentChar)}];
    end
    M = readmatrix(file, args{:});
catch
    M = readNumericManual(file, fmt);
end

if isempty(M) || size(M,2) < fmt.nColumns
    M = readNumericManual(file, fmt);
end
M = M(:, 1:min(size(M,2), max(fmt.nColumns, 2)));
M = M(all(isfinite(M(:,1)), 2), :);
end

function M = readNumericManual(file, fmt)
txt = string(fileread(file));
txt = regexprep(txt, "\r\n?", newline);
lines = split(txt, newline);
lines = reshape(lines, [], 1);
if fmt.HeaderLines > 0 && numel(lines) > fmt.HeaderLines
    lines = lines(fmt.HeaderLines+1:end);
end
lines = strip(lines);
lines = lines(strlength(lines) > 0);
if strlength(fmt.CommentChar) > 0
    lines = lines(~startsWith(lines, fmt.CommentChar));
end
if fmt.DecimalComma
    % Only the decimal marks, not the delimiter itself.
    if fmt.Delimiter == ","
        error("raman:io:ambiguousComma", ...
            "%s appears to use a comma as both delimiter and decimal mark; " + ...
            "pass Delimiter= explicitly.", file);
    end
    lines = replace(lines, ",", ".");
end

n = numel(lines);
M = nan(n, fmt.nColumns);
for k = 1:n
    if fmt.Delimiter == " "
        p = strip(split(regexprep(lines(k), "\s+", " ")));
    else
        p = split(lines(k), compose(fmt.Delimiter));
    end
    p = reshape(string(p), 1, []);
    p = p(strlength(strip(p)) > 0);
    m = min(numel(p), fmt.nColumns);
    M(k, 1:m) = str2double(p(1:m));
end
M = M(all(isfinite(M(:,1)), 2), :);
end

function d = delimForOptions(d)
d = compose(d);
if d == " ", d = {' '}; else, d = {char(d)}; end
end

function u = unitFromLabel(label)
% Pull a unit out of a header like "RamanShift(cm^-1)" or "Shift / cm-1".
u = "";
tok = regexp(label, "\(([^)]+)\)", "tokens", "once");
if ~isempty(tok)
    u = string(tok{1});
    return
end
tok = regexp(label, "/\s*(\S+)\s*$", "tokens", "once");
if ~isempty(tok), u = string(tok{1}); end
end
