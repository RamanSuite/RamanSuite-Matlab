function makeStageIcons()
%MAKESTAGEICONS  Colour the design's line icons for the interface.
%
%   The icons are the design set in development-docs/design/icons (24 x 24 SVG strokes in
%   currentColor, from the RamanSuite UI design package). MATLAB draws an SVG
%   without knowing the colour of the control it sits on, so each icon is
%   written into resources/icons once per use:
%
%       <name>.svg        the rail's text colour (an unselected stage)
%       <name>_on.svg     white: the selected stage, a bold (accent) button
%       <name>_ink.svg    the interface's text colour: an ordinary button
%
%   Run again after changing an icon or the theme's colours. The build
%   packages resources/, not design/.
%
%   See also raman.app.ui.Theme.icon, RamanApp

root = fileparts(fileparts(mfilename("fullpath")));
src = fullfile(root, "development-docs", "design", "icons");
out = fullfile(root, "resources", "icons");
if ~isfolder(out), mkdir(out); end
c = raman.app.ui.Theme.colors();
hex = @(rgb) sprintf("#%02X%02X%02X", round(255 * rgb));
%       <name>_tool.svg   the text colour, a heavier stroke and less margin:
%                         an icon-only tool button (a card's header, a
%                         table's bar), where the icon is all there is
variants = struct('suffix', {"", "_on", "_ink", "_tool", "_toolon"}, ...
                  'colour', {hex(c.NavyText), "#FFFFFF", hex(c.Text), hex(c.Text), "#FFFFFF"});
d = dir(fullfile(src, "*.svg"));
raw = fullfile(out, "raw");      % in currentColor, for the HTML lists to colour
if ~isfolder(raw), mkdir(raw); end
for k = 1:numel(d)
    svg = string(fileread(fullfile(d(k).folder, d(k).name)));
    [~, nm] = fileparts(d(k).name);
    copyfile(fullfile(d(k).folder, d(k).name), fullfile(raw, d(k).name));
    for v = variants
        s = replace(svg, "currentColor", v.colour);
        % MATLAB scales an icon to the button's height, so the margin is
        % drawn into the icon itself: the 24-unit glyph in a 32-unit box
        % comes out about 3/4 the size, near the design's 20 px.
        if startsWith(v.suffix, "_tool")
            s = replace(s, "viewBox=""0 0 24 24""", "viewBox=""-1 -1 26 26""");
            s = regexprep(s, "stroke-width=""[\d.]+""", "stroke-width=""2.1""");
        else
            s = replace(s, "viewBox=""0 0 24 24""", "viewBox=""-4 -4 32 32""");
        end
        fid = fopen(fullfile(out, nm + v.suffix + ".svg"), "w");
        fprintf(fid, "%s", s);
        fclose(fid);
    end
end
fprintf("%d icons x %d colours written to %s\n", numel(d), numel(variants), out);
end
