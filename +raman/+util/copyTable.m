function n = copyTable(varargin)
%COPYTABLE  Put one or more tables on the clipboard, tab-separated.
%
%   raman.util.copyTable(T) copies T with its column names as the first
%   line, ready to paste into Excel, Origin or a text file.
%   raman.util.copyTable(T1, T2, ...) copies several, one after another with
%   a blank line between them: the data, then the fitted parameters, say.
%   Returns the number of data rows copied.
%
%   Numbers keep 8 significant figures; text is copied as it is.
%
%   See also clipboard

lines = strings(0, 1);
n = 0;
for a = 1:nargin
    T = varargin{a};
    if isempty(T) || ~istable(T), continue, end
    if ~isempty(lines), lines(end+1) = ""; end %#ok<AGROW>
    lines(end+1) = strjoin(string(T.Properties.VariableNames), char(9)); %#ok<AGROW>
    cols = cell(1, width(T));
    for j = 1:width(T)
        v = T.(j);
        if isnumeric(v) || islogical(v)
            s = compose("%.8g", double(v(:, 1)));
            s(isnan(double(v(:, 1)))) = "";
        else
            s = string(v(:, 1));
            s(ismissing(s)) = "";
        end
        cols{j} = s;
    end
    body = join([cols{:}], char(9), 2);
    lines = [lines; body(:)]; %#ok<AGROW>
    n = n + height(T);
end
clipboard("copy", char(strjoin(lines, newline)));
end
