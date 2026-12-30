function doc = draft(app, folder, opts)
%DRAFT  A first draft of the report, written from the analysis.
%
%   doc = raman.report.draft(APP, FOLDER) reads what the RamanSuite window
%   holds: the spectra, the corrections applied, the line-shape model, the
%   fits, the peak parameters and the physics fit, and writes a paper:
%   abstract, experimental details, results with figures, tables and
%   equations, and references. What only you know (the sample, the
%   instrument, the interpretation) is left as [[highlighted gaps]].
%
%   The figures are drawn into FOLDER/figures by raman.figures.studio.
%
%   Options
%     Include  any of "spectra" "fit" "peaks" "physics" "figures" "tables"
%     Style    "article" | "magazine" | "thesis"
%     Title, Authors, Affiliation   for the title block
%
%   See also raman.report.Document, raman.app.ReportStage

arguments
    app
    folder (1,1) string
    opts.Include (1,:) string = ["spectra" "fit" "peaks" "physics" "figures" "tables"]
    opts.Style (1,1) string = "article"
    opts.Title (1,1) string = ""
    opts.Authors (1,1) string = ""
    opts.Affiliation (1,1) string = ""
end
figDir = fullfile(folder, "figures");
if ~isfolder(figDir), mkdir(figDir); end
inc = @(w) any(opts.Include == w);
doc = raman.report.Document(Style=opts.Style);
doc.Authors = opts.Authors; doc.Affiliation = opts.Affiliation;
style = figStyle(opts.Style);

% ---- what there is ---------------------------------------------------------
S = app.Working; if isempty(S) || S.nSpectra == 0, S = app.Raw; end
haveS = ~isempty(S) && S.nSpectra > 0;
var = ""; unit = ""; vals = [];
if haveS
    for v = ["Temperature" "Field" "EField" "Pressure" "Doping"]
        if ismember(v, S.vars) && any(isfinite(S.meta.(v)))
            var = v; vals = S.meta.(v); break
        end
    end
    if strlength(var) > 0
        d = raman.util.Variables.find(var, app.CustomVars);
        if ~isempty(d), unit = string(d.Unit); end
    end
end
varWord = lower(raman.util.Variables.label(var, app.CustomVars));
varWord = strtrim(regexprep(varWord, "\s*\(.*\)$", ""));
F = app.FinalFits; if isempty(F), F = app.Fits; end
R0 = baseFit(app, F, S, var);
K = app.Tracks;
haveK = ~isempty(K) && ~isempty(K.Data) && height(K.Data) > 0;
P = app.Physics;

cond = conditionsOf(app);
name = "the sample";
if ~isempty(app.Project), name = string(app.Project.Name); end
if strlength(cond.Sample) > 0, name = cond.Sample; end
doc.Title = opts.Title;
if strlength(doc.Title) == 0
    doc.Title = "Raman spectroscopy of " + name;
    if strlength(var) > 0, doc.Title = doc.Title + " as a function of " + varWord; end
end
doc.Keywords = "Raman spectroscopy; phonons";
if ~isempty(P), doc.Keywords = doc.Keywords + "; anharmonicity"; end

% ---- abstract ---------------------------------------------------------------
sampleWord = "[[the sample]]";
if strlength(cond.Sample) > 0, sampleWord = cond.Sample; end
ab = "Raman spectra of " + sampleWord + " were measured";
if haveS && ~isempty(vals) && any(isfinite(vals))
    ab = ab + sprintf(" at %d %ss between %s and %s %s", S.nSpectra, varWord, ...
        num(min(vals)), num(max(vals)), unit);
end
ab = ab + ".";
if haveK
    ab = ab + " " + peakSummary(app, K, true);
end
if ~isempty(P)
    nums = physicsNumbers(P);
    who = "the mode";
    if isstruct(app.PhysicsSource) && isfield(app.PhysicsSource, "term")
        who = app.peakName(string(app.PhysicsSource.term));
    end
    ab = ab + " The temperature dependence of " + texName(who) + " follows anharmonic phonon decay" + ...
        ifs(strlength(nums) > 0, ", with " + nums, "") + ".";
end
ab = ab + " [[State the main conclusion in one sentence.]]";
doc.Abstract = ab;

% ---- 1 Introduction ---------------------------------------------------------
doc = doc.add("heading", Text="Introduction");
doc = doc.add("text", Text="[[Introduce the material: its structure, what is known about " + ...
    "it, and the question this Raman study answers.]]");

% ---- 2 Experimental ---------------------------------------------------------
doc = doc.add("heading", Text="Experimental details");
t = experimentalText(cond);
if haveS
    [lo, hi] = span(S);
    t = t + sprintf(" The spectra cover %s to %s cm⁻¹", num(lo), num(hi));
    if ~isempty(vals) && any(isfinite(vals))
        t = t + sprintf(" and were taken at %d %ss from %s to %s %s", S.nSpectra, varWord, ...
            num(min(vals)), num(max(vals)), unit);
    end
    t = t + ".";
    steps = corrections(S);
    if ~isempty(steps)
        t = t + string(newline) + newline + "Before fitting, " + listWords(steps) + ".";
    end
end
t = t + " The analysis was made with RamanSuite " + app.Version + ".";
doc = doc.add("text", Text=t);

% ---- 3 Results --------------------------------------------------------------
doc = doc.add("heading", Text="Results and discussion");
nf = 0;
if haveS && inc("spectra")
    doc = doc.add("heading", Text="Raman spectra", Level=2);
    nf = nf + 1;
    f = drawFig(spectraSpec(app, S, var, unit, style), fullfile(figDir, "spectra.png"), [8.6 9.5]);
    doc = doc.add("text", Text=sprintf("Figure %d shows the spectra", nf) + ...
        ifs(strlength(var) > 0, ", offset for clarity and labelled by " + varWord, "") + ...
        ". [[Point out the modes, their symmetries, and what changes across the series.]]");
    doc = doc.add("figure", File="figures/" + f, Width=1, Caption= ...
        "Raman spectra" + ifs(strlength(var) > 0, " at the " + varWord + "s indicated", "") + ...
        ", offset vertically.");
end

if ~isempty(R0) && inc("fit")
    doc = doc.add("heading", Text="Line-shape analysis", Level=2);
    [words, eqs] = modelWords(R0.Model);
    t = "Each spectrum was fitted with " + words + " by weighted least squares.";
    if ~isempty(F)
        r2 = arrayfun(@(k) gofR2(F, k), 1:F.nSpectra);
        r2 = r2(isfinite(r2));
        if ~isempty(r2), t = t + sprintf(" Every fit reaches $R^2 \\geq %.4f$.", min(r2)); end
    end
    doc = doc.add("text", Text=t);
    for e = eqs, doc = doc.add("equation", Text=e); end
    nf = nf + 1;
    sp = struct('kind', "fit", 'layout', "fit", 'data', R0, 'style', style, ...
        'termNames', app.peakName(R0.Model.labels));
    sp.labels = struct('XLabel', "Raman shift (cm^{-1})", 'YLabel', "Intensity (arb. units)", ...
        'Legend', "off", 'Interpreter', "tex");
    f = drawFig(sp, fullfile(figDir, "fit.png"), [8.6 8]);
    doc = doc.add("figure", File="figures/" + f, Width=1, Caption= ...
        "Fit of the spectrum " + texName(R0.Name) + ": data (points), fit (line) and " + ...
        "components (dashed), with the residual underneath.");
    if inc("tables")
        T = peakRows(app, R0);
        if ~isempty(T)
            doc = doc.add("table", Table=T, Span=size(T, 2) > 3, Caption="Line-shape parameters of " + ...
                texName(R0.Name) + ". Numbers in brackets are the standard errors " + ...
                "in the last digits.");
        end
    end
end

if haveK && inc("peaks") && strlength(K.Var) > 0
    doc = doc.add("heading", Text="Temperature dependence of the phonons", Level=2);
    if K.Var ~= "Temperature"
        doc.Blocks(end).Text = "Dependence of the phonons on " + varWord;
    end
    t = peakSummary(app, K, false);
    nf1 = nf + 1; nf = nf + 2;
    doc = doc.add("text", Text=sprintf("Figures %d and %d follow the centre and the " + ...
        "width of each mode. ", nf1, nf1 + 1) + t + ...
        " [[Interpret: anharmonic decay, spin--phonon coupling, a structural change?]]");
    for q = ["Centre" "FWHM"]
        sp = peakSpec(app, K, q, style);
        f = drawFig(sp, fullfile(figDir, "peaks_" + lower(q) + ".png"), ...
            [17.8 5.5]);
        what = "Raman shift"; if q == "FWHM", what = "Linewidth (FWHM)"; end
        doc = doc.add("figure", File="figures/" + f, Width=1, Span=true, Caption= ...
            what + " of each mode against " + varWord + ". Error bars are " + ...
            "the standard errors of the fits.");
    end
end

if ~isempty(P) && inc("physics")
    doc = doc.add("heading", Text="Anharmonic phonon decay", Level=2);
    model = "klemens";
    if isstruct(app.PhysicsSource) && isfield(app.PhysicsSource, "model")
        model = string(app.PhysicsSource.model);
    end
    q = "";
    if isstruct(app.PhysicsSource) && isfield(app.PhysicsSource, "quantity")
        q = string(app.PhysicsSource.quantity);
    end
    width = q == "FWHM";
    doc = doc.add("text", Text="In the Klemens model [1] an optical phonon decays into two " + ...
        "acoustic phonons of opposite momenta" + ifs(model ~= "klemens", ...
        ", and in the extension of Balkanski et al. [2] also into three", "") + ". " + ...
        ifs(width, "Its width then grows as", "Its frequency then follows"));
    for e = klemensEq(model, width), doc = doc.add("equation", Text=e); end
    doc = doc.add("text", Text="with $n(\omega) = 1/(e^{\hbar\omega/k_BT} - 1)$ the " + ...
        "Bose--Einstein occupation. The fit gives " + physicsNumbers(P) + ", with $R^2 = " + ...
        sprintf("%.4f", P.GOF.R2) + "$.");
    ax = [];
    try ax = app.Ax.physics; catch, end
    if ~isempty(ax) && isgraphics(ax) && ~isempty(findobj(ax, Type="line"))
        nf = nf + 1;
        sp = struct('kind', "copy", 'layout', "copy", 'data', ax, 'style', style);
        sp.labels = struct('XLabel', texUnits(ax.XLabel.String), ...
            'YLabel', texUnits(ax.YLabel.String), 'Legend', "best");
        f = drawFig(sp, fullfile(figDir, "physics.png"), [8.6 7]);
        doc = doc.add("figure", File="figures/" + f, Width=1, Caption= ...
            ifs(width, "Linewidth", "Raman shift") + " of " + ...
            texName(app.peakName(string(app.PhysicsSource.term))) + ...
            " against temperature, with the fit of the anharmonic model (line).");
    end
    if inc("tables")
        doc = doc.add("table", Table=physicsRows(P), Caption= ...
            "Parameters of the anharmonic fit, with standard errors.");
    end
end

% ---- figures exported by hand ------------------------------------------------
if inc("figures") && ~isempty(app.Project)
    % The figures saved in the Figures stage, oldest first, each with the
    % caption saved beside it.
    root = string(app.Project.folder("figures", Create=false));
    T = raman.figures.saved(root);
    if height(T) > 0
        T = flipud(T);
        doc = doc.add("heading", Text="Further figures", Level=2);
        for k = 1:height(T)
            [~, n, e] = fileparts(T.Image(k));
            dst = regexprep(n, "[^\w-]", "_") + lower(e);
            copyfile(T.Image(k), fullfile(figDir, dst), "f");
            cap = T.Caption(k);
            if strlength(cap) == 0, cap = "[[Caption for " + T.Name(k) + ".]]"; end
            doc = doc.add("figure", File="figures/" + dst, Width=1, Caption=cap, ...
                Source=extractAfter(T.Image(k), strlength(string(app.Project.Root)) + 1));
        end
    end
end

% ---- 4 Conclusions and references ------------------------------------------
doc = doc.add("heading", Text="Conclusions");
doc = doc.add("text", Text="[[Summarise what was found and what it means.]]");
refs = "P. G. Klemens, Anharmonic decay of optical phonons, Phys. Rev. 148, 845 (1966).";
refs = refs + newline + "M. Balkanski, R. F. Wallis and E. Haro, Anharmonic effects in " + ...
    "light scattering due to optical phonons in silicon, Phys. Rev. B 28, 1928 (1983).";
doc = doc.add("references", Text=refs);
end

% =========================================================================
%  The figures
% =========================================================================
function s = figStyle(style)
s = struct('Font', "Arial", 'FontSize', 9, 'LineWidth', 1, 'AxesWidth', 0.8, ...
    'TickDir', "in", 'MinorTicks', true, 'Box', true, 'MarkerSize', 4);
if style ~= "magazine", s.Font = "Times New Roman"; end
end

function f = drawFig(spec, file, sizeCm)
fig = figure(Visible="off", Color="w", Units="centimeters", Position=[2 2 sizeCm]);
raman.app.ui.Theme.claim(fig, "light");
c = onCleanup(@() close(fig));
raman.figures.studio(spec, fig);
exportgraphics(fig, file, Resolution=300, BackgroundColor="white");
[~, n, e] = fileparts(file); f = n + e;
end

function sp = spectraSpec(app, S, var, unit, style)
n = S.nSpectra;
k = unique(round(linspace(1, n, min(n, 12))));
T = struct('x', {}, 'y', {}, 'name', {}, 'value', {});
for i = k
    s = S.get(i);
    v = NaN; nm = string(s.name);
    if strlength(var) > 0, v = S.meta.(var)(i); nm = strtrim(sprintf("%g %s", v, unit)); end
    T(end+1) = struct('x', s.x(:), 'y', s.y(:), 'name', nm, 'value', v); %#ok<AGROW>
end
if strlength(var) > 0, [~, o] = sort([T.value]); T = T(o); end
sp = struct('kind', "spectra", 'layout', "stack", 'data', T, 'style', style);
sp.style.ColorMode = "colormap"; sp.style.Colormap = "turbo";
sp.labels = struct('XLabel', "Raman shift (cm^{-1})", 'YLabel', "Intensity (arb. units)", ...
    'Colorbar', false, 'StackLabels', true, 'Interpreter', "tex");
end

function sp = peakSpec(app, K, q, style)
P = struct('x', {}, 'y', {}, 'e', {}, 'name', {});
for t = reshape(string(K.terms), 1, [])
    r = K.Data.Term == t & ~K.Excluded;
    x = double(K.Data.(K.Var)(r)); y = double(K.Data.(q)(r));
    e = nan(size(y));
    if ismember(q + "_err", string(K.Data.Properties.VariableNames)), e = K.Data.(q + "_err")(r); end
    ok = isfinite(x) & isfinite(y);
    [x, o] = sort(x(ok)); y = y(ok); e = e(ok);
    P(end+1) = struct('x', x, 'y', y(o), 'e', e(o), 'name', app.peakName(t)); %#ok<AGROW>
end
sp = struct('kind', "peaks", 'layout', "subplots", 'data', P, 'style', style);
sp.style.Marker = "o"; sp.style.ColorMode = "order";
yl = "Raman shift (cm^{-1})"; if q == "FWHM", yl = "FWHM (cm^{-1})"; end
sp.labels = struct('XLabel', raman.util.Variables.label(K.Var, app.CustomVars), ...
    'YLabel', yl, 'Cols', min(numel(P), 4), 'Interpreter', "tex");
end

% =========================================================================
%  The words
% =========================================================================
function R = baseFit(app, F, S, var)
%BASEFIT  The fit at the lowest value of the series variable.
R = [];
if ~isempty(F)
    ok = find(F.OK);
    if ~isempty(ok)
        k = ok(1);
        if strlength(var) > 0 && ~isempty(S) && numel(S.meta.(var)) >= max(ok)
            [~, i] = min(S.meta.(var)(ok)); k = ok(i);
        end
        R = F.get(k);
    end
end
if isempty(R), R = app.FitResult; end
end

function r = gofR2(F, k)
r = NaN;
if ~F.OK(k), return, end
try r = F.get(k).GOF.R2; catch, end
end

function [words, eqs] = modelWords(M)
%MODELWORDS  "two Lorentzian peaks on a constant background", and the
%   equation of each line shape used.
names = strings(1, M.nTerms); kinds = names;
for k = 1:M.nTerms
    names(k) = lower(string(M.Terms(k).Comp.Name));
    kinds(k) = string(M.Terms(k).Comp.Kind);
end
pk = names(kinds == "peak"); bg = names(kinds ~= "peak");
parts = strings(0,1);
for u = unique(pk, "stable")
    n = nnz(pk == u);
    parts(end+1) = countWord(n) + " " + shapeName(u) + ifs(n > 1, " peaks", " peak"); %#ok<AGROW>
end
words = listWords(parts);
if ~isempty(bg)
    words = words + " on a " + listWords(arrayfun(@shapeName, unique(bg, "stable"))) + " background";
end
eqs = strings(1, 0);
for u = unique(pk, "stable")
    e = shapeEq(u);
    if strlength(e) > 0, eqs(end+1) = e; end %#ok<AGROW>
end
end

function s = shapeName(n)
switch n
    case "lorentzian", s = "Lorentzian";
    case "gaussian", s = "Gaussian";
    case {"pseudovoigt", "pvoigt"}, s = "pseudo-Voigt";
    case "voigt", s = "Voigt";
    case "fano", s = "Fano";
    case "constant", s = "constant";
    case "linear", s = "linear";
    otherwise, s = n;
end
end

function e = shapeEq(n)
switch n
    case "lorentzian"
        e = "I_L(\omega) = \frac{H}{1 + 4(\omega - \omega_0)^2/\Gamma^2}";
    case "gaussian"
        e = "I_G(\omega) = H \exp\!\left[-4\ln 2\,\frac{(\omega - \omega_0)^2}{\Gamma^2}\right]";
    case {"pseudovoigt", "pvoigt"}
        e = "I(\omega) = \eta\, I_L(\omega) + (1 - \eta)\, I_G(\omega)";
    case "fano"
        e = "I_F(\omega) = A\,\frac{(q + \varepsilon)^2}{1 + \varepsilon^2}, \quad " + ...
            "\varepsilon = \frac{2(\omega - \omega_0)}{\Gamma}";
    case "voigt"
        e = "I_V(\omega) = A \int G(\omega')\, L(\omega - \omega_0 - \omega')\, d\omega'";
    otherwise, e = "";
end
end

function e = klemensEq(model, width)
q = "\omega(T) = \omega_0"; s = "-"; c = "C"; d = "D";
if width, q = "\Gamma(T) = \Gamma_0"; s = "+"; c = "A"; d = "B"; end
three = c + "\left[1 + 2n\!\left(\tfrac{\omega_0}{2}\right)\right]";
four = d + "\left[1 + 3n\!\left(\tfrac{\omega_0}{3}\right) + 3n^2\!\left(\tfrac{\omega_0}{3}\right)\right]";
if model == "klemens", e = q + " " + s + " " + three;
else, e = q + " " + s + " " + three + " " + s + " " + four;
end
end

function s = physicsNumbers(P)
T = P.paramTable();
bits = strings(0,1);
for k = 1:height(T)
    if T.Status(k) == "fixed", continue, end
    bits(end+1) = "$" + symbolOf(T.Parameter(k)) + " = " + valErr(T.Value(k), T.StdErr(k)) + "$"; %#ok<AGROW>
end
s = listWords(bits);
end

function C = physicsRows(P)
T = P.paramTable();
C = {'Parameter', 'Value'};
for k = 1:height(T)
    v = valErr(T.Value(k), T.StdErr(k));
    if T.Status(k) == "fixed", v = v + " (fixed)"; end
    C(end+1, :) = {char("$" + symbolOf(T.Parameter(k)) + "$"), char("$" + v + "$")}; %#ok<AGROW>
end
end

function s = symbolOf(p)
p = string(p);
m = containers.Map({'w0', 'A', 'B', 'G0', 'C', 'D'}, ...
    {'\omega_0', 'A', 'B', '\Gamma_0', 'C', 'D'});
if isKey(m, char(p)), s = string(m(char(p))); else, s = "\mathrm{" + replace(p, "_", "\_") + "}"; end
end

function C = peakRows(app, R)
C = {};
try T = R.peakTable(); catch, return, end
if isempty(T) || height(T) == 0, return, end
C = {'Mode', '$\omega_0$ (cm⁻¹)', '$\Gamma$ (cm⁻¹)', 'Height', 'Area'};
vn = string(T.Properties.VariableNames);
for k = 1:height(T)
    row = {char(app.peakName(T.Term(k)))};
    for q = ["Centre" "FWHM" "Height" "Area"]
        v = NaN; e = NaN;
        if ismember(q, vn), v = T.(q)(k); end
        if ismember(q + "_err", vn), e = T.(q + "_err")(k); end
        row{end+1} = char("$" + valErr(v, e) + "$"); %#ok<AGROW>
    end
    C(end+1, :) = row; %#ok<AGROW>
end
end

function s = peakSummary(app, K, short)
%PEAKSUMMARY  How each mode moves and broadens across the series.
s = "";
v = K.Var; if strlength(v) == 0, return, end
d = raman.util.Variables.find(v, app.CustomVars); u = "";
if ~isempty(d), u = string(d.Unit); end
bits = strings(0,1);
for t = reshape(string(K.terms), 1, [])
    r = find(K.Data.Term == t & ~K.Excluded);
    x = double(K.Data.(v)(r));
    ok = isfinite(x);
    if nnz(ok) < 2, continue, end
    r = r(ok); x = x(ok);
    [~, i1] = min(x); [~, i2] = max(x);
    c1 = K.Data.Centre(r(i1)); c2 = K.Data.Centre(r(i2));
    b = "the mode at " + num(c1) + " cm⁻¹ (" + app.peakName(t) + ")";
    if c2 < c1, b = b + " softens by " + num(c1 - c2) + " cm⁻¹";
    else, b = b + " hardens by " + num(c2 - c1) + " cm⁻¹";
    end
    if ismember("FWHM", string(K.Data.Properties.VariableNames)) && ~short
        w1 = K.Data.FWHM(r(i1)); w2 = K.Data.FWHM(r(i2));
        b = b + " and its width goes from " + num(w1) + " to " + num(w2) + " cm⁻¹";
    end
    bits(end+1) = b; %#ok<AGROW>
    if short && numel(bits) >= 2, break, end
end
if isempty(bits), return, end
x = double(K.Data.(v)); x = x(isfinite(x));
s = "From " + num(min(x)) + " to " + num(max(x)) + " " + u + ", " + listWords(bits) + ".";
end

function steps = corrections(S)
steps = strings(0,1);
if isempty(S.history), return, end
ops = string({S.history.op});
say = { ...
    "darkSubtract",       "the detector dark counts were subtracted"
    "calibrateAxis",      "the Raman shift was calibrated against the Si line at 520.7 cm⁻¹"
    "applyResponse",      "the spectra were divided by the instrument response measured with a white-light source"
    "instrumentResponse", "the spectra were divided by the instrument response measured with a white-light source"
    "boseCorrect",        "the Bose--Einstein factor was divided out, giving the Raman susceptibility $\chi''(\omega)$"
    "normalize",          "each spectrum was normalised"};
for k = 1:size(say, 1)
    if any(ops == say{k,1}) && ~any(steps == say{k,2}), steps(end+1) = say{k,2}; end %#ok<AGROW>
end
end

function [lo, hi] = span(S)
if S.isShared, lo = min(S.x); hi = max(S.x); return, end
s = S.get(1); lo = min(s.x); hi = max(s.x);
end

function s = valErr(v, e)
%VALERR  350.12(3): the standard error in the last digits.
if ~isfinite(v), s = "--"; return, end
if ~isfinite(e) || e <= 0, s = num(v); return, end
d = max(0, -floor(log10(e)) + 1);
d = min(d, 6);
ee = round(e * 10^d);
if ee >= 100, d = max(d - 1, 0); ee = round(e * 10^d); end
if d == 0, s = sprintf("%.0f(%d)", v, ee);
else, s = sprintf("%.*f(%d)", d, v, ee);
end
end

function s = num(v)
if abs(v) >= 100, s = sprintf("%.1f", v); elseif abs(v) >= 10, s = sprintf("%.1f", v);
else, s = sprintf("%.2f", v); end
s = string(regexprep(s, "\.0$", ""));
end

function s = texName(n)
s = replace(string(n), "_", "\_");
end

function s = countWord(n)
w = ["one" "two" "three" "four" "five" "six" "seven" "eight" "nine" "ten"];
if n <= numel(w), s = w(n); else, s = string(n); end
end

function s = listWords(b)
b = string(b);
switch numel(b)
    case 0, s = "";
    case 1, s = b;
    case 2, s = b(1) + " and " + b(2);
    otherwise, s = strjoin(b(1:end-1), ", ") + " and " + b(end);
end
end

function s = ifs(c, a, b)
if c, s = string(a); else, s = string(b); end
end

function s = texUnits(s)
%TEXUNITS  Superscripts as TeX, which every font can draw.
s = join(string(s), " ");
s = replace(s, [char(8315) + char(185), char(8315) + char(178), char(178)], ["^{-1}", "^{-2}", "^{2}"]);
end

% =========================================================================
%  The measurement conditions
% =========================================================================
function c = conditionsOf(app)
%CONDITIONSOF  The measurement conditions as a struct of plain fields;
%   "" for a field left empty or written as "none".
T = app.IO.conditionsTable();
key = ["Sample" "Instrument" "Laser wavelength (nm)" "Laser power (mW)" ...
    "Grating (lines/mm)" "Objective" "Acquisition time (s)" "Accumulations" ...
    "Cryostat / sample environment" "Polarization" "Geometry" "Filter" ...
    "Slit / pinhole (um)" "Detector temperature (C)"];
fld = ["Sample" "Instrument" "Laser" "Power" "Grating" "Objective" "Time" ...
    "Accumulations" "Cryostat" "Polarization" "Geometry" "Filter" "Slit" "Detector"];
for i = 1:numel(key)
    v = "";
    j = find(T.Field == key(i), 1);
    if ~isempty(j), v = strtrim(string(T.Value(j))); end
    if any(lower(v) == ["none" "n/a" "na" "-"]), v = ""; end
    c.(fld(i)) = v;
end
end

function t = experimentalText(c)
%EXPERIMENTALTEXT  "Raman spectra were recorded on a ... with 532 nm
%   excitation (1 mW), ..." from what was entered, with a gap for anything not.
gap = @(v, what) ifs(strlength(v) > 0, v, "[[" + what + "]]");
t = "Raman spectra were recorded on " + gap(c.Instrument, "spectrometer") + ...
    " with " + gap(c.Laser, "wavelength") + " nm excitation at " + ...
    gap(c.Power, "power") + " mW, a " + gap(c.Grating, "grating") + ...
    " lines/mm grating and a " + gap(c.Objective, "objective") + " objective";
if strlength(c.Slit) > 0, t = t + ", with a " + c.Slit + " $\mu$m slit"; end
t = t + ". Each spectrum is " + gap(c.Accumulations, "number of") + ...
    " accumulation" + ifs(c.Accumulations == "1", "", "s") + " of " + ...
    gap(c.Time, "time") + " s";
if strlength(c.Detector) > 0, t = t + ", on a detector cooled to " + c.Detector + " $^\circ$C"; end
t = t + ".";
if strlength(c.Cryostat) > 0
    t = t + " The sample was held in " + c.Cryostat + ".";
end
extra = strings(0,1);
if strlength(c.Geometry) > 0, extra(end+1) = "in " + c.Geometry + " geometry"; end
if strlength(c.Polarization) > 0, extra(end+1) = "with " + c.Polarization + " polarisation"; end
if strlength(c.Filter) > 0, extra(end+1) = "through " + c.Filter; end
if ~isempty(extra), t = t + " Spectra were collected " + listWords(extra) + "."; end
end
