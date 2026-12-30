function written = exportPortable(root, opts)
%EXPORTPORTABLE  Write a project's .mat files as JSON that RamanSuite 2 reads.
%
%   files = raman.project.exportPortable(ROOT) finds every .mat file the app
%   saves in project ROOT: the fits, the final fits, the snapshots, the
%   branches of the fit tree and the recovery backup, and writes each as a
%   .json file beside it, with the same name. Every variable in the .mat
%   becomes one entry of the JSON object, encoded by raman.project.toPortable,
%   so the numbers are exact.
%
%   The .mat files are left as they are; the project still opens in RamanSuite.
%   Run it again after more work in RamanSuite to bring the JSON up to date.
%
%   Options
%     Overwrite  rewrite a .json that is newer than its .mat (default false)
%
%   See also raman.project.toPortable

arguments
    root (1,1) string
    opts.Overwrite (1,1) logical = false
end
if ~isfolder(root)
    error("raman:project:noRoot", "No project folder at %s.", root);
end
names = ["fits.mat" "final_fits.mat" "snapshots.mat" "branch.mat" "tree_choice.mat" ...
    "recovery.mat" "recovery_previous.mat"];
d = dir(fullfile(root, "**", "*.mat"));
d = d(ismember(string({d.name}), names));
written = strings(1, 0);
for k = 1:numel(d)
    src = fullfile(d(k).folder, d(k).name);
    [~, base] = fileparts(d(k).name);
    dst = fullfile(d(k).folder, base + ".json");
    if isfile(dst) && ~opts.Overwrite
        j = dir(dst);
        if j.datenum >= d(k).datenum, continue, end
    end
    S = load(src);
    out = struct('x_format', "ramansuite-portable", 'x_version', 1, ...
        'x_source', string(d(k).name), ...
        'x_written', string(datetime("now"), "yyyy-MM-dd'T'HH:mm:ss"), ...
        'x_writer', "RamanSuite " + appVersion());
    f = fieldnames(S);
    for i = 1:numel(f)
        out.(f{i}) = raman.project.toPortable(S.(f{i}));
    end
    fid = fopen(dst, "w", "n", "UTF-8");
    if fid < 0
        error("raman:project:cannotWrite", "Cannot write %s.", dst);
    end
    fprintf(fid, "%s", jsonencode(out));
    fclose(fid);
    written(end+1) = string(dst); %#ok<AGROW>
end
end

function v = appVersion()
v = "0.1.1";
try
    c = jsondecode(fileread(fullfile(fileparts(fileparts(fileparts( ...
        mfilename("fullpath")))), "resources", "version.json")));
    if isfield(c, "Version"), v = string(c.Version); end
catch
end
end
