function files = export(target, file, opts)
%EXPORT  Save a figure together with the numbers behind it.
%
%   files = raman.figures.export(ax, "out/Fig3_softening", Data=d)
%
%   Writes the image (PNG and PDF by default), the data table as CSV, and a
%   small text file recording what produced it. The data file is not a
%   courtesy: a figure whose numbers cannot be recovered is not reproducible,
%   and a year later it is the CSV, not the PNG, that answers the question.
%
%   Options
%     Data        a table, or a struct of tables, written as CSV alongside
%     Formats     ["png" "pdf"] by default; also "tif", "eps", "svg", "fig"
%     Resolution  600 dpi (1200 for the figures in this project's final set)
%     Size        [width height] in inches, applied before export
%     Notes       free text added to the provenance file
%     Overwrite   true (default). False errors rather than replacing a file
%
%   Example
%       [ax, d] = raman.figures.waterfall(S, Range=[240 450]);
%       raman.figures.export(ax, "Figures/Fig1_waterfall", Data=d, ...
%                            Resolution=1200, Size=[6 4.5]);
%
%   See also raman.figures.waterfall, raman.figures.trendPanel

arguments
    target
    file (1,1) string
    opts.Data = []
    opts.Formats (1,:) string = ["png" "pdf"]
    opts.Resolution (1,1) double = 600
    opts.Size (1,:) double = []
    opts.Notes (1,1) string = ""
    opts.Overwrite (1,1) logical = true
end

% ---- what are we exporting ---------------------------------------------
if isa(target, "matlab.ui.Figure") || isa(target, "matlab.graphics.figure.Figure")
    fig = target; ax = findall(fig, Type="axes");
elseif isgraphics(target)
    ax = target; fig = ancestor(target(1), "figure");
else
    error("raman:figures:badTarget", ...
        "export takes an axes or a figure; got a %s.", class(target));
end
if isempty(fig) || ~isgraphics(fig)
    error("raman:figures:noFigure", "That graphics object has no figure.");
end
[folder, base] = fileparts(file);
if strlength(folder) == 0, folder = "."; end
if ~isfolder(folder), mkdir(folder); end
base = string(base);

% ---- size ---------------------------------------------------------------
if ~isempty(opts.Size)
    if numel(opts.Size) ~= 2
        error("raman:figures:badSize", "Size must be [width height] in inches.");
    end
    try
        fig.Units = "inches";
        p = fig.Position;
        fig.Position = [p(1) p(2) opts.Size(1) opts.Size(2)];
    catch
        warning("raman:figures:cannotResize", ...
            "Could not resize this figure (it may be a uifigure in a layout).");
    end
end

files = strings(1,0);

% ---- image --------------------------------------------------------------
for fmt = opts.Formats
    out = fullfile(folder, base + "." + fmt);
    if ~opts.Overwrite && isfile(out)
        error("raman:figures:exists", ...
            "%s already exists and Overwrite is false.", out);
    end
    try
        if fmt == "fig"
            % From a clean copy: the window drawn in can hold listeners and
            % handles that lead back to the application, and savefig would
            % try to write all of that (it once took MATLAB down). Only what
            % is drawn goes into the file.
            clean = figure(Visible="off", Color=fig.Color, Units=fig.Units, ...
                Position=fig.Position);
            raman.app.ui.Theme.claim(clean, "light");
            cleanup = onCleanup(@() delete(clean));
            copyobj(fig.Children, clean);
            savefig(clean, char(out));
            clear cleanup
        else
            % Export the whole figure: the legend and colorbar live there,
            % not on the axes, and cropping to the axes loses them.
            exportgraphics(fig, out, ...
                Resolution=opts.Resolution, BackgroundColor="white");
        end
        files(end+1) = string(out); %#ok<AGROW>
    catch ME
        warning("raman:figures:exportFailed", ...
            "Could not write %s: %s", out, ME.message);
    end
end

% ---- the numbers --------------------------------------------------------
written = writeData(opts.Data, folder, base);
files = [files, written];

% ---- provenance ---------------------------------------------------------
prov = fullfile(folder, base + "_about.txt");
fid = fopen(prov, "w");
if fid > 0
    closer = onCleanup(@() fclose(fid));
    fprintf(fid, "%s\n", base);
    fprintf(fid, "written %s by RamanSuite\n", ...
        string(datetime("now"), "yyyy-MM-dd HH:mm:ss"));
    if strlength(opts.Notes) > 0
        fprintf(fid, "\n%s\n", opts.Notes);
    end
    if istable(opts.Data) && ~isempty(opts.Data.Properties.UserData)
        fprintf(fid, "\nfit constants\n");
        u = opts.Data.Properties.UserData;
        if isstruct(u)
            f = fieldnames(u);
            for i = 1:numel(f)
                v = u.(f{i});
                if isnumeric(v) && isscalar(v)
                    fprintf(fid, "  %-14s %.8g\n", f{i}, v);
                elseif isnumeric(v)
                    fprintf(fid, "  %-14s [%s]\n", f{i}, ...
                        strjoin(compose("%.6g", v(:)'), " "));
                end
            end
        end
    end
    fprintf(fid, "\nfiles\n");
    for f = files, fprintf(fid, "  %s\n", f); end
    clear closer
    files(end+1) = string(prov);
end
end

% =========================================================================
function files = writeData(D, folder, base)
files = strings(1,0);
if isempty(D), return, end
if istable(D)
    out = fullfile(folder, base + "_data.csv");
    writetable(D, out);
    files(end+1) = string(out);
elseif isstruct(D)
    f = fieldnames(D);
    for i = 1:numel(f)
        v = D.(f{i});
        if ~istable(v), continue, end
        out = fullfile(folder, base + "_" + f{i} + ".csv");
        writetable(v, out);
        files(end+1) = string(out); %#ok<AGROW>
    end
else
    warning("raman:figures:badData", ...
        "Data must be a table or a struct of tables; got a %s. Nothing " + ...
        "was written beside the image.", class(D));
end
end
