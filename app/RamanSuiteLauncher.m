function app = RamanSuiteLauncher()
%RAMANSUITELAUNCHER  What the Apps tab runs for the installed RamanSuite.
%
%   Not for the command line; use RamanSuite there.
%
%   WHY A SEPARATE FILE, IN ITS OWN FOLDER.  Before launching, the wrapper
%   MATLAB generates for an installed app checks whether the current folder
%   holds a file with the entry point's name, and refuses to start if it does
%   ("Function 'RamanSuite' in the current folder shadows the app entry
%   point"). With RamanSuite.m as the entry point, the app could never be
%   launched while the source folder was the current folder, which, with its
%   startup.m, is where MATLAB opens. Nothing named RamanSuiteLauncher sits in
%   the suite's top folder, so the check has nothing to trip over.
%
%   See also RamanSuite, ramanSuiteOnPath, buildApp

root = fileparts(fileparts(mfilename("fullpath")));
addpath(root);                    % before calling anything that lives there
app = RamanSuite();               % which makes this copy the only one on the path
if nargout == 0, clear app; end
end
