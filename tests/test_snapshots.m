function results = test_snapshots(opts)
%TEST_SNAPSHOTS  Fit snapshots (keep, restore, undo, compare, persist) and
%   the undocked parameter tables.
%
%   results = test_snapshots()
%
%   Made-up spectra with two known modes, so nothing depends on a data
%   folder: a one-peak and a two-peak model are fitted and kept, and the
%   checks are that each comes back exactly, that Compare ranks them the
%   right way, that the snapshots survive closing and reopening the project,
%   and that the tables undock and dock without losing a row.
%
%   See also raman.app.ui.SnapshotWindow, raman.app.FitStage

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end
results = struct('name', {}, 'pass', {}, 'detail', {});

% ---- data: two modes, so a two-peak model must beat a one-peak one -------
folder = string(tempname); mkdir(folder);
root = string(tempname); mkdir(root);
gone = onCleanup(@() cleanUp(folder, root));
x = (550:0.5:800)';
for T = [10 100 200]
    y = 200 + 9000 ./ (1 + ((x - 690)/6).^2) + 900 ./ (1 + ((x - 645)/10).^2) ...
        + 20 * sin(x);
    writematrix([x y], fullfile(folder, sprintf("sample_%dK.txt", T)), ...
        Delimiter="tab", FileType="text");
end

app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));
app.OverwritePolicy = "archive";
app.openProject(root, LoadSession="false");
app.Ctrl.folder.Value = folder; app.doScan();
app.showStage("fit"); fs = app.Stages.fit;
app.Ctrl.fitOnSelect.Value = false;
app.Ctrl.fitLo.Value = 600; app.Ctrl.fitHi.Value = 780;

M = raman.fit.Model(); M = M.add("lorentzian", P0=[690 8000 10]); M = M.add("constant", P0=200);
app.Model = M; app.refreshParamTable(); fs.doFit();
one = app.Model.start();
fs.captureSnapshot("one peak");
M = app.Model; M = M.add("lorentzian", P0=[646 800 12]);
app.Model = M; app.refreshParamTable(); fs.doFit();
two = app.Model.start();
fs.captureSnapshot("two peaks");
results(end+1) = check("snapshots are kept with their model and fit", ...
    numel(fs.Snapshots) == 2 && fs.Snapshots(2).Model.nTerms == 3 && ...
    ~isempty(fs.Snapshots(2).Result), sprintf("%d kept", numel(fs.Snapshots)));

% ---- compare: the right model wins on R^2 and on AIC --------------------
T = fs.snapshotStats(1:2);
results(end+1) = check("compare ranks the two-peak model better", ...
    T.R2(2) > T.R2(1) && T.AIC(2) < T.AIC(1), ...
    sprintf("R2 %.5f vs %.5f, AIC %.1f vs %.1f", T.R2(1), T.R2(2), T.AIC(1), T.AIC(2)));

% ---- restore and undo ----------------------------------------------------
fs.restoreSnapshot(1);
results(end+1) = check("restore puts the one-peak model back exactly", ...
    app.Model.nTerms == 2 && isequal(app.Model.start(), one), ...
    sprintf("%d terms", app.Model.nTerms));
fs.resetModelValues();
results(end+1) = check("undo goes back to what was there before the restore", ...
    app.Model.nTerms == 3 && isequal(app.Model.start(), two), ...
    sprintf("%d terms", app.Model.nTerms));

% ---- the window ----------------------------------------------------------
fs.showSnapshots(); w = fs.SnapWin;
w.C.list.Selection = [1 2]; w.compare();
results(end+1) = check("the window lists the snapshots and compares them", ...
    size(w.C.list.Data, 1) == 2 && height(w.C.table.Data) == 2 && ...
    numel(w.C.quality.Sections(1).items) == 2 && ...
    contains(strjoin([w.C.quality.Sections(1).items.k], " "), "best") && ...
    numel(findobj(w.C.ax, Type="line")) >= 3, ...
    sprintf("%d rows, %d lines", height(w.C.table.Data), numel(findobj(w.C.ax, Type="line"))));
delete(w.Fig);

% ---- kept in the project -------------------------------------------------
app.saveSession();
app2 = RamanApp; close2 = onCleanup(@() closeIfOpen(app2, false));
app2.openProject(root, LoadSession="false");
S2 = app2.Stages.fit.Snapshots;
results(end+1) = check("snapshots come back when the project is reopened", ...
    numel(S2) == 2 && S2(2).Name == "two peaks" && ...
    isequal(S2(2).Model.start(), two), sprintf("%d back", numel(S2)));

% ---- undock and dock -----------------------------------------------------
nRows = size(app.Ctrl.paramTable.Data, 1);
fs.undockParams();
moved = ancestor(app.Ctrl.paramTable, "figure") == fs.ParamWin;
fs.dockParams();
results(end+1) = check("the tables undock into their own window and dock back", ...
    moved && app.Ctrl.paramTable.Parent == fs.ParamSplit && ...
    size(app.Ctrl.paramTable.Data, 1) == nRows && isempty(fs.ParamWin), ...
    sprintf("%d rows", size(app.Ctrl.paramTable.Data, 1)));

% ---- Fix bounds: refine may not widen them, typing may not change them ----
M = app.Model;
nm = "lorentzian1.w";
M = M.setParam(nm, Value=4, Lower=3, Upper=5);       % too narrow: the fit hits 5
M = M.lockBounds(nm, true);
app.Model = M; app.refreshParamTable();
app.Ctrl.autoRefine.Value = true;
fs.doFit();
[lo, up] = deal(app.Model.lower(), app.Model.upper());
i = find(app.Model.paramNames == nm, 1);
results(end+1) = check("refine leaves fixed bounds where they are", ...
    lo(i) == 3 && up(i) == 5, sprintf("bounds [%g %g]", lo(i), up(i)));
colB = raman.app.ui.ParamGrid.col("Fix bounds");
colU = raman.app.ui.ParamGrid.col("Upper");
row = find(app.Model.paramNames(app.ParamRows.peak) == nm, 1);
results(end+1) = check("the grid shows Fix bounds ticked", ...
    isequal(app.Ctrl.paramTable.Data{row, colB}, true), "Fix bounds column");
ws = warning("off", "all");
try
    app.onParamEdit("peak", struct('Indices', [row colU], 'NewData', '50', ...
        'PreviousData', '5'));
catch
end
warning(ws);
delete(findall(groot, Type="figure", Name="Cannot set that"));
up = app.Model.upper();
results(end+1) = check("typing a new bound is refused while fixed", up(i) == 5, ...
    sprintf("upper %g", up(i)));
app.onParamEdit("peak", struct('Indices', [row colB], 'NewData', false, ...
    'PreviousData', true));
results(end+1) = check("unticking Fix bounds frees them again", ...
    ~ismember(nm, app.Model.LockedBounds), strjoin(app.Model.LockedBounds, ", "));

% ---- the fit tree: the final fit as root, each snapshot a branch ----------
fs.doFitAll(); fs.doFinalFit(Confirm=false);
fs.showFitTree(); W = fs.TreeWin;
fs.fitBranch("one peak"); fs.fitBranch("two peaks");
results(end+1) = check("each snapshot becomes a branch with its own folder", ...
    numel(fs.Branches) == 2 && isfolder(fs.branchFolder("two peaks", Create=false)) && ...
    isfile(fullfile(fs.branchFolder("two peaks", Create=false), "branch.mat")) && ...
    fs.Branches(fs.branchIndex("two peaks")).Series.nFitted == 3, ...
    sprintf("%d branches", numel(fs.Branches)));
W.refreshTree(); W.show("two peaks");
W.setUse("lorentzian2");
useOne = fs.Branches(fs.branchIndex("one peak")).Use;
results(end+1) = check("a branch's choice of components is its own", ...
    isequal(fs.Branches(fs.branchIndex("two peaks")).Use, "lorentzian2") && ...
    isequal(useOne, "lorentzian1") && isempty(fs.RootChoice.Use), strjoin(useOne, ","));
W.preview(); W.savePhysics();
key = W.lastKey("two peaks");
phys = fullfile(fs.branchFolder("two peaks", Create=false), "physics");
results(end+1) = check("physics previews in one click and saves into the branch", ...
    isfield(W.Last, key) && height(W.Last.(key).T) == 1 && ...
    isfile(fullfile(phys, "anharmonic.csv")) && isfile(fullfile(phys, "settings.json")), ...
    phys);
W.setMode();
nLines = numel(findobj(W.C.cmp.ax, Type="line")) + numel(findobj(W.C.cmp.ax, Type="errorbar"));
results(end+1) = check("the tree compares the branches over the series", ...
    W.comparing() && nLines >= 3, sprintf("%d lines", nLines));
delete(W.Fig);

% ---- Ctrl+Z / Ctrl+Y -------------------------------------------------------
pause(0.5); n0 = app.Model.nTerms;
app.Model = app.Model.add("lorentzian", P0=[760 100 10]); pause(0.5);
app.undo(); nU = app.Model.nTerms;
app.redo(); nR = app.Model.nTerms;
results(end+1) = check("Ctrl+Z undoes a change to the model and Ctrl+Y redoes it", ...
    nU == n0 && nR == n0 + 1, sprintf("%d -> undo %d -> redo %d", n0, nU, nR));

% ---- recovery: a backup, a "crash", the work back -------------------------
R = raman.app.Recovery(app); R.useFolder(R.folderFor());
okB = R.backupNow(Quiet=true);
bf = fullfile(R.Folder, "recovery.mat");
app3 = RamanApp; close3 = onCleanup(@() closeIfOpen(app3, false));
app3.openProject(root, LoadSession="false");
R3 = raman.app.Recovery(app3);
crashSeen = R3.crashed(R3.folderFor());          % R never closed: a crash
d = load(bf, "B"); R3.restore(d.B);
results(end+1) = check("a crash is noticed and the backup puts the work back", ...
    okB && crashSeen && app3.Model.nTerms == app.Model.nTerms && ...
    numel(app3.Stages.fit.Snapshots) == numel(fs.Snapshots) && ...
    app3.Raw.nSpectra == app.Raw.nSpectra && numel(app3.Stages.fit.Branches) == 2, ...
    sprintf("backup %d, crash %d, %d terms, %d branches", okB, crashSeen, ...
        app3.Model.nTerms, numel(app3.Stages.fit.Branches)));
rf = R.Folder;
R3.useFolder(R3.folderFor()); delete(R3); delete(R);
results(end+1) = check("a clean close leaves no lock behind", ...
    ~isfile(fullfile(rf, "session.lock")), rf);
fs.Branches(:) = []; fs.loadBranches();
results(end+1) = check("branches and their choices come back from the project", ...
    numel(fs.Branches) == 2 && ...
    isequal(fs.Branches(fs.branchIndex("two peaks")).Use, "lorentzian2") && ...
    ~isempty(fs.Branches(fs.branchIndex("two peaks")).Physics), ...
    sprintf("%d back", numel(fs.Branches)));

if opts.Verbose
    for r = results
        fprintf("  %-4s %s  (%s)\n", iff(r.pass, "ok", "FAIL"), r.name, r.detail);
    end
end
end

function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function v = iff(c, a, b)
if c, v = a; else, v = b; end
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end

function cleanUp(varargin)
for k = 1:nargin
    try, rmdir(varargin{k}, "s"); catch, end
end
end
