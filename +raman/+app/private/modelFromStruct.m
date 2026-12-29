function M = modelFromStruct(s)
%MODELFROMSTRUCT  Rebuild a fit model from what MODELSTRUCT wrote.
%
%   M = modelFromStruct(s) turns the contents of a project's model.json back
%   into a raman.fit.Model: the same terms, in the same order, with the same
%   values, bounds, fixed flags and ties.
%
%   This is the other half of MODELSTRUCT. Writing the model out and never
%   reading it back is why a fitted model used to be gone as soon as the
%   window closed.
%
%   It is deliberately forgiving. A component the library no longer has, a
%   parameter that has since been renamed, a file written by an older version
%      each is skipped, and whatever else was readable still comes back. A
%   model that comes back half-right can be repaired in the window; one that
%   refuses to load at all cannot.
%
%   See also modelStruct, raman.fit.Model, raman.app.ProjectIO

M = raman.fit.Model();
if ~isstruct(s) || isempty(s) || ~isfield(s, "Terms"), return, end

terms = s.Terms;
if iscell(terms), terms = [terms{:}]; end
if ~isstruct(terms) || isempty(terms), return, end

% --- the terms, in the order they were added ------------------------------
for k = 1:numel(terms)
    t = terms(k);
    if ~isfield(t, "Component"), continue, end
    try
        c = raman.model.get(string(t.Component));
    catch
        continue        % that component is not in this library any more
    end
    label = "";
    if isfield(t, "Label"), label = string(t.Label); end
    try
        if strlength(label) > 0
            M = M.add(c, Label=label);
        else
            M = M.add(c);
        end
    catch
        % a component whose parameters no longer match what add expects
    end
end

if M.nTerms == 0 || ~isfield(s, "Parameters"), return, end

% --- the values, bounds and flags -----------------------------------------
P = s.Parameters;
if iscell(P), P = [P{:}]; end
if ~isstruct(P), return, end

known = M.paramNames;
for k = 1:numel(P)
    p = P(k);
    if ~isfield(p, "Name"), continue, end
    name = string(p.Name);
    if ~any(known == name), continue, end   % renamed, or from another model
    args = {};
    if isfield(p, "Value") && isscalar(p.Value) && isfinite(p.Value)
        args = [args, {"Value", double(p.Value)}]; %#ok<AGROW>
    end
    if isfield(p, "Lower") && isscalar(p.Lower)
        args = [args, {"Lower", double(p.Lower)}]; %#ok<AGROW>
    end
    if isfield(p, "Upper") && isscalar(p.Upper)
        args = [args, {"Upper", double(p.Upper)}]; %#ok<AGROW>
    end
    if isfield(p, "Fixed") && isscalar(p.Fixed)
        args = [args, {"Fixed", logical(p.Fixed)}]; %#ok<AGROW>
    end
    if isfield(p, "Tie") && strlength(string(p.Tie)) > 0
        args = [args, {"Tie", string(p.Tie)}]; %#ok<AGROW>
    end
    if isempty(args), continue, end
    try
        M = M.setParam(name, args{:});
    catch
        % a bound that no longer brackets its value, say: keep the term and
        % let the window show what it could restore
    end
end

if isfield(s, "Name"), M.Name = string(s.Name); end
end
