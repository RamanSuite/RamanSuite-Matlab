function fmt = sniffText(file, opts)
%SNIFFTEXT  Work out the layout of a delimited text file by inspection.
%
%   fmt = raman.io.sniffText(FILE) returns a struct describing the file:
%
%       Delimiter     "\t" | "," | ";" | " " (whitespace) | "|"
%       HeaderLines   number of leading lines that are not data
%       CommentChar   leading character marking comment lines ("" if none)
%       DecimalComma  true when numbers use ',' as the decimal mark
%       nColumns      columns in the data block
%       ColumnNames   header labels when a usable header row was found
%       nDataLines    data lines counted in the sample
%       Encoding      detected file encoding
%       Confidence    0-1, how consistent the sample was
%
%   The point is that no Raman text export has to be declared in advance.
%   Tab, comma, semicolon and whitespace separated files, European decimal
%   commas, '#' or '%' comment blocks, instrument preambles and header rows
%   are all detected from the content.
%
%   Detection strategy: read a sample of lines, classify each as data or not
%   by trying every candidate delimiter, then choose the delimiter that yields
%   the largest block of trailing lines with a constant, plural column count.
%   Trailing, because instrument preambles sit at the top and the data always
%   runs to the end of the file.
%
%   Options:
%       SampleLines   lines to inspect (default 400)
%       Delimiter     force a delimiter instead of detecting it
%
%   See also raman.io.readText, raman.io.read

arguments
    file (1,1) string
    opts.SampleLines (1,1) double = 400
    opts.Delimiter   (1,1) string = ""
end

if ~isfile(file)
    error("raman:io:fileNotFound", "No such file: %s", file);
end

[lines, encoding] = readSample(file, opts.SampleLines);
if isempty(lines)
    error("raman:io:emptyFile", "File is empty: %s", file);
end

% --- comment character -----------------------------------------------------
% Only count a character as a comment marker if it opens lines that do not
% otherwise parse as data, so a '#' inside a header label does not confuse it.
commentChar = "";
for ch = ["#" "%" "//" "!" "'"]
    n = sum(startsWith(strip(lines), ch));
    if n > 0 && n < numel(lines)
        commentChar = ch;
        break
    end
end

candidates = ["\t" "," ";" "|" " "];
if strlength(opts.Delimiter) > 0
    candidates = opts.Delimiter;
end

best = struct('delim', "\t", 'nCols', 0, 'start', numel(lines)+1, ...
    'count', 0, 'decimalComma', false, 'score', -1);

for d = candidates
    for decComma = [false true]
        r = scoreDelimiter(lines, d, decComma, commentChar);
        if r.score > best.score
            best = r;
            best.delim = d;
            best.decimalComma = decComma;
        end
    end
end

if best.count == 0
    error("raman:io:noDataFound", ...
        "Could not find a numeric data block in %s.\n" + ...
        "Inspected %d lines. The first looks like:\n  %s\n" + ...
        "If this is a binary instrument file, it needs a dedicated reader " + ...
        "(see raman.io.importers).", ...
        file, numel(lines), lines(1));
end

% --- header ----------------------------------------------------------------
headerLines = best.start - 1;
colNames = string.empty(1,0);
if headerLines > 0
    % The last non-empty line above the data block is the likely header row.
    for k = headerLines:-1:1
        cand = strip(lines(k));
        if strlength(cand) == 0, continue, end
        if strlength(commentChar) > 0 && startsWith(cand, commentChar)
            cand = strip(extractAfter(cand, strlength(commentChar)));
        end
        cand = regexprep(cand, "^(columns?|channels?)\s*[:=]\s*", "", "ignorecase");
        parts = splitRow(cand, best.delim);
        if numel(parts) == best.nCols && ~all(isNumericToken(parts, best.decimalComma))
            colNames = strip(parts);
            break
        end
    end
end

fmt = struct( ...
    'Delimiter',    best.delim, ...
    'HeaderLines',  headerLines, ...
    'CommentChar',  commentChar, ...
    'DecimalComma', best.decimalComma, ...
    'nColumns',     best.nCols, ...
    'ColumnNames',  colNames, ...
    'nDataLines',   best.count, ...
    'Encoding',     encoding, ...
    'Confidence',   min(1, best.count / max(1, numel(lines) - headerLines)), ...
    'File',         file);
end

% ===========================================================================
function r = scoreDelimiter(lines, delim, decComma, commentChar)
% Find the longest run of trailing lines with an identical, plural column count.
% One regular expression per delimiter tests every line at once: a line
% counts when it is numbers and nothing else, joined by the delimiter.
% (The same verdict as splitting each line and testing each token, at a
% small fraction of the cost.) Empty and comment lines never match.
n = numel(lines);
if decComma
    num = "[-+]?(?:\d+[.,]?\d*|[.,]\d+)(?:[eE][-+]?\d+)?";
else
    num = "[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?";
end
num = "(?:" + num + "|[-+]?(?i:nan|inf))";
if delim == " "
    pat = "\s*" + num + "(?:\s+" + num + ")*\s*";
else
    pad = "[ \t]*"; if delim == "\t", pad = " *"; end
    pat = "\s*" + num + "(?:" + pad + regexptranslate("escape", compose(delim)) + ...
          pad + num + ")*\s*";
end
ok = matches(lines(:)', regexpPattern(pat));
cols = zeros(1, n);
if delim == " "
    cols(ok) = count(lines(ok)', regexpPattern("\S+"));
else
    cols(ok) = count(lines(ok)', compose(delim)) + 1;
end

% Walk back from the end while the column count stays constant and non-zero.
r = struct('nCols', 0, 'start', n+1, 'count', 0, 'score', -1);
last = find(cols > 0, 1, "last");
if isempty(last), return, end
target = cols(last);
if target < 2 && delim ~= " ", return, end   % a single column tells us nothing

k = last;
while k >= 1 && cols(k) == target
    k = k - 1;
end
start = k + 1;
nRun = last - start + 1;

r.nCols = target;
r.start = start;
r.count = nRun;
% Prefer long blocks; mildly prefer more columns so "1 2 3" is not read as
% one whitespace-joined column. Penalise whitespace so an explicit delimiter
% wins a tie, since "1,2\t3,4" is comma-decimal tab-separated, not 2 columns.
r.score = nRun * 10 + target - 0.5*(delim == " ") - 0.25*decComma;
end

function parts = splitRow(s, delim)
if delim == " "
    parts = strip(split(regexprep(s, "\s+", " ")));
    parts = parts(strlength(parts) > 0);
else
    parts = split(s, compose(delim));
end
parts = reshape(string(parts), 1, []);
end

function tf = isNumericToken(t, decComma)
t = strip(t);
hasComma = contains(t, ",");
if decComma
    t = replace(t, ",", ".");
end
% Accept 1, -1.5, 1e-3, +2.5E+10, NaN, Inf
tf = ~isnan(str2double(t)) | ismember(lower(t), ["nan" "inf" "-inf" "+inf"]);
tf = tf & strlength(t) > 0;
% str2double reads "1000,0" as 10000, treating the comma as a thousands
% separator. Left alone that silently rescales every European-decimal file,
% so a comma is only ever acceptable when we are testing that hypothesis.
if ~decComma
    tf = tf & ~hasComma;
end
end

function [lines, encoding] = readSample(file, nMax)
encoding = "UTF-8";
fid = fopen(file, "r", "n", encoding);
if fid < 0
    error("raman:io:cannotOpen", "Could not open %s.", file);
end
closer = onCleanup(@() fclose(fid));
lines = strings(0,1);
while numel(lines) < nMax
    l = fgetl(fid);
    if ~ischar(l), break, end
    lines(end+1,1) = string(l); %#ok<AGROW>
end
% Strip a UTF-8 BOM and stray carriage returns from CRLF files.
if ~isempty(lines)
    lines(1) = regexprep(lines(1), "^\x{FEFF}", "");
    lines = regexprep(lines, "\r$", "");
end
end
