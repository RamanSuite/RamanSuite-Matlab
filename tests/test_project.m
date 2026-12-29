function results = test_project(opts)
%TEST_PROJECT  Check that everything lands in the project folder as promised.
%
%   results = test_project()
%
%   Runs the whole pipeline through the window with a project open, then looks
%   on disk: is each stage's output where the structure says it should be, is
%   there a settings.json beside it saying what produced it, and do those
%   settings come back into the controls when the project is reopened?
%
%   Also checks the part that is easy to get wrong and expensive to discover
%   later: that a second run does not quietly overwrite the first.
%
%   See also raman.project.Project, raman.project.layout, RamanApp

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

HCK = 1.4387768775039337;
nB3 = @(w0, T) 1 + 2 ./ (exp(HCK*w0 ./ (2*T)) - 1);

work = fullfile(tempdir, "ramansuite_project_test");
if isfolder(work), rmdir(work, "s"); end
mkdir(work);
cleanupWork = onCleanup(@() rmdir(work, "s"));
source = fullfile(work, "source");
root   = fullfile(work, "TbFeO3 demo");
mkdir(source);

rng(13, "twister");
x = (150:0.5:420)';
temps = [11 50 100 200 300];
for T = temps
    c1 = 350 - 2.2*nB3(350, T);
    g1 = 2.0 + 2.8*nB3(350, T);
    y = 1200 ./ (1 + 4*((x - c1)/g1).^2) + ...
        500 ./ (1 + 4*((x - 220)/16).^2) + 60 + 6*randn(size(x));
    writematrix([x y], fullfile(source, sprintf("sample_%dK.txt", T)), ...
        Delimiter="tab", FileType="text");
end

% =====================================================================
%  the structure itself
% =====================================================================
P = raman.project.Project(root, Create=true, Name="TbFeO3 demo");
P.build();
L = raman.project.layout();
missing = string.empty(1,0);
for k = 1:height(L)
    if ~isfolder(fullfile(root, L.Path(k)))
        missing(end+1) = L.Path(k); %#ok<AGROW>
    end
end
results(end+1) = check("every folder of the structure is created", ...
    isempty(missing), sprintf("%d folders, %d missing", height(L), numel(missing)));
results(end+1) = check("the root carries a manifest", ...
    isfile(fullfile(root, "project.json")), "project.json");
results(end+1) = check("an empty section is not treated as output", ...
    ~P.hasOutput("fit") && ~P.hasOutput("raw.data"), ...
    "nothing written yet");

% =====================================================================
%  the pipeline, with the project open
% =====================================================================
app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));
app.OverwritePolicy = "archive";       % never stop at a dialog in a test
app.openProject(string(root), LoadSession="false");
results(end+1) = check("the app opened the project", ...
    ~isempty(app.Project) && app.Project.Root == string(root), ...
    app.Ctrl.projectPath.Text);

% --- stage 1: raw, with the display variants -----------------------------
app.Ctrl.folder.Value = source;
app.Ctrl.offset.Value = 800;
app.Ctrl.normalize.Value = 'max';
app.doScan();

results(end+1) = check("raw spectra written", ...
    countTxt(root, "01 Raw Data/data") == numel(temps), ...
    sprintf("%d files", countTxt(root, "01 Raw Data/data")));
results(end+1) = check("the offset and normalised variants written too", ...
    countTxt(root, "01 Raw Data/data offset") == numel(temps) && ...
    countTxt(root, "01 Raw Data/normalized/max") == numel(temps) && ...
    countTxt(root, "01 Raw Data/normalized/max/offset") == numel(temps), ...
    sprintf("offset %d, norm %d, norm+offset %d", ...
        countTxt(root, "01 Raw Data/data offset"), ...
        countTxt(root, "01 Raw Data/normalized/max"), ...
        countTxt(root, "01 Raw Data/normalized/max/offset")));
results(end+1) = check("metadata saved beside the raw data", ...
    isfile(fullfile(root, "01 Raw Data/data/metadata.csv")), "metadata.csv");

s = P.loadSettings("raw");
results(end+1) = check("raw settings record what was loaded", ...
    isfield(s, "Pattern") && isfield(s, "Offset") && s.Offset == 800 && ...
    string(s.Normalize) == "max", ...
    sprintf("pattern %s, offset %g, normalise %s", s.Pattern, s.Offset, s.Normalize));

% The offset really was applied to the files, not just to the plot: each
% spectrum should sit one step higher than the one before it, in the order the
% set is in (sorted by temperature), not in whatever order the folder lists.
% The files are named after the temperature, one name per measurement in
% every variant folder, so the four folders line up row for row.
named = compose("%gK", app.Raw.meta.Temperature(:)');
results(end+1) = check("saved files are named after the temperature", ...
    all(arrayfun(@(n) isfile(fullfile(root, "01 Raw Data/data", n + ".txt")), named)) && ...
    all(arrayfun(@(n) isfile(fullfile(root, "01 Raw Data/data offset", ...
        n + "_Offset.txt")), named)) && ...
    all(arrayfun(@(n) isfile(fullfile(root, "01 Raw Data/normalized/max", ...
        n + "_Max_Normalized.txt")), named)) && ...
    all(arrayfun(@(n) isfile(fullfile(root, "01 Raw Data/normalized/max/offset", ...
        n + "_Max_Normalized_Offset.txt")), named)), ...
    strjoin(named, " "));

M = raman.project.Project.readCsv(fullfile(root, "01 Raw Data/data/metadata.csv"));
results(end+1) = check("the metadata says what each file was called", ...
    ismember("SavedAs", string(M.Properties.VariableNames)) && ...
    isequal(sort(string(M.SavedAs(:)')), sort(named)), ...
    strjoin(string(M.Properties.VariableNames), " "));

order = named;
steps = nan(1, numel(order));
for i = 1:numel(order)
    a = readmatrix(fullfile(root, "01 Raw Data/data", order(i) + ".txt"));
    b = readmatrix(fullfile(root, "01 Raw Data/data offset", order(i) + "_Offset.txt"));
    steps(i) = mean(b(:,2) - a(:,2));
end
% Tolerance is relative: the files hold 8 significant digits, so a step of
% 3200 on intensities of order 1e3 is exact to about 1e-4, not to 1e-12.
results(end+1) = check("the offset files really are offset", ...
    max(abs(steps - (0:numel(order)-1)*800)) < 1e-3, ...
    sprintf("steps %s (expected 0 800 1600 ...)", ...
        strjoin(compose("%.0f", steps), " ")));

% The tree in the rail lists the folders and says where the work was.
T = app.ProjTree;
T.refresh();         % saves refresh it half a second later; now, for the test
results(end+1) = check("the project tree shows the folders and the last one worked in", ...
    numel(T.Tree.Children) == 1 && numel(T.Tree.Children(1).Children) >= 5 && ...
    startsWith(T.Last.Text, "Last: 01 Raw Data"), string(T.Last.Text));

% --- stage 2: corrections ------------------------------------------------
app.Ctrl.useBose.Value = true;
app.doCorrect();
results(end+1) = check("the Bose-corrected folder was written", ...
    countTxt(root, "02 Data Corrected/05 bose corrected") == numel(temps), ...
    sprintf("%d files", countTxt(root, "02 Data Corrected/05 bose corrected")));
results(end+1) = check("the end of the chain is saved on its own", ...
    countTxt(root, "02 Data Corrected/final") == numel(temps), ...
    sprintf("%d files", countTxt(root, "02 Data Corrected/final")));
sc = P.loadSettings("corrected.bose");
results(end+1) = check("each correction records its own settings", ...
    isfield(sc, "HCoverKB") && abs(sc.HCoverKB - HCK) < 1e-12, ...
    sprintf("hc/kB = %.10f", sc.HCoverKB));
sf = P.loadSettings("corrected.final");
results(end+1) = check("the final folder records the whole chain", ...
    isfield(sf, "Chain") && contains(string(sf.Chain), "bose"), ...
    string(sf.Chain));

% --- stage 3: fitting ----------------------------------------------------
app.Ctrl.fitLo.Value = 170;
app.Ctrl.fitHi.Value = 410;
app.addTerm("constant");
app.addTerm("lorentzian");
app.Model = app.Model.setParam("lorentzian1.xc", Value=348, Lower=335, Upper=360);
sh = raman.model.get("lorentzian");
[p0, lb, ub] = raman.fit.seedPeak(sh, 220, 500, 16);
app.Model = app.Model.add(sh, Label="ref", P0=p0, Lower=lb, Upper=ub);
app.refreshParamTable();
app.doFitAll();

results(end+1) = check("fit parameters written", ...
    isfile(fullfile(root, "03 Fitting/parameters/gof.csv")) && ...
    isfile(fullfile(root, "03 Fitting/parameters/params.csv")) && ...
    isfile(fullfile(root, "03 Fitting/parameters/peaks.csv")), ...
    "gof, params, peaks");
results(end+1) = check("one fitted curve per spectrum", ...
    numel(dir(fullfile(root, "03 Fitting/per spectrum", "*.csv"))) == numel(temps), ...
    sprintf("%d files", numel(dir(fullfile(root, "03 Fitting/per spectrum", "*.csv")))));
results(end+1) = check("the model itself is saved as data", ...
    isfile(fullfile(root, "03 Fitting/model.json")), "model.json");
mj = jsondecode(fileread(fullfile(root, "03 Fitting/model.json")));
results(end+1) = check("model.json lists the terms and their bounds", ...
    numel(mj.Terms) == 3 && isfield(mj.Parameters, "Lower"), ...
    sprintf("%d terms, %d parameters", numel(mj.Terms), numel(mj.Parameters)));

% --- stage 3 -> 4: the final fits ------------------------------------------
app.Stages.fit.doFinalFit(Confirm=false);
results(end+1) = check("Final fit writes 03 Fitting/final", ...
    isfile(fullfile(root, "03 Fitting/final/final_fits.mat")) && ...
    isfile(fullfile(root, "03 Fitting/final/final_peaks.csv")), ...
    "final_fits.mat and final_peaks.csv");

% --- stage 4: tracks -----------------------------------------------------
app.doTrack();
results(end+1) = check("tracks written with the per-peak files", ...
    isfile(fullfile(root, "03 Fitting/peaks/tracks_tracks.csv")) && ...
    ~isempty(dir(fullfile(root, "03 Fitting/peaks/aggregated", "*.txt"))), ...
    sprintf("%d per-peak files", ...
        numel(dir(fullfile(root, "03 Fitting/peaks/aggregated", "*.txt")))));

% --- stage 5: physics ----------------------------------------------------
soft = softTerm(app.Tracks);
app.Ctrl.phTerm.Value = char(soft);
app.Ctrl.phQty.Value = 'Centre';
app.Ctrl.phModel.Value = 'klemens';
app.updatePhysicsControls();
app.physicsFullRange();
app.Stages.physics.fitKlemens();
anh = dir(fullfile(root, "04 Physics/anharmonic", "*"));
anh = anh(~[anh.isdir]);
results(end+1) = check("the physics fit and its curve were written", ...
    numel(anh) >= 3, sprintf("%d files: %s", numel(anh), ...
        strjoin(string({anh.name}), ", ")));

% =====================================================================
%  settings come back
% =====================================================================
app.saveSession();
results(end+1) = check("the session was saved", ...
    isfile(fullfile(root, "Settings/session.json")), "session.json");

app2 = RamanApp;
closeApp2 = onCleanup(@() closeIfOpen(app2, false));
app2.OverwritePolicy = "archive";
app2.openProject(string(root), LoadSession="false");
n = app2.applySession(app2.Project.loadSession());
results(end+1) = check("previous values are restored", ...
    app2.Ctrl.fitLo.Value == 170 && app2.Ctrl.fitHi.Value == 410 && ...
    app2.Ctrl.offset.Value == 800 && ...
    string(app2.Ctrl.normalize.Value) == "max", ...
    sprintf("%d settings restored, range [%g %g]", n, ...
        app2.Ctrl.fitLo.Value, app2.Ctrl.fitHi.Value));
results(end+1) = check("a stale value does not break the restore", ...
    string(app2.Ctrl.folder.Value) == string(source), ...
    "the source folder came back too");

% =====================================================================
%  a second run does not overwrite the first
% =====================================================================
before = numel(dir(fullfile(root, "03 Fitting/per spectrum", "*.csv")));
app.doFitAll();                      % policy is "archive"
A = app.Project.archives();
archived = false;
if height(A) > 0
    archived = isfolder(fullfile(root, "Archive", A.Folder(end), "03 Fitting"));
end
results(end+1) = check("the earlier fit was archived, not overwritten", ...
    height(A) >= 1 && archived, ...
    sprintf("%d archive(s), latest %s", height(A), lastName(A)));
results(end+1) = check("the archive keeps the same structure inside", ...
    height(A) >= 1 && isfile(fullfile(root, "Archive", A.Folder(end), ...
        "03 Fitting/parameters/gof.csv")), ...
    "Archive/<date>/03 Fitting/parameters/gof.csv");
results(end+1) = check("and the new run is in place", ...
    numel(dir(fullfile(root, "03 Fitting/per spectrum", "*.csv"))) == before, ...
    sprintf("%d curves again", ...
        numel(dir(fullfile(root, "03 Fitting/per spectrum", "*.csv")))));

% clearing is the deliberate alternative
n = app.Project.clear("physics.anharmonic");
results(end+1) = check("clear removes a section outright", ...
    n > 0 && ~app.Project.hasOutput("physics.anharmonic"), ...
    sprintf("%d files removed", n));

if opts.Verbose
    fprintf("\n  test_project\n");
    fprintf("  %s\n", repmat('-', 1, 76));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-46s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 76), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function n = countTxt(root, rel)
d = dir(fullfile(root, rel, "*.txt"));
n = numel(d);
end

function s = lastName(A)
if height(A) == 0, s = "none"; else, s = A.Folder(end); end
end

function t = softTerm(K)
t = K.terms(1);
best = Inf;
for c = K.terms
    T = K.get(c);
    d = abs(median(T.Centre, "omitnan") - 348);
    if d < best, best = d; t = c; end
end
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
