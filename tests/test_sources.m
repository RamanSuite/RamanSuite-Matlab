function results = test_sources(opts)
%TEST_SOURCES  Which data a fit runs on, and the component dialog that feeds it.
%
%   results = test_sources()
%
%   Two things are checked here.
%
%   First, the source registry: stages 1 and 2 each leave a folder of spectra
%   behind, the Fit stage picks which of them to work on, and the Bose-corrected
%   one is the default. A project reopened later must offer the same choices,
%   read back from disk.
%
%   Second, the "New component" dialog. Every box has to be reachable: the
%   message had been sharing a row with Upper, which put a bound out of reach,
%   and the parameters a formula asks for have to be counted correctly, so that
%   a parameter named next to a function call is not silently dropped.
%
%   See also raman.app.Sources, raman.model.symbolsIn, test_project

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

% =====================================================================
%  counting the parameters of a formula
% =====================================================================
p1 = raman.model.symbolsIn("a*sin(x) + b*cos(x)");
results(end+1) = check("every symbol beside a function call is a parameter", ...
    isequal(p1, ["a" "b"]), strjoin(p1, ", "));

p2 = raman.model.symbolsIn("A*gamma(x) + a*x + m");
results(end+1) = check("a parameter inside a function name is not eaten", ...
    isequal(p2, ["A" "a" "m"]), strjoin(p2, ", "));

p3 = raman.model.symbolsIn("A*exp(-x/tau) + c0");
results(end+1) = check("parameters come back in the order they appear", ...
    isequal(p3, ["A" "tau" "c0"]), strjoin(p3, ", "));

p4 = raman.model.symbolsIn("A*1e3*x - 2.5e-1*b");
results(end+1) = check("the exponent of a number is not a parameter", ...
    isequal(p4, ["A" "b"]), strjoin(p4, ", "));

c = raman.model.fromExpression("background", "twoTone", "a*sin(x) + b*cos(x)", ...
    Defaults=[1 1], Lower=[0 1], Upper=[10 10]);
results(end+1) = check("a two-parameter formula takes two bounds", ...
    numel(c.paramNames) == 2 && all(c.Params.Upper == 10), ...
    strjoin(c.paramNames, ", "));

err = "";
try
    raman.model.fromExpression("background", "tooMany", "a*x + b", Defaults=[1 2 3]);
catch ME
    err = string(ME.message);
end
results(end+1) = check("a wrong number of entries says how many are wanted", ...
    contains(err, "3 entries") && contains(err, "2 parameter"), err);

% A file saved as "UTF-8 with BOM" keeps its first data point.
bomFile = string(tempname) + ".txt";
fid = fopen(bomFile, "w", "n", "UTF-8");
fprintf(fid, "%s", [char(65279) sprintf('100 1\n101 2\n102 3\n')]);
fclose(fid);
sb = raman.io.read(bomFile);
delete(bomFile);
results(end+1) = check("a byte-order mark does not cost the first point", ...
    sb.n == 3 && sb.x(1) == 100, sprintf("%d points, first x %g", sb.n, sb.x(1)));

% =====================================================================
%  the New component dialog: nothing sits on top of anything else
% =====================================================================
app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));
before = findall(groot, Type="figure");
app.showCustomComponent();
dlg = setdiff(findall(groot, Type="figure"), before);
results(end+1) = check("the component dialog opens", ~isempty(dlg), ...
    sprintf("%d new window(s)", numel(dlg)));

if ~isempty(dlg)
    g = dlg(1).Children;                % the dialog is one grid
    kids = g(1).Children;
    cells = zeros(numel(kids), 4);
    for k = 1:numel(kids)
        r = kids(k).Layout.Row; cc = kids(k).Layout.Column;
        cells(k,:) = [min(r) max(r) min(cc) max(cc)];
    end
    clash = "";
    for a = 1:size(cells,1)
        for b = a+1:size(cells,1)
            if cells(a,1) <= cells(b,2) && cells(b,1) <= cells(a,2) && ...
                    cells(a,3) <= cells(b,4) && cells(b,3) <= cells(a,4)
                clash = sprintf("row %d-%d overlaps", cells(a,1), cells(b,1));
            end
        end
    end
    results(end+1) = check("no two things in the dialog share a cell", ...
        strlength(clash) == 0, clash);

    % One table row per parameter, following the formula, so a shorter
    % formula cannot leave behind a bound the dialog will then refuse.
    D = app.Stages.fit.CustomDlg;
    results(end+1) = check("the parameter table starts with the example's three", ...
        isequal(string(D.table.Data(:,1))', ["A" "tau" "c0"]), ...
        strjoin(string(D.table.Data(:,1))', ", "));
    D.formula.Value = "a*x + b";
    app.Stages.fit.syncParamTable(D, D.formula.Value);
    results(end+1) = check("changing the formula re-cuts the table", ...
        isequal(string(D.table.Data(:,1))', ["a" "b"]), ...
        strjoin(string(D.table.Data(:,1))', ", "));
    D.table.Data(1, 2:4) = {7, 0, 10};
    for partial = ["a*x + b + c", "a*x + b + ce", "a*x + b + c0"]
        app.Stages.fit.syncParamTable(D, partial);   % typed a key at a time
    end
    results(end+1) = check("values typed for a row survive later edits", ...
        isequal(D.table.Data(1, 2:4), {7, 0, 10}) && size(D.table.Data, 1) == 3, ...
        sprintf("%d rows, a = %g [%g %g]", size(D.table.Data, 1), D.table.Data{1, 2:4}));
    D.table.Data(2, 3:4) = {5, 1};
    app.Stages.fit.customComponent(D, true);
    results(end+1) = check("a lower bound above the upper is refused, by name", ...
        contains(string(D.msg.Text), "b") && isvalid(dlg(1)), string(D.msg.Text));
    delete(dlg);
end

% =====================================================================
%  the source registry, driven through the window
% =====================================================================
work = fullfile(tempdir, "ramansuite_sources_test");
if isfolder(work), rmdir(work, "s"); end
mkdir(work);
cleanupWork = onCleanup(@() rmdir(work, "s"));
source = fullfile(work, "source");
root   = fullfile(work, "project");
mkdir(source);

rng(7, "twister");
x = (150:0.5:400)';
temps = [11 80 160 240];
for T = temps
    y = 1000 ./ (1 + 4*((x - 300)/8).^2) + 50 + 4*randn(size(x));
    writematrix([x y], fullfile(source, sprintf("sample_%dK.txt", T)), ...
        Delimiter="tab", FileType="text");
end

app.OverwritePolicy = "replace";        % never stop at a dialog in a test
app.openProject(string(root), LoadSession="false");
app.Ctrl.folder.Value = source;
app.Ctrl.pattern.Value = "*.txt";
app.doScan();

results(end+1) = check("a scan makes the raw data a source", ...
    app.Sources.has("raw.data") && app.Sources.Selected == "raw.data", ...
    strjoin(app.Sources.keys(), ", "));
results(end+1) = check("the picker shows it by name", ...
    string(app.Ctrl.fitSource.Value) == "1  Raw, as loaded", ...
    string(app.Ctrl.fitSource.Value));

app.Ctrl.normalize.Value = 'max';
app.refreshDataPlot();
results(end+1) = check("normalised raw data is offered too", ...
    app.Sources.has("raw.norm"), strjoin(app.Sources.keys(), ", "));

% --- stage 2, with the Bose factor and a normalisation after it ----------
app.Ctrl.useBose.Value = true;
app.Ctrl.useNorm.Value = true;
app.Ctrl.normMethod.Value = 'max';
app.doCorrect();

results(end+1) = check("each correction step becomes a source", ...
    all(ismember(["corrected.bose" "corrected.norm" "corrected.final"], ...
        app.Sources.keys())), strjoin(app.Sources.keys(), ", "));
results(end+1) = check("the Bose-corrected set is what a fit defaults to", ...
    app.Sources.Selected == "corrected.bose", app.Sources.Selected);
results(end+1) = check("the fit stage works on the source, not the last step", ...
    isequal(app.Stages.fit.sourceSet().Y, app.Sources.get("corrected.bose").Y), ...
    "sourceSet is the Bose-corrected set");

% --- and the normalised data can be fitted instead -----------------------
app.Ctrl.fitSource.Value = '2  Normalised';
app.onFitSourceChanged();
s = app.fitSpectrumNow();
results(end+1) = check("choosing the normalised source changes the data fitted", ...
    app.Sources.Selected == "corrected.norm" && abs(max(s.y) - 1) < 1e-9, ...
    sprintf("peak of spectrum 1 is %.4g", max(s.y)));
results(end+1) = check("the rest of the window follows the choice", ...
    isequal(app.Working.Y, app.Sources.get("corrected.norm").Y), ...
    "Working is the normalised set");

app.Ctrl.fitSource.Value = '2  Bose corrected';
app.onFitSourceChanged();
results(end+1) = check("and the choice can be taken back", ...
    app.Sources.Selected == "corrected.bose", app.Sources.Selected);

% --- what landed on disk -------------------------------------------------
nNorm = numel(dir(fullfile(root, "02 Data Corrected", "04 normalized", "*.txt")));
results(end+1) = check("the normalised step is written to its own folder", ...
    nNorm == numel(temps), sprintf("%d files in 04 normalized", nNorm));

% --- a fit records which folder it was run on ----------------------------
app.Ctrl.fitLo.Value = 250;
app.Ctrl.fitHi.Value = 350;
app.Model = raman.fit.Model();
app.addTerm("lorentzian");
app.addTerm("linear");
app.doFitAll();
st = app.Project.loadSettings("fit");
results(end+1) = check("the fit says which data it was run on", ...
    isfield(st, "SourceKey") && string(st.SourceKey) == "corrected.bose", ...
    getfielddefault(st, "Source", "missing"));

% =====================================================================
%  reopening the project finds the folders again
% =====================================================================
delete(app);
app2 = RamanApp;
closeApp2 = onCleanup(@() closeIfOpen(app2, opts.KeepOpen));
app2.OverwritePolicy = "replace";
app2.openProject(string(root), LoadSession="false");

results(end+1) = check("a reopened project offers its saved folders", ...
    all(ismember(["raw.data" "corrected.bose" "corrected.norm"], ...
        app2.Sources.keys())), strjoin(app2.Sources.keys(), ", "));
results(end+1) = check("and defaults to the Bose-corrected one again", ...
    app2.Sources.Selected == "corrected.bose", app2.Sources.Selected);

S = app2.Sources.current();
results(end+1) = check("the spectra are read back from that folder", ...
    ~isempty(S) && S.nSpectra == numel(temps), ...
    sprintf("%d spectra read", nSpec(S)));
results(end+1) = check("with their temperatures intact", ...
    ~isempty(S) && ismember("Temperature", S.vars) && ...
    isequal(sort(S.meta.Temperature(:)'), sort(temps)), ...
    strjoin(compose("%g", sort(S.meta.Temperature(:)')), " "));
results(end+1) = check("the spectrum list follows the source", ...
    numel(app2.Ctrl.fitSpectrum.Items) == numel(temps), ...
    sprintf("%d items", numel(app2.Ctrl.fitSpectrum.Items)));

if opts.Verbose
    fprintf("\n  test_sources\n");
    fprintf("  %s\n", repmat('-', 1, 76));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-48s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 76), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function n = nSpec(S)
if isempty(S), n = 0; else, n = S.nSpectra; end
end

function v = getfielddefault(s, name, dflt)
if isfield(s, name), v = string(s.(name)); else, v = string(dflt); end
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
