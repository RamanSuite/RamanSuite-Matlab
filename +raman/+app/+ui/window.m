function f = window(varargin)
%WINDOW  A RamanSuite window: UIFIGURE(VARARGIN), as a window of its own.
%
%   f = raman.app.ui.window(Name="Settings", Position=[...])
%
%   From R2025a, while the MATLAB desktop runs, a uifigure is drawn as part
%   of the desktop's own page instead of in a window of its own. RamanSuite's
%   look (Theme.css, Theme.zoomHtml) cannot reach that page, and the window
%   keeps MATLAB's plain controls. A window of its own, as every uifigure
%   was up to R2024b, keeps the look. matlab.ui.internal.uifigureIsolated is
%   MATLAB's own way to ask for one; it is not documented, so where it is
%   missing, or refuses, a plain uifigure is made instead.
%
%   See also uifigure, raman.app.ui.Theme

persistent isolated
if isempty(isolated)
    isolated = ~isempty(which("matlab.ui.internal.uifigureIsolated"));   % EXIST does not see package functions
end
if isolated
    try
        f = matlab.ui.internal.uifigureIsolated(varargin{:});
        return
    catch
        isolated = false;       % not as expected in this release: plain windows from now on
    end
end
f = uifigure(varargin{:});
end
