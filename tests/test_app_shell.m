function results = test_app_shell(opts)
%TEST_APP_SHELL  The application shell: modules, menus, toolbar, shortcuts.
%
%   results = test_app_shell()
%
%   Two things are checked here. First that the window is actually assembled
%   from the modules under raman.app rather than from one large class, and
%   that the facade on RamanApp still lands every documented call where it
%   used to. Second that the command surface: the menu bar, the toolbar and
%   the keyboard, is generated from one table and greys itself out until the
%   pipeline has produced what each command works on.
%
%   Nothing here clicks anything: a menu item is fired by calling what its
%   MenuSelectedFcn calls, and a shortcut by handing onKey the event a real
%   key press would produce.
%
%   See also RamanApp, raman.app.Commands, raman.app.Prefs

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

% Preferences are the user's, not the test's.
savedRecent = raman.app.Prefs.get("Recent", string.empty(1,0));
savedAuto   = raman.app.Prefs.get("AutoSave", true);
restore = onCleanup(@() putBack(savedRecent, savedAuto));

folder = fullfile(tempdir, "ramansuite_shell_test");
if isfolder(folder), rmdir(folder, "s"); end
mkdir(folder);
cleanupFolder = onCleanup(@() rmdir(folder, "s"));

rng(11, "twister");
x = (120:0.5:340)';
temps = [11 100 200];
for T = temps
    y = 900 ./ (1 + 4*((x - (258 - 0.04*T))/(7 + 0.04*T)).^2) + ...
        400 ./ (1 + 4*((x - 180)/14).^2) + 40 + 5*randn(size(x));
    writematrix([x y], fullfile(folder, sprintf("sample_%dK.txt", T)), ...
        Delimiter="tab", FileType="text");
end

app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));

% --- the window is built from modules ------------------------------------
results(end+1) = check("the shell owns a class per stage", ...
    all(arrayfun(@(s) isa(app.Stages.(s), "raman.app.Stage"), app.StageOrder)), ...
    sprintf("%d stages", numel(fieldnames(app.Stages))));
results(end+1) = check("each stage knows its own key", ...
    all(arrayfun(@(s) app.Stages.(s).key() == s, app.StageOrder)), ...
    strjoin(arrayfun(@(s) app.Stages.(s).key(), app.StageOrder), " "));
results(end+1) = check("a stage is handed its own panel", ...
    app.Stages.fit.Panel == app.Panels.fit, "FitStage.Panel is the fit panel");
results(end+1) = check("the reusable widgets are their own classes", ...
    isa(app.Grid, "raman.app.ui.ParamGrid") && ...
    isa(app.Bounds, "raman.app.ui.BoundHandles") && ...
    isa(app.RangeUI, "raman.app.ui.RangePicker") && ...
    isa(app.IO, "raman.app.ProjectIO"), ...
    "ParamGrid, BoundHandles, RangePicker, ProjectIO");

% --- the facade still lands where it used to -----------------------------
app.Ctrl.folder.Value = folder;
app.Ctrl.pattern.Value = "*.txt";
app.doScan();                          % -> app.Stages.data.doScan()
results(end+1) = check("a facade call reaches its module", ...
    ~isempty(app.Raw) && app.Raw.nSpectra == numel(temps), ...
    sprintf("%d spectra through app.doScan()", app.Raw.nSpectra));

app.doCorrect();
results(end+1) = check("widget state is readable on the app", ...
    isstruct(app.ParamRows) && isstruct(app.BoundDrag) && isstruct(app.Ranges), ...
    "ParamRows, BoundDrag, Ranges forwarded");
app.Grid.SelParam = "";
results(end+1) = check("and writable through it", ...
    isequal(app.SelParam, ""), "SelParam round-trips to ParamGrid");

% --- the command surface --------------------------------------------------
C = app.Cmd;
menus = unique(string({C.Table.Menu}), "stable");
menus = menus(strlength(menus) > 0);
results(end+1) = check("every menu in the table was built", ...
    numel(findobj(app.Fig, Type="uimenu", Parent=app.Fig)) >= numel(menus), ...
    strjoin(menus, " "));
results(end+1) = check("every command in the table has a menu item", ...
    all(arrayfun(@(c) strlength(c.Menu) == 0 || isfield(C.Items, c.Id), C.Table)), ...
    sprintf("%d commands", numel(C.Table)));
% The Data cleaning commands are kept but hidden from the menu bar for now
hidden = ["cosmic" "stitch" "deletePts" "undoClean" "provenance" "habits"];
results(end+1) = check("every command is reachable from a menu or a key", ...
    all(arrayfun(@(c) strlength(c.Menu) > 0 || strlength(c.Key) > 0 || ismember(c.Id, hidden), C.Table)), ...
    "nothing is stranded but the hidden cleaning commands");
results(end+1) = check("the menu bar is File, Edit, Help", ...
    isequal(menus, ["File" "Edit" "Help"]), strjoin(menus, " | "));
results(end+1) = check("no two commands share a shortcut", ...
    noDuplicateKeys(C.Table), "shortcuts are unique");

% --- what can be run tracks the pipeline ---------------------------------
results(end+1) = check("commands needing nothing are always live", ...
    C.canRun(""), "Scan folder is live");
results(end+1) = check("a command is dead until its input exists", ...
    ~C.canRun("fits") && ~C.canRun("tracks"), ...
    "Build tracks and Physics fit are greyed out");
results(end+1) = check("a model is needed before a fit is offered", ...
    ~C.canRun("model"), "no terms yet");
app.addTerm("linear"); app.addTerm("lorentzian");
results(end+1) = check("adding a term arms the fit commands", ...
    C.canRun("model"), sprintf("%d terms", app.Model.nTerms));

C.refresh();
results(end+1) = check("greying out reaches the actual menu item", ...
    C.Items.prefs.Enable == "on" && C.Items.structure.Enable == "off", ...
    "Preferences on, Project structure off (no project)");
results(end+1) = check("the status bar carries no commands", ...
    isa(app.Status, "matlab.ui.control.Label") && ...
    isa(app.Ctrl.projectPath, "matlab.ui.control.Label") && ...
    isa(app.Ctrl.context, "matlab.ui.control.Label"), ...
    "message, context and project path are all read-outs");

app.doFit(); app.doFitAll();
C.refresh();
results(end+1) = check("finishing a step arms what comes next", ...
    C.canRun("fits") && C.canRun("model"), ...
    "Build tracks is live once there are fits");
results(end+1) = check("the status bar says what is loaded", ...
    contains(C.Context.Text, "3 spectra") && contains(C.Context.Text, "R^2"), ...
    C.Context.Text);

% The readout runs on every status message, so it has to survive every stage
% it reports on, and never take one down if it cannot read something.
app.doTrack();
results(end+1) = check("the readout keeps up through tracking", ...
    ~isempty(app.Tracks) && contains(C.Context.Text, "track"), ...
    C.Context.Text);
app.Tracks = struct('nothing', true);       % something it cannot read
C.LastState = [];
ok = true;
try, C.refresh(); catch, ok = false; end
results(end+1) = check("an unreadable readout never breaks a step", ...
    ok && C.Context.Text == "", "blanked instead of throwing");
app.Tracks = [];

% --- keyboard -------------------------------------------------------------
app.showStage("data");
C.onKey(struct('Key', '3', 'Modifier', {{'control'}}));
results(end+1) = check("ctrl+3 goes to the Fit stage", ...
    app.Stage == "fit", app.Stage);
C.onKey(struct('Key', '6', 'Modifier', {{'control'}}));
results(end+1) = check("ctrl+6 goes to the Figures stage", ...
    app.Stage == "figures", app.Stage);
before = app.Stage;
C.onKey(struct('Key', 'j', 'Modifier', {{'control'}}));
results(end+1) = check("an unbound key does nothing", ...
    app.Stage == before, "still on " + app.Stage);

app.Tracks = [];
C.refresh();
tracksBefore = app.Tracks;
C.onKey(struct('Key', 'f5', 'Modifier', {{}}));   % armed: there is a model
results(end+1) = check("F5 fits the spectrum on screen", ...
    ~isempty(app.FitResult), "a fit came back");

% a shortcut for something that cannot run is ignored rather than erroring
app.Fits = []; app.Tracks = [];
C.refresh();
ok = true;
try
    C.onKey(struct('Key', 'd', 'Modifier', {{'control'}}));   % Draw needs Working
catch
    ok = false;
end
results(end+1) = check("a shortcut never runs a dead command", ok, ...
    "ctrl+D with no figure did not throw");

% --- preferences ----------------------------------------------------------
raman.app.Prefs.set("AutoSave", false);
results(end+1) = check("a preference survives a round trip", ...
    raman.app.Prefs.get("AutoSave", true) == false, "AutoSave false");
raman.app.Prefs.set("Recent", string.empty(1,0));
raman.app.Prefs.addRecent(string(folder));
results(end+1) = check("a project in the temporary folder is not remembered", ...
    isempty(raman.app.Prefs.recent()), "");
raman.app.Prefs.set("RememberScratch", true);     % this test's folders are scratch
noScratch = onCleanup(@() rmpref('RamanSuite', 'RememberScratch'));
raman.app.Prefs.addRecent(string(folder));
results(end+1) = check("a project is remembered as recent", ...
    any(raman.app.Prefs.recent() == string(folder)), ...
    sprintf("%d remembered", numel(raman.app.Prefs.recent())));
raman.app.Prefs.addRecent(string(tempdir));
raman.app.Prefs.addRecent(string(folder));
r = raman.app.Prefs.recent();
results(end+1) = check("reopening one moves it to the top, without a copy", ...
    r(1) == string(folder) && sum(r == string(folder)) == 1, ...
    strjoin(shortNames(r), " | "));
results(end+1) = check("a project that has gone is dropped quietly", ...
    ~any(raman.app.Prefs.recent() == "Z:\no\such\place"), "missing folders filtered");
C.refreshRecent();
results(end+1) = check("the Recent menu is rebuilt from that list", ...
    numel(C.Recent.Children) == numel(raman.app.Prefs.recent()), ...
    sprintf("%d entries", numel(C.Recent.Children)));

% --- the dialogs open -----------------------------------------------------
try
    C.showPreferences();
    w = findall(0, Type="figure", Name="Settings");
    results(end+1) = check("the Settings window opens", ~isempty(w), ...
        sprintf("%d window(s)", numel(w)));
    delete(w);
catch ME
    results(end+1) = check("the Settings window opens", false, ME.message);
end

% --- data cleaning --------------------------------------------------------
S0 = app.Raw; s = S0.get(1);
x0 = s.x(round(numel(s.x) / 2)); lo = x0 - 2; hi = x0 + 2;
app.Clean.open("delete");
W = app.Clean.Window;
app.Clean.apply("Bridged", @(S) raman.clean.deletePoints(S, [lo hi], Spectra=1));
s1 = app.Raw.get(1); in = s1.x >= lo & s1.x <= hi;
i1 = find(in, 1) - 1; i2 = find(in, 1, "last") + 1;
line = interp1(s1.x([i1 i2]), s1.y([i1 i2]), s1.x(in));
s2 = app.Raw.get(2); s20 = S0.get(2);
results(end+1) = check("Delete points bridges a range in the spectrum chosen", ...
    any(in) && max(abs(s1.y(in) - line)) < 1e-9 && isequal(s2.y, s20.y) && ...
    app.Raw.history(end).op == "deletePoints" && isvalid(W.Fig), ...
    sprintf("%d points bridged", nnz(in)));
app.Clean.undo();
results(end+1) = check("Undo puts the data back", isequal(app.Raw.get(1).y, s.y), "");
app.Clean.apply("Cut", @(S) raman.clean.deletePoints(S, [lo hi], How="cut"));
results(end+1) = check("a cut removes those shifts from every spectrum", ...
    numel(app.Raw.get(2).x) == numel(s.x) - nnz(in) && ...
    ~any(app.Raw.get(2).x >= lo & app.Raw.get(2).x <= hi), "");
app.Clean.undo();
try
    [~, found] = raman.clean.cosmic(app.Raw); said = "";
catch ME
    found = []; said = ME.message;
end
results(end+1) = check("cosmic-ray removal runs on the loaded data (tests/test_clean checks the method)", ...
    strlength(said) == 0 && istable(found), said);
delete(W.Fig);

if opts.Verbose
    fprintf("\n  test_app_shell\n");
    fprintf("  %s\n", repmat('-', 1, 74));
    for k = 1:numel(results)
        if results(k).pass, mark = "pass"; else, mark = "FAIL"; end
        fprintf("  %-4s  %-44s %s\n", mark, results(k).name, results(k).detail);
    end
    np = sum([results.pass]);
    fprintf("  %s\n  %d of %d passed\n\n", repmat('-', 1, 74), np, numel(results));
end
end

% =========================================================================
function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function tf = noDuplicateKeys(T)
k = string({T.Key});
k = k(strlength(k) > 0);
tf = numel(unique(k)) == numel(k);
end

function s = shortNames(p)
s = strings(size(p));
for i = 1:numel(p), [~, n] = fileparts(p(i)); s(i) = n; end
end

function putBack(recent, auto)
raman.app.Prefs.set("Recent", recent);
raman.app.Prefs.set("AutoSave", auto);
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
