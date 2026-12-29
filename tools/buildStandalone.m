function out = buildStandalone(opts)
%BUILDSTANDALONE  RamanSuite as a program of its own, and its installer.
%
%   buildStandalone() compiles RamanSuite for the computer it is run on and
%   packages an installer that carries the MATLAB Runtime with it, so the
%   computers it is installed on need no MATLAB at all:
%
%       Windows   RamanSuite.exe       RamanSuite_Installer_win64.exe
%       macOS     RamanSuite.app       RamanSuite_Installer_maca64.app (or maci64)
%       Linux     RamanSuite           RamanSuite_Installer_glnxa64.install
%
%   MATLAB Compiler builds only for the system it runs on, so this is run once
%   on each: the same command, in MATLAB R2024b with MATLAB Compiler, on a
%   Windows PC, a Mac and a Linux machine.
%
%       >> cd RamanSuite/tools
%       >> buildStandalone
%
%   Output goes to RamanSuite/standalone/<platform>/app and .../installer.
%
%   Options
%     Runtime   "installer" (default) puts the MATLAB Runtime inside the
%               installer: large (about 1-2 GB) but installs offline.
%               "web" downloads it during installation: a small installer
%               that needs the internet.
%     Installer true (default) also packages the installer
%     Verbose   show the compiler's output (default false)
%
%   The icon is resources/RamanSuite_icon.png, drawn by makeIcon.
%
%   See also makeIcon, buildApp, compiler.build.standaloneApplication,
%            compiler.package.installer

arguments
    opts.Runtime   (1,1) string {mustBeMember(opts.Runtime, ["custom" "web" "installer"])} = "custom"
    opts.Installer (1,1) logical = true
    opts.Verbose   (1,1) logical = false
    % Who made it, shown by the installer. Left empty, the line is omitted.
    opts.Author    (1,1) string = ""
    opts.Company   (1,1) string = ""
    opts.Email     (1,1) string = ""
    % A MATLAB Runtime installer already downloaded (the .zip from
    % mathworks.com/products/compiler/matlab-runtime.html). Left empty, the
    % one this computer already knows is used; failing that, you are asked
    % to locate one or let it be downloaded.
    opts.RuntimeZip (1,1) string = ""
end
% Unless given here, the credits come from resources/credits.json, the
% same file the About window reads.
cf = fullfile(fileparts(fileparts(mfilename("fullpath"))), "resources", "credits.json");
if isfile(cf)
    cr = jsondecode(fileread(cf));
    names = string.empty(1,0);
    for k = ["Author" "Supervisor"]
        if isfield(cr, k) && strlength(string(cr.(k))) > 0, names(end+1) = string(cr.(k)); end %#ok<AGROW>
    end
    if strlength(opts.Author) == 0 && ~isempty(names), opts.Author = strjoin(names, ", "); end
    if strlength(opts.Company) == 0 && isfield(cr, "Lab"), opts.Company = string(cr.Lab); end
end
% The installer shows two lines under the summary: the description, then
% the author. The names go in the first, the lab, in one line, in the
% second (which is also the publisher Windows lists).
desc = opts.Author;
author = {};
if strlength(opts.Company) > 0
    author = {"AuthorName", char(opts.Company)};
elseif strlength(opts.Author) > 0
    author = {"AuthorName", char(opts.Author)}; desc = "";
end
if strlength(opts.Company) > 0, author = [author {"AuthorCompany", char(opts.Company)}]; end
if strlength(opts.Email) > 0,   author = [author {"AuthorEmail", char(opts.Email)}]; end

root = string(fileparts(fileparts(mfilename("fullpath"))));
if ~isfile(fullfile(root, "RamanSuite.m"))
    error("raman:standalone:notFound", ...
        "buildStandalone expects to sit in RamanSuite/tools; no RamanSuite.m in %s.", root);
end
if license("test", "Compiler") ~= 1
    error("raman:standalone:noCompiler", ...
        "MATLAB Compiler is needed to build the standalone program.");
end

plat = string(computer("arch"));                 % win64, maci64, maca64, glnxa64
% The two kinds of installer build into folders of their own, so both can
% exist side by side (and be built at the same time).
tag = plat; if opts.Runtime ~= "custom", tag = plat + "-" + opts.Runtime; end
outDir = fullfile(root, "standalone", tag);
appDir = fullfile(outDir, "app");
insDir = fullfile(outDir, "installer");
for d = [appDir insDir], if ~isfolder(d), mkdir(d); end, end

icon = fullfile(root, "resources", "RamanSuite_icon.png");
if ~isfile(icon), makeIcon(fullfile(root, "resources")); end
% The installer's own pictures (Raman scattering), in place of the default.
% Drawn afresh each build, so logos dropped into resources/logos appear.
art = fullfile(root, "resources", ["installer_splash.png" "installer_logo.png"]);
makeInstallerArt(fullfile(root, "resources"));

addpath(root);      % the compiler follows the code from here
tok = regexp(fileread(fullfile(root, "RamanApp.m")), ...
    'Version\s*=\s*"([\d.]+)"', "tokens", "once");
ver = "1.0.0"; if ~isempty(tok), ver = string(tok{1}); end
v4 = strjoin([split(ver, ".")' repmat("0", 1, 4 - numel(split(ver, ".")))], ".");

% Everything the program reads at run time: the code, the help, the icons,
% the presets. Tests and build tools stay behind.
files = [ ...
    fullfile(root, "RamanApp.m"), ...
    fullfile(root, "+raman"), ...
    fullfile(root, "userlib"), ...
    fullfile(root, "presets"), ...
    fullfile(root, "resources"), ...
    fullfile(root, "help"), ...
    fullfile(root, "README.md"), ...
    fullfile(root, "docs", "CHANGELOG.md")];
files = files(arrayfun(@(p) isfile(p) || isfolder(p), files));

fprintf("Compiling RamanSuite %s for %s ...\n", ver, plat);
common = {"ExecutableName", "RamanSuite", "ExecutableIcon", char(icon), ...
    "AdditionalFiles", cellstr(files), "OutputDir", char(appDir), ...
    "Verbose", opts.Verbose};
if ispc
    % A Windows program with no console window behind it.
    res = compiler.build.standaloneWindowsApplication(fullfile(root, "RamanSuite.m"), ...
        common{:}, "ExecutableVersion", char(v4));
else
    res = compiler.build.standaloneApplication(fullfile(root, "RamanSuite.m"), common{:});
end
out = struct('app', string(res.Files{1}), 'installer', "", 'runtime', "");
fprintf("  program:   %s\n", out.app);

if opts.Installer
    % Carrying the Runtime needs its installer on this machine: fetched once
    % (a large download), then reused by every later build.
    if opts.Runtime ~= "web"
        useRuntime(opts.RuntimeZip);
    end
    % "custom": the app on its own, beside a Runtime trimmed to what it uses.
    delivery = opts.Runtime; if delivery == "custom", delivery = "none"; end
    fprintf("Packaging the installer (MATLAB Runtime: %s) ...\n", opts.Runtime);
    compiler.package.installer(res, ...
        "OutputDir", char(insDir), ...
        "InstallerName", char("RamanSuite_Installer_" + tag), ...
        "ApplicationName", "RamanSuite", ...
        "Version", char(ver), ...
        "Summary", "Raman analysis tool", ...
        "Description", char(desc), ...
        author{:}, ...
        "InstallerIcon", char(icon), ...
        "InstallerSplash", char(art(1)), ...
        "InstallerLogo", char(art(2)), ...
        "RuntimeDelivery", char(delivery), ...
        "Verbose", opts.Verbose);
    L = dir(fullfile(insDir, "RamanSuite_Installer_*"));
    if ~isempty(L)
        out.installer = string(fullfile(L(1).folder, L(1).name));
        if L(1).isdir
            fprintf("  installer: %s\n", out.installer);
        else
            fprintf("  installer: %s  (%.0f MB)\n", out.installer, L(1).bytes / 2^20);
        end
    end
    if opts.Runtime == "custom"
        % Only the Runtime components RamanSuite uses, not all of them.
        fprintf("Building the MATLAB Runtime with only what RamanSuite uses ...\n");
        compiler.runtime.customInstaller(char("RamanSuite_Runtime_" + plat), res, ...
            "OutputDir", char(insDir), "RuntimeDelivery", "installer");
        R = dir(fullfile(insDir, "RamanSuite_Runtime_*"));
        if ~isempty(R)
            out.runtime = string(fullfile(R(1).folder, R(1).name));
            fprintf("  runtime:   %s  (%.0f MB)\n", out.runtime, R(1).bytes / 2^20);
        end
    end
end
fprintf("Done. Install with the installer; the target needs no MATLAB.\n");
end

% =========================================================================
function useRuntime(zip)
%USERUNTIME  Make sure a MATLAB Runtime installer is at hand for packaging:
%   the one given, the one this computer already knows, one the user locates,
%   or, only if none of those, a fresh download.
known = @() compiler.internal.runtime.utils.getExistingMCRInstallerWithValidation();
use = @(f) compiler.internal.runtime.utils.setInstallerLocation(char(f));
if strlength(zip) > 0
    use(zip);
    fprintf("  MATLAB Runtime installer: %s\n", zip);
    return
end
try
    have = string(known());
catch
    have = "";
end
if strlength(have) > 0
    fprintf("  MATLAB Runtime installer: %s (already here)\n", have);
    return
end
% Asked only when someone is there to answer; a batch build downloads.
if ~batchStartupOptionUsed && usejava("desktop")
    c = questdlg("Packaging needs the MATLAB Runtime installer (a large " + ...
        "download). Do you already have it?", "MATLAB Runtime", ...
        "Locate the file...", "Download it", "Locate the file...");
    if c == "Locate the file..."
        [f, p] = uigetfile({'*.zip', 'MATLAB Runtime installer (*.zip)'}, ...
            "Where is the MATLAB Runtime installer?");
        if ~isequal(f, 0)
            use(fullfile(p, f));
            fprintf("  MATLAB Runtime installer: %s\n", fullfile(p, f));
            return
        end
    elseif isempty(c)
        error("raman:standalone:cancelled", "Cancelled.");
    end
end
fprintf("  downloading the MATLAB Runtime installer (once; several GB) ...\n");
try
    compiler.runtime.download();
catch ME
    error("raman:standalone:noRuntime", "Could not download the MATLAB " + ...
        "Runtime installer (%s). Locate one with RuntimeZip=""...zip"", or build " + ...
        "with Runtime=""web"" for an installer that downloads it while installing.", ...
        ME.message);
end
end
