function pdf = makeGuide()
%MAKEGUIDE  Write help/RamanSuite_User_Guide.pdf from the help pages.
%
%   Help > User guide (PDF) opens it. The guide is the help itself: a cover,
%   the contents, every page with its pictures, so run this after editing
%   the help (and makeHelpImages after changing the interface).
%
%   See also raman.app.ui.HelpWindow.writeGuide, makeHelpImages
root = fileparts(fileparts(mfilename("fullpath")));
addpath(root);
pdf = raman.app.ui.HelpWindow.writeGuide();
fprintf("  %s\n", pdf);
end
