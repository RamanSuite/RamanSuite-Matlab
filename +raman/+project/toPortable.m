function v = toPortable(x)
%TOPORTABLE  Any value the app saves, as plain data that JSON can hold exactly.
%
%   v = raman.project.toPortable(X) turns X: a fit Series or Result, a
%   Model, a SpectrumSet, a struct of all of these, a table, a datetime,
%   into structs, strings and numbers that jsonencode writes and RamanSuite 2
%   (Python) reads back into the same objects. Nothing is rounded: numeric
%   arrays are stored as their bytes (base64, little-endian doubles), so NaN,
%   Inf and the last digit survive.
%
%   Tag fields say what a value was:
%     x_nd        numeric or logical array: base64 bytes, dtype, shape, order "F"
%     x_num       a non-finite scalar: "NaN" | "Inf" | "-Inf" | "missing"
%     x_str       string array, with its shape
%     x_cell      cell array, with its shape
%     x_structs   struct array: its elements, field names and shape
%     x_datetime  ISO 8601 text
%     x_table     columns in order, each column encoded
%     x_map       containers.Map: keys and values
%     x_func      function handle, as func2str
%     x_class     an object: its class name, then its stored properties
%     x_text      anything else, as displayed (read-only)
%
%   See also raman.project.exportPortable

if isempty(x) && ~isstruct(x) && ~istable(x) && ~iscell(x) && ~isstring(x) && ~isobject(x)
    v = [];
    return
end

if isa(x, "raman.fit.Model")
    v = struct('x_class', "raman.fit.Model", 'Name', x.Name, ...
        'LockedBounds', raman.project.toPortable(string(x.LockedBounds)));
    T = cell(1, x.nTerms);
    for k = 1:x.nTerms
        t = x.Terms(k);
        T{k} = struct('Label', t.Label, 'Comp', raman.project.toPortable(t.Comp), ...
            'P0', nd(t.P0), 'Lower', nd(t.Lower), 'Upper', nd(t.Upper), ...
            'Fixed', nd(logical(t.Fixed)), 'Tie', raman.project.toPortable(string(t.Tie)));
    end
    v.Terms = T;
    return
end
if isa(x, "raman.model.Component")
    P = x.Params;
    v = struct('x_class', "raman.model.Component", 'Name', x.Name, 'Kind', x.Kind, ...
        'Source', x.Source, 'Description', x.Description, ...
        'Fcn', string(func2str(x.Fcn)), ...
        'ParamNames', raman.project.toPortable(string(P.Name(:)')), ...
        'Default', nd(P.Default(:)'), 'Lower', nd(P.Lower(:)'), 'Upper', nd(P.Upper(:)'), ...
        'Fixed', nd(logical(P.Fixed(:)')), 'Unit', raman.project.toPortable(string(P.Unit(:)')), ...
        'ParamDescription', raman.project.toPortable(string(P.Description(:)')));
    return
end
if isa(x, "raman.fit.Result") || isa(x, "raman.fit.Series") || ...
        isa(x, "raman.Spectrum") || isa(x, "raman.SpectrumSet") || isobject(x) && ...
        ~isa(x, "datetime") && ~isa(x, "duration") && ~isa(x, "containers.Map") && ...
        ~isa(x, "table") && ~isstring(x) && ~isa(x, "categorical")
    if numel(x) ~= 1
        c = cell(size(x));
        for k = 1:numel(x), c{k} = raman.project.toPortable(x(k)); end
        v = struct('x_cell', {c(:)'}, 'shape', size(x));
        return
    end
    v = struct('x_class', string(class(x)));
    props = string(properties(x))';
    mc = metaclass(x);
    for p = props
        mp = findobj(mc.PropertyList, "Name", p);
        if ~isempty(mp) && (mp(1).Dependent || mp(1).Constant), continue, end
        try
            v.(char(p)) = raman.project.toPortable(x.(p));
        catch
        end
    end
    return
end

if isnumeric(x) || islogical(x)
    if isscalar(x) && isreal(x)
        if islogical(x), v = logical(x); return, end
        d = double(x);
        if isfinite(d), v = d; return, end
        if isnan(d), s = "NaN"; elseif d > 0, s = "Inf"; else, s = "-Inf"; end
        v = struct('x_num', s);
            return
    end
    v = nd(x);
    return
end
if ischar(x)
    v = string(x);
    if ~isscalar(v), v = strjoin(v, newline); end
    return
end
if isstring(x)
    if isscalar(x)
        if ismissing(x), v = struct('x_num', "missing"); else, v = x; end
        return
    end
    s = x; s(ismissing(s)) = "";
    v = struct('x_str', {cellstr(s(:)')}, 'shape', size(x));
    return
end
if isa(x, "datetime")
    t = string(x, "yyyy-MM-dd'T'HH:mm:ss.SSS");
    t(isnat(x)) = "";
    if isscalar(t), v = struct('x_datetime', t); else, v = struct('x_datetime', {cellstr(t(:)')}, 'shape', size(x)); end
    return
end
if isa(x, "duration")
    v = raman.project.toPortable(seconds(x));
    return
end
if isa(x, "categorical")
    v = raman.project.toPortable(string(x));
    return
end
if istable(x)
    names = string(x.Properties.VariableNames);
    cols = struct();
    for k = 1:numel(names)
        cols.(matlab.lang.makeValidName(names(k))) = raman.project.toPortable(x.(names(k)));
    end
    v = struct('x_table', true, 'columns', {cellstr(names)}, ...
        'keys', {cellstr(matlab.lang.makeValidName(names))}, 'data', cols, 'height', height(x));
    return
end
if isa(x, "containers.Map")
    k = keys(x);
    vals = cell(1, numel(k));
    for i = 1:numel(k), vals{i} = raman.project.toPortable(x(k{i})); end
    kk = cellfun(@string, k, UniformOutput=false);
    v = struct('x_map', true, 'keys', {cellfun(@char, kk, UniformOutput=false)}, 'values', {vals});
    return
end
if isa(x, "function_handle")
    v = struct('x_func', string(func2str(x)));
    return
end
if iscell(x)
    c = cell(1, numel(x));
    for k = 1:numel(x), c{k} = raman.project.toPortable(x{k}); end
    v = struct('x_cell', {c}, 'shape', size(x));
    return
end
if isstruct(x)
    f = fieldnames(x);
    if isscalar(x)
        v = struct();
        for k = 1:numel(f), v.(f{k}) = raman.project.toPortable(x.(f{k})); end
        return
    end
    c = cell(1, numel(x));
    for i = 1:numel(x)
        s = struct();
        for k = 1:numel(f), s.(f{k}) = raman.project.toPortable(x(i).(f{k})); end
        c{i} = s;
    end
    v = struct('x_structs', {c}, 'fields', {f'}, 'shape', size(x));
    return
end
% anything else: its text, so at least nothing fails
v = struct('x_text', string(evalc("disp(x)")));
end

% =========================================================================
function v = nd(x)
%ND  A numeric or logical array, exactly, as its bytes.
if islogical(x)
    dt = "b1"; b = uint8(x(:));
elseif isa(x, "single")
    dt = "f4"; b = typecast(x(:), "uint8");
elseif isinteger(x)
    dt = "i8"; b = typecast(int64(x(:)), "uint8");
else
    dt = "f8"; b = typecast(double(real(x(:))), "uint8");
end
v = struct('x_nd', string(matlab.net.base64encode(b)), 'dtype', dt, ...
    'shape', size(x), 'order', "F");
end
