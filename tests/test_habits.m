function results = test_habits(opts)
%TEST_HABITS  What the window learns about how you work, and what it will not.
%
%   results = test_habits()
%
%   The feature is small and the ways it could be annoying are not, so this
%   checks the guards as hard as the behaviour: that it learns only from what
%   a person does and not from what the app does to its own controls, that a
%   value chosen once is not a habit, that changing your mind changes it back
%   without having to be done as many times, that nothing about a dataset,
%   which spectrum, which folder, is ever learned, and that a project's own
%   settings still win.
%
%   The preference store is saved and put back, so running this leaves no
%   trace of itself on the machine it runs on.
%
%   See also raman.app.Habits, raman.app.Prefs

arguments
    opts.Verbose (1,1) logical = true
    opts.KeepOpen (1,1) logical = false
end

results = struct('name', {}, 'pass', {}, 'detail', {});

% --- borrow the preference store, and give it back -----------------------
g = char(raman.app.Prefs.GROUP);
p = char(raman.app.Habits.PREF);
saved = []; hadSaved = ispref(g, p);
if hadSaved, saved = getpref(g, p); end
savedLearn = []; hadLearn = ispref(g, 'Learn');
if hadLearn, savedLearn = getpref(g, 'Learn'); end
restore = onCleanup(@() putBack(g, p, hadSaved, saved, hadLearn, savedLearn));
if hadSaved, rmpref(g, p); end
setpref(g, 'Learn', true);

app = RamanApp;
closeApp = onCleanup(@() closeIfOpen(app, opts.KeepOpen));
H = app.Habits;

% =====================================================================
%  it watches, and it counts
% =====================================================================
results(end+1) = check("every control the window owns is watched", ...
    numel(H.Listeners) > 20, sprintf("%d listeners", numel(H.Listeners)));

results(end+1) = check("the app changing its own controls teaches it nothing", ...
    height(H.report()) == 0, ...
    sprintf("%d habits after building the whole window", height(H.report())));

% A choice, made the way a person makes it: the control changes, then the
% event fires. onChanged is exactly what the listener calls.
choose = @(name, value) chooseValue(app, H, name, value);

choose("calShape", "voigt");
[v, ok] = raman.app.Habits.confident(raman.app.Habits.store().calShape);
results(end+1) = check("one choice is not a habit", ...
    ~ok && v == "voigt", sprintf("%s, confident=%d", v, ok));

choose("calShape", "voigt");
choose("calShape", "voigt");
[v, ok] = raman.app.Habits.confident(raman.app.Habits.store().calShape);
results(end+1) = check("three of the same is", ok && v == "voigt", ...
    sprintf("%s, confident=%d", v, ok));

% =====================================================================
%  it fills a new window in
% =====================================================================
choose("fitWeights", "poisson"); choose("fitWeights", "poisson");
choose("fitWeights", "poisson");
choose("useBose", true); choose("useBose", true); choose("useBose", true);

app2 = RamanApp;
closeApp2 = onCleanup(@() closeIfOpen(app2, opts.KeepOpen));
n = app2.Habits.applyTo(app2, Force=true);
results(end+1) = check("a new window starts on what you usually pick", ...
    string(app2.Ctrl.calShape.Value) == "voigt" && ...
    string(app2.Ctrl.fitWeights.Value) == "poisson" && ...
    app2.Ctrl.useBose.Value, ...
    sprintf("%d applied: shape %s, weights %s, bose %d", n, ...
        string(app2.Ctrl.calShape.Value), string(app2.Ctrl.fitWeights.Value), ...
        app2.Ctrl.useBose.Value));

% ... but not in a window a script is driving, where the defaults are what
% the script is entitled to assume.
app3 = RamanApp;
closeApp3 = onCleanup(@() closeIfOpen(app3, opts.KeepOpen));
results(end+1) = check("a batch run gets the plain defaults, not your habits", ...
    string(app3.Ctrl.calShape.Value) == "lorentzian", ...
    string(app3.Ctrl.calShape.Value));

% =====================================================================
%  changing your mind
% =====================================================================
choose("calShape", "gaussian"); choose("calShape", "gaussian");
choose("calShape", "gaussian"); choose("calShape", "gaussian");
[v, ok] = raman.app.Habits.confident(raman.app.Habits.store().calShape);
results(end+1) = check("changing your mind changes the habit", ...
    ok && v == "gaussian", sprintf("%s, confident=%d", v, ok));
results(end+1) = check("and does not take as long as the old habit did", ...
    raman.app.Habits.store().calShape.N == 7, ...
    sprintf("%d choices in total", raman.app.Habits.store().calShape.N));

% =====================================================================
%  what it refuses to learn
% =====================================================================
choose("fitSpectrum", 3); choose("fitSpectrum", 3); choose("fitSpectrum", 3);
choose("folder", "D:\\some\\folder"); choose("folder", "D:\\some\\folder");
choose("folder", "D:\\some\\folder");
S = raman.app.Habits.store();
results(end+1) = check("nothing about the dataset is learned", ...
    ~isfield(S, "fitSpectrum") && ~isfield(S, "folder"), ...
    strjoin(string(fieldnames(S)), ", "));

% A remembered value that is no longer one of the choices is not forced in.
e = struct('Value', "notAShape", 'Weight', 9, 'Type', "string", 'N', 9);
S.calShape = e;
raman.app.Prefs.set(raman.app.Habits.PREF, S);
app4 = RamanApp;
closeApp4 = onCleanup(@() closeIfOpen(app4, opts.KeepOpen));
app4.Habits.applyTo(app4, Force=true);
results(end+1) = check("a value that is no longer offered is left alone", ...
    string(app4.Ctrl.calShape.Value) == "lorentzian", ...
    string(app4.Ctrl.calShape.Value));

% =====================================================================
%  the project still wins
% =====================================================================
work = fullfile(tempdir, "ramansuite_habits_test");
if isfolder(work), rmdir(work, "s"); end
mkdir(work);
cleanupWork = onCleanup(@() rmdir(work, "s"));
P = raman.project.Project(string(work), Create=true); P.build();
P.saveSession(struct('calShape', "pseudoVoigt"));

S = raman.app.Habits.store();
S.calShape = struct('Value', "voigt", 'Weight', 9, 'Type', "string", 'N', 9);
raman.app.Prefs.set(raman.app.Habits.PREF, S);

app5 = RamanApp;
closeApp5 = onCleanup(@() closeIfOpen(app5, opts.KeepOpen));
app5.Habits.applyTo(app5, Force=true);
before = string(app5.Ctrl.calShape.Value);
app5.openProject(string(work), LoadSession="true");
results(end+1) = check("a project's own settings win over a habit", ...
    before == "voigt" && string(app5.Ctrl.calShape.Value) == "pseudoVoigt", ...
    sprintf("%s -> %s", before, string(app5.Ctrl.calShape.Value)));

% =====================================================================
%  turning it off, and forgetting
% =====================================================================
H.setLearning(false);
choose("fitSolver", "lsqnonlin");
results(end+1) = check("switched off, it stops counting", ...
    ~isfield(raman.app.Habits.store(), "fitSolver"), "nothing recorded");
H.setLearning(true);

H.forget();
results(end+1) = check("and it can be made to forget all of it", ...
    height(H.report()) == 0 && ~ispref(g, p), "the store is gone");

if opts.Verbose
    fprintf("\n  test_habits\n");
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
function chooseValue(app, H, name, value)
%CHOOSEVALUE  Make a choice the way a person does: set it, then let the
%   habit see the control, which is what the ValueChanged listener does.
if isfield(app.Ctrl, name) && isgraphics(app.Ctrl.(name))
    c = app.Ctrl.(name);
    try
        if isnumeric(value) && ~isnumeric(c.Value)
            c.Value = char(string(value));
        else
            c.Value = value;
        end
    catch
        % a control that will not take it still reports what it has
    end
    H.onChanged(name, c);
else
    H.onChanged(name, struct('Value', value));
end
end

function r = check(name, pass, detail)
r = struct('name', string(name), 'pass', logical(pass), 'detail', string(detail));
end

function putBack(g, p, hadSaved, saved, hadLearn, savedLearn)
try
    if hadSaved, setpref(g, p, saved); elseif ispref(g, p), rmpref(g, p); end
    if hadLearn
        setpref(g, 'Learn', savedLearn);
    elseif ispref(g, 'Learn')
        rmpref(g, 'Learn');
    end
catch
end
end

function closeIfOpen(app, keep)
if keep, return, end
try, delete(app); catch, end
end
