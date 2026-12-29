function app = RamanSuite()
%RAMANSUITE  Launch RamanSuite.
%
%   This is what the Apps toolstrip runs, and it is the one file the packaged
%   app needs to know about: it puts the suite on the path and opens the
%   window. Everything else follows from there.
%
%       >> RamanSuite           % or click RamanSuite in the Apps tab
%       app = RamanSuite;       % the RamanApp object, for driving by hand
%
%   Working from the source tree instead? STARTUP does the same path setup and
%   prints what it found, which is the more useful thing at a command line:
%
%       >> startup
%       >> RamanApp
%
%   STARTUP is deliberately left out of the packaged app. MATLAB runs any
%   startup.m it finds on the path when it launches, and an installed app
%   whose folder is on the path would then run ours at every MATLAB start.
%
%   See also RamanApp, startup

% Compiled (the standalone app on Windows, macOS or Linux): everything is
% already inside the program, so there is no path to set up; it runs until
% its window is closed.
if isdeployed
    app = launch();
    if ~isempty(app), waitfor(app.Fig); end
    return
end

root = fileparts(mfilename("fullpath"));
% Only this copy: the installed app and the source folder must never both be
% on the path, or the window runs a mixture of the two.
addpath(root);
ramanSuiteOnPath(root);

% Fitting is the one thing that stops without a toolbox, so say so here
% rather than letting the first fit fail with something less obvious. The
% rest of the suite (loading, corrections, tracking, figures) works
% without it, so this is a warning and not a refusal.
if exist("lsqcurvefit", "file") == 0
    uiwait(msgbox(sprintf([ ...
        'RamanSuite can load, correct and plot spectra, but fitting needs ' ...
        'the Optimization Toolbox, which is not installed.\n\n' ...
        'Everything else works.']), "RamanSuite", "warn", "modal"));
end

app = launch();
if nargout == 0, clear app; end
end

function app = launch()
% The project first: the start screen asks which one, on its own, before
% anything else is built; then the window is built and opens on it. Closing
% the start screen is "not today": nothing else opens.
app = [];
% The start screen stays up, turned into "Opening ...", while the window is
% built: one window fewer to make, and something on screen throughout.
[c, card] = raman.app.ui.StartDialog.ask(KeepOpen=true);
switch c.action
    case "quit"
        return
    case "skip"
        app = RamanApp(Splash=true, AskProject="false", Card=card);
    otherwise
        app = RamanApp(Splash=true, Project=c.path, Create=(c.action == "new"), Card=card);
end
end
