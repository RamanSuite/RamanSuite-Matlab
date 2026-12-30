function out = buildApp(opts)
%BUILDAPP  Package RamanSuite as an installable MATLAB app.
%
%   buildApp() writes RamanSuite.mlappinstall next to the suite. Double-click
%   it, or use MATLAB's Add-Ons > Install from File, and RamanSuite appears in
%   the Apps toolstrip: one click to launch, no path setting, no startup file.
%
%       >> cd RamanSuite/tools
%       >> buildApp
%
%   Options
%     Version    override the version string (default: RamanApp.Version)
%     OutputDir  where the .mlappinstall goes (default: the suite folder)
%     Icon       true (default) draws the app icon if it is not already there
%
%   WHAT GOES IN.  The launcher, the +raman package, the user library folder,
%   the tests and the documentation. STARTUP is deliberately left out: MATLAB
%   runs any startup.m on the path when it launches, and an installed app whose
%   folder is on the path would then run ours at every MATLAB start.
%
%   THE VERSION IS CHECKED, not guessed. RamanApp.Version, Contents.m and the
%   changelog all state it, and a release where they disagree is a release
%   nobody can identify later, so this refuses to build one.
%
%   See also RamanSuite, matlab.apputil.package, matlab.apputil.install

arguments
    opts.Version   (1,1) string = ""
    opts.OutputDir (1,1) string = ""
    opts.Icon      (1,1) logical = true
    % Protect: the add-on to hand out. Only what runs the app goes in (no
    % tests, build tools, changelog, README or guide source) and the code
    % is P-coded: it runs the same but cannot be read. Written to
    % standalone/addon/RamanSuite.mlappinstall.
    opts.Protect   (1,1) logical = false
end

root = string(fileparts(fileparts(mfilename("fullpath"))));
if ~isfile(fullfile(root, "RamanApp.m"))
    error("raman:build:notFound", ...
        "buildApp expects to sit in RamanSuite/tools; it found no RamanApp.m in %s.", root);
end
addpath(root);

outDir = opts.OutputDir;
if strlength(outDir) == 0, outDir = root; end
if ~isfolder(outDir), mkdir(outDir); end

% --- the version, agreed on by everything that states it -------------------
v = opts.Version;
if strlength(v) == 0, v = string(RamanApp.Version); end
checkVersion(root, v);

% --- the icon --------------------------------------------------------------
icons = string.empty(1,0);
if opts.Icon
    icons = makeIcons(fullfile(root, "resources"));
end

% --- what goes in ----------------------------------------------------------
% The entry point is app/RamanSuiteLauncher.m, not RamanSuite.m: MATLAB will
% not launch an installed app while the current folder holds a file of the
% entry point's name, and the source folder holds RamanSuite.m. See
% RamanSuiteLauncher for the whole story.
if opts.Protect
    if strlength(opts.OutputDir) == 0
        outDir = fullfile(root, "standalone", "addon");
        if ~isfolder(outDir), mkdir(outDir); end
    end
    src = protectedCopy(root, fullfile(outDir, "stage"));
    main = fullfile(src, "app", "RamanSuiteLauncher.m");
    resources = fullfile(src, ["+raman" "userlib" "help" "presets" "resources"]);
    extras = fullfile(src, ["RamanSuite.p" "ramanSuiteOnPath.p" "RamanApp.p"]);
else
    main = fullfile(root, "app", "RamanSuiteLauncher.m");
    resources = [ ...
        fullfile(root, "+raman"), ...
        fullfile(root, "userlib"), ...
        fullfile(root, "tests"), ...
        fullfile(root, "help"), ...
        fullfile(root, "presets"), ...
        fullfile(root, "resources")];   % icons, logos, report templates, credits.json
    extras = [ ...
        fullfile(root, "RamanSuite.m"), ...
        fullfile(root, "ramanSuiteOnPath.m"), ...
        fullfile(root, "RamanApp.m"), ...
        fullfile(root, "Contents.m"), ...
        fullfile(root, "README.md"), ...
        fullfile(root, "docs", "CHANGELOG.md")];
end
resources = resources(arrayfun(@(p) isfolder(p), resources));
extras = extras(arrayfun(@(f) isfile(f), extras));

prj = fullfile(outDir, "RamanSuite.prj");
writeProject(prj, outDir, v, main, [resources extras], icons);

% --- build -----------------------------------------------------------------
fprintf("Packaging RamanSuite %s\n", v);
out = string(fullfile(outDir, "RamanSuite.mlappinstall"));
% Remove the previous build first. The wait below is for the file to
% appear; with the old one still there it ends at once, and whatever is
% installed next is the previous version.
if isfile(out), delete(out); end
matlab.apputil.package(char(prj));

% The packager can return before the file has landed, so wait for it rather
% than deciding on the strength of one look.
waited = 0;
while ~isfile(out) && waited < 10
    pause(0.25); waited = waited + 0.25;
end
if ~isfile(out)
    error("raman:build:noOutput", ...
        "Packaging finished but %s is not there.", out);
end
d = dir(out);
fprintf("  %s  (%.1f MB)\n", out, d.bytes/1e6);
% The .mlappinstall is the one result. The project file (RamanSuite.prj, the
% packager's list of what goes in) and the protected build's staging copy
% were only the means of making it, and are written afresh every build.
% The packager can still hold the project file for a moment, so try again
% briefly rather than leave it behind.
for tries = 1:20
    if ~isfile(prj), break, end
    try, delete(prj); catch, end
    if isfile(prj), pause(0.5); end
end
if opts.Protect, rmdir(fullfile(outDir, "stage"), "s"); end
fprintf("  install it with:  matlab.apputil.install('%s')\n", out);
end

% =========================================================================
function checkVersion(root, v)
%CHECKVERSION  Contents.m and the changelog must say what RamanApp says.
c = fullfile(root, "Contents.m");
if isfile(c)
    txt = string(fileread(c));
    tok = regexp(txt, "Version\s+(\d+\.\d+(?:\.\d+)?)", "tokens", "once");
    if isempty(tok)
        error("raman:build:noContentsVersion", ...
            "Contents.m has no 'Version x.y.z' line for ver() to read.");
    end
    if string(tok{1}) ~= v
        error("raman:build:versionMismatch", ...
            "RamanApp.Version is %s but Contents.m says %s. A release whose " + ...
            "files disagree about its version cannot be identified later.", ...
            v, string(tok{1}));
    end
end
ch = fullfile(root, "docs", "CHANGELOG.md");
if isfile(ch) && ~contains(string(fileread(ch)), "## " + v)
    error("raman:build:noChangelog", ...
        "The changelog has no '## %s' section. Say what is in the release " + ...
        "before building it.", v);
end
end

% =========================================================================
function files = makeIcons(folder)
%MAKEICONS  The app icon, drawn rather than shipped as a binary blob.
%   A spectrum on the window's own blue: a peak, its shoulder, and the
%   baseline they sit on.
% The one icon of every RamanSuite build is drawn by makeIcon; this only
% picks the sizes the Apps tab wants, drawing them first if they are missing.
% Largest first: the packager names the files it is given appIcon_48,
% appIcon_24, appIcon_16 in that order (given smallest first, the 16 px
% image went out as the 48 px icon).
if ~isfolder(folder), mkdir(folder); end
sizes = [48 24 16];
files = string(arrayfun(@(n) fullfile(folder, sprintf("RamanSuite_%d.png", n)), sizes));
if ~all(isfile(files)) || ~isfile(fullfile(folder, "RamanSuite_icon.png"))
    makeIcon(folder);
end
end

function img = iconImage(n)
%ICONIMAGE  An n-by-n RGB icon, rasterised directly.
back = [0.121 0.192 0.352];
line = [0.972 0.976 0.988];
glow = [0.451 0.643 0.906];

img = repmat(reshape(back, 1, 1, 3), n, n);
x = linspace(0, 1, n);
% Two Lorentzians and a sloping floor, in icon coordinates.
y = 0.10 + 0.06*x + ...
    0.74 ./ (1 + 4*((x - 0.44)/0.13).^2) + ...
    0.28 ./ (1 + 4*((x - 0.74)/0.16).^2);
y = min(y, 0.94);
row = @(v) n - v*(n-1);            % value 0..1 -> image row, y upward

thick = max(1.1, n/16);
for c = 1:n
    rc = row(y(c));
    for r = 1:n
        d = abs(r - rc);
        if d <= thick
            img(r, c, :) = reshape(line, 1, 1, 3);
        elseif d <= thick*2.2
            w = 1 - (d - thick)/(thick*1.2);
            img(r, c, :) = reshape(back + w*0.55*(glow - back), 1, 1, 3);
        end
    end
end
% The baseline the spectrum sits on.
base = round(row(0.075));
img(max(1,base):min(n,base+max(1,round(n/24))), :, :) = ...
    repmat(reshape(glow*0.75 + back*0.25, 1, 1, 3), ...
           numel(max(1,base):min(n,base+max(1,round(n/24)))), n);
img = im2uint8(img);
end

% =========================================================================
function writeProject(prj, outDir, v, main, files, icons)
%WRITEPROJECT  The .prj the packager reads.
%   Written here rather than kept in the repository: it holds absolute paths,
%   so a checked-in one would be a file that works on exactly one machine.
x = strings(0,1);
x(end+1) = "<deployment-project plugin=""plugin.apptool"" plugin-version=""1.0"">";
x(end+1) = "  <configuration file=""" + xmlEscape(prj) + """ location=""" + ...
    xmlEscape(outDir) + """ name=""RamanSuite"" target=""target.mlapps"" " + ...
    "target-name=""Package App"">";
x(end+1) = param("appname", "RamanSuite");
x(end+1) = param("authnamewatermark", "RamanSuite");
x(end+1) = param("email", "");
x(end+1) = param("company", "");
x(end+1) = param("summary", ...
    "A general-purpose Raman spectroscopy analysis application.");
x(end+1) = param("description", description());
x(end+1) = param("screenshot", "");
x(end+1) = param("version", v);
x(end+1) = param("products.name", "<item>MATLAB</item>");
x(end+1) = param("products.id", "<item>1</item>");
x(end+1) = param("products.version", "<item>" + versionOfMatlab() + "</item>");
x(end+1) = param("platforms", "<item>win64</item>");
x(end+1) = param("output", xmlEscape(outDir));
x(end+1) = param("guid", guid());
if ~isempty(icons)
    x(end+1) = param("icon", xmlEscape(icons(1)));      % the largest
    x(end+1) = param("icons", strjoin( ...
        "<file>" + arrayfun(@xmlEscape, icons) + "</file>", ""));
    x(end+1) = "    <unset>";
    x(end+1) = "      <param.company />";
    x(end+1) = "      <param.screenshot />";
    x(end+1) = "    </unset>";
else
    x(end+1) = "    <unset>";
    x(end+1) = "      <param.company />";
    x(end+1) = "      <param.icon />";
    x(end+1) = "      <param.icons />";
    x(end+1) = "      <param.screenshot />";
    x(end+1) = "    </unset>";
end
x(end+1) = "    <fileset.main>";
x(end+1) = "      <file>" + xmlEscape(main) + "</file>";
x(end+1) = "    </fileset.main>";
x(end+1) = "    <fileset.depfun />";
x(end+1) = "    <fileset.resources>";
for f = files
    x(end+1) = "      <file>" + xmlEscape(f) + "</file>"; %#ok<AGROW>
end
x(end+1) = "    </fileset.resources>";
x(end+1) = "    <fileset.package />";
x(end+1) = "    <build-deliverables>";
x(end+1) = "      <file location=""" + xmlEscape(outDir) + """ " + ...
    "name=""RamanSuite.mlappinstall"" optional=""false"">" + ...
    xmlEscape(fullfile(outDir, "RamanSuite.mlappinstall")) + "</file>";
x(end+1) = "    </build-deliverables>";
x(end+1) = "    <workflow />";
x(end+1) = "    <matlab>";
x(end+1) = "      <root>" + xmlEscape(string(matlabroot)) + "</root>";
x(end+1) = "      <Arch>" + string(computer("arch")) + "</Arch>";
x(end+1) = "    </matlab>";
x(end+1) = "    <platform>";
x(end+1) = "      <unix>false</unix><mac>false</mac><windows>true</windows>";
x(end+1) = "      <win2k>false</win2k><win32>false</win32><win64>true</win64>";
x(end+1) = "      <linux>false</linux><solaris>false</solaris>";
x(end+1) = "      <osver>10.0</osver><os32>false</os32><os64>true</os64>";
x(end+1) = "      <arch>win64</arch><matlab>true</matlab>";
x(end+1) = "    </platform>";
x(end+1) = "  </configuration>";
x(end+1) = "</deployment-project>";


fid = fopen(prj, "w");
if fid < 0, error("raman:build:cannotWrite", "Cannot write %s", prj); end
closer = onCleanup(@() fclose(fid));
fprintf(fid, "%s\n", "<?xml version=""1.0"" encoding=""UTF-8""?>");
fprintf(fid, "%s\n", x);
end

function s = param(name, value)
if strlength(value) == 0
    s = "    <param." + name + " />";
else
    s = "    <param." + name + ">" + value + "</param." + name + ">";
end
end

function s = xmlEscape(s)
s = string(s);
s = replace(s, "&", "&amp;");
s = replace(s, "<", "&lt;");
s = replace(s, ">", "&gt;");
s = replace(s, """", "&quot;");
end

function s = versionOfMatlab()
%VERSIONOFMATLAB  The numeric version the .prj records: "24.2", not "R2024b".
p = split(string(version), ".");
s = p(1) + "." + p(2);
end

function g = guid()
%GUID  A stable identifier for the app, so that installing a later version
%   replaces this one rather than sitting beside it.
g = "6f3b1c2a-9d47-4e18-badc-1a5f7c0e2d93";
end

function d = description()
d = "Six stages: read a folder of spectra and what their filenames say " + ...
    "about them; correct them (dark, wavenumber calibration against a " + ...
    "fitted standard, instrument response, the Bose thermal factor, " + ...
    "normalisation), each step writing its own folder; fit a model built " + ...
    "from a library of lineshapes, or from a formula you type; follow every " + ...
    "peak across the series with quality flags; fit the temperature " + ...
    "dependence; and export publication figures with the numbers behind " + ...
    "them. Everything lands in a project folder in a fixed structure, with " + ...
    "a record beside every folder of data saying what produced it.";
end

% =========================================================================
function src = protectedCopy(root, stage)
%PROTECTEDCOPY  What the app needs to run, and nothing else, P-coded.
%   Copies the code, the help, the icons and logos, and the empty folders
%   the app writes to; leaves out tests, build tools, the changelog, the
%   README, startup.m and the user guide's source. Every .m becomes a .p
%   (P-code: runs the same, cannot be read) except the short launcher,
%   which an app's entry point has to be.
if isfolder(stage), rmdir(stage, "s"); end
mkdir(stage);
copyfile(fullfile(root, "+raman"), fullfile(stage, "+raman"));
copyfile(fullfile(root, "resources"), fullfile(stage, "resources"));
copyfile(fullfile(root, "help"), fullfile(stage, "help"));
guideSrc = fullfile(stage, "help", "RamanSuite_User_Guide.m");
if isfile(guideSrc), delete(guideSrc); end
mkdir(fullfile(stage, "app"));
copyfile(fullfile(root, "app", "RamanSuiteLauncher.m"), fullfile(stage, "app"));
for f = ["RamanSuite.m" "ramanSuiteOnPath.m" "RamanApp.m"]
    copyfile(fullfile(root, f), stage);
end
for d = ["userlib" "presets"], mkdir(fullfile(stage, d)); end
% Not needed to run, and source in disguise: the guide's writer.
g = fullfile(stage, "+raman", "+app", "private", "buildGuide.m");
if isfile(g), delete(g); end
% P-code everything but the launcher, then remove the readable .m files.
L = dir(fullfile(stage, "**", "*.m"));
% By full path and -inplace: a bare name would find MATLAB's own file of
% that name (get, normalize, Model ...) and write the wrong one, elsewhere.
for k = 1:numel(L)
    if L(k).name == "RamanSuiteLauncher.m", continue, end
    f = fullfile(L(k).folder, L(k).name);
    pcode(f, "-inplace");
    delete(f);
end
n = numel(dir(fullfile(stage, "**", "*.p")));
fprintf("  protected copy: %d files P-coded, no source left but the launcher\n", n);
src = stage;
end
