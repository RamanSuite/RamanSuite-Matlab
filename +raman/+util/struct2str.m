function s = struct2str(S)
%STRUCT2STR  Compact one-line rendering of a struct, for provenance logs.
%
%   Used by history tables so a recorded operation reads as
%   "range=[100 800], method=linear" rather than "1x1 struct".

arguments
    S (1,1) struct
end

f = string(fieldnames(S));
if isempty(f), s = ""; return, end

parts = strings(1, numel(f));
for k = 1:numel(f)
    v = S.(f(k));
    parts(k) = f(k) + "=" + valueStr(v);
end
s = strjoin(parts, ", ");
end

function t = valueStr(v)
if isstring(v) || ischar(v)
    t = string(v);
    if numel(t) > 1, t = "[" + strjoin(t, " ") + "]"; end
elseif islogical(v)
    t = string(mat2str(v));
elseif isnumeric(v)
    if isscalar(v)
        t = string(num2str(v, "%.6g"));
    elseif numel(v) <= 6
        t = "[" + strjoin(string(compose("%.6g", double(v(:))')), " ") + "]";
    else
        t = sprintf("<%s double>", strjoin(string(size(v)), "x"));
    end
elseif isa(v, "function_handle")
    t = string(func2str(v));
else
    t = "<" + class(v) + ">";
end
end
