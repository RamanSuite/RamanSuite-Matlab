function out = buildGuide(opts)
%BUILDGUIDE  Write the RamanSuite user guide as a PDF, from the help pages.
%
%   out = buildGuide() writes help/RamanSuite_User_Guide.pdf and returns its
%   path. The Help menu calls this when the PDF is not there yet. The text is
%   the help's own (help/pages), so the guide and the help never differ.
%
%   See also raman.app.ui.HelpWindow.writeGuide, raman.app.Commands

arguments
    opts.OutputDir (1,1) string = ""
end
outDir = opts.OutputDir;
if strlength(outDir) == 0, outDir = fullfile(string(raman.app.Prefs.root()), "help"); end
if ~isfolder(outDir), mkdir(outDir); end
out = raman.app.ui.HelpWindow.writeGuide(fullfile(outDir, "RamanSuite_User_Guide.pdf"));
end
