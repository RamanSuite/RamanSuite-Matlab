classdef Perf
%PERF  How hard RamanSuite drives this machine, one place for all of it.
%
%   Every speed decision in the suite asks this class: how many CPU threads
%   MATLAB may use, whether independent jobs run on a pool of workers, whether
%   large arrays go to the GPU, how many points a drawn line keeps, and whether
%   a hidden tab redraws now or when it is next opened. The settings are kept
%   in MATLAB's preference store, so they follow the user on Windows, macOS
%   and Linux and survive reinstalling the app.
%
%       s = raman.util.Perf.settings()          % the current settings
%       raman.util.Perf.save(s)                 % keep and apply new ones
%       info = raman.util.Perf.detect()         % what this machine has
%       s = raman.util.Perf.preset("low")       % "low" | "balanced" | "high" | "auto"
%       raman.util.Perf.apply()                 % put the settings into effect
%
%   Used by the code that does the work:
%
%       if raman.util.Perf.useWorkers(n), parfor ... else for ... end
%       A = raman.util.Perf.toDevice(A); ...; A = gather(A);
%       [x, y] = raman.util.Perf.decimate(x, y);
%       if raman.util.Perf.settings().DeferHidden ...
%
%   Changing what "low", "balanced" or "high" mean, or adding a setting,
%   is done here and nowhere else.
%
%   See also raman.app.ui.PerformanceDialog

    properties (Constant)
        GROUP = "RamanSuitePerf"
        % A pool only pays for itself above this many independent jobs.
        MIN_PARALLEL_JOBS = 16
        % The GPU only pays for itself above this many array elements;
        % below it, copying to and from the card costs more than it saves.
        GPU_MIN_ELEMENTS = 2e5
    end

    methods (Static)
        % ----------------------------------------------------------------
        %  Settings
        % ----------------------------------------------------------------
        function s = defaults()
            %DEFAULTS  The settings a new install starts with.
            s = struct( ...
                'Preset',      "auto", ...   % auto | low | balanced | high | custom
                'Threads',     0, ...        % CPU threads for maths; 0 = MATLAB's choice
                'Workers',     "off", ...    % off | threads | processes
                'NWorkers',    0, ...        % pool size; 0 = one per core
                'GPU',         "off", ...    % off | auto | on
                'PlotPoints',  4000, ...     % points kept per drawn line; 0 = all
                'DeferHidden', true);        % hidden tabs redraw when opened
        end

        function s = settings(fresh)
            %SETTINGS  The current settings (read once, then remembered).
            arguments, fresh (1,1) logical = false, end
            persistent S
            if isempty(S) || fresh
                S = raman.util.Perf.defaults();
                g = char(raman.util.Perf.GROUP);
                if ispref(g, 'Settings')
                    saved = getpref(g, 'Settings');
                    for f = string(fieldnames(S))'
                        if isfield(saved, f), S.(f) = saved.(f); end
                    end
                else
                    % First run: start from what suits this machine.
                    S = raman.util.Perf.preset("auto");
                end
            end
            s = S;
        end

        function save(s)
            %SAVE  Keep these settings and put them into effect.
            d = raman.util.Perf.defaults();
            for f = string(fieldnames(d))'
                if ~isfield(s, f), s.(f) = d.(f); end
            end
            setpref(char(raman.util.Perf.GROUP), 'Settings', s);
            raman.util.Perf.settings(true);
            raman.util.Perf.apply();
        end

        function s = preset(name, info)
            %PRESET  Ready-made settings. "auto" picks one from the hardware.
            arguments
                name (1,1) string
                info = []
            end
            if isempty(info), info = raman.util.Perf.detect(); end
            if name == "auto"
                name = raman.util.Perf.recommend(info);
                s = raman.util.Perf.preset(name, info);
                s.Preset = "auto";
                return
            end
            s = raman.util.Perf.defaults();
            s.Preset = name;
            switch name
                case "low"
                    % Few cores or little memory: no pool (each process
                    % worker costs hundreds of MB), light plots.
                    s.Workers = "off"; s.GPU = "off"; s.PlotPoints = 1500;
                case "balanced"
                    s.Workers = ternary(info.HasPCT && info.Cores >= 4, "threads", "off");
                    s.GPU = ternary(info.GPUReady, "auto", "off");
                    s.PlotPoints = 4000;
                case "high"
                    s.Workers = ternary(info.HasPCT, "threads", "off");
                    s.GPU = ternary(info.GPUReady, "auto", "off");
                    s.PlotPoints = 0;
                otherwise
                    error("raman:perf:badPreset", ...
                        "Preset must be auto, low, balanced or high; got %s.", name);
            end
        end

        function name = recommend(info)
            %RECOMMEND  Which preset suits a machine.
            ramGB = info.RAMGB;
            if (isfinite(ramGB) && ramGB < 4) || info.Cores <= 2
                name = "low";
            elseif (~isfinite(ramGB) || ramGB >= 16) && info.Cores >= 8
                name = "high";
            else
                name = "balanced";
            end
        end

        function apply()
            %APPLY  Put the settings into effect for this MATLAB session.
            s = raman.util.Perf.settings();
            % 0 hands the choice back to MATLAB, which on a hybrid CPU counts
            % only the performance cores, usually the faster setting.
            try
                if s.Threads <= 0
                    maxNumCompThreads("automatic");
                else
                    maxNumCompThreads(max(1, round(s.Threads)));
                end
            catch
            end
        end

        % ----------------------------------------------------------------
        %  The machine
        % ----------------------------------------------------------------
        function info = detect(opts)
            %DETECT  What this machine has: OS, CPU, cores, memory, GPU.
            %   Asking the OS costs a moment, so it is done once a session.
            %   The GPU is only probed when asked (GPU=true): starting CUDA
            %   takes seconds, which launching the app should never pay.
            arguments
                opts.Fresh (1,1) logical = false
                opts.GPU   (1,1) logical = false
            end
            persistent I
            if ~isempty(I) && ~opts.Fresh && (~opts.GPU || I.GPUProbed)
                info = I; return
            end
            info = struct();
            arch = string(computer("arch"));
            info.Arch = arch;
            if ispc
                info.OS = "Windows";
            elseif ismac
                info.OS = "macOS" + ternary(arch == "maca64", " (Apple silicon)", " (Intel)");
            else
                info.OS = "Linux";
            end
            info.MATLAB = string(version("-release"));
            info.Cores = feature("numcores");
            info.Logical = logicalCores(info.Cores);
            old = maxNumCompThreads("automatic");
            info.AutoThreads = maxNumCompThreads;     % MATLAB's own choice
            maxNumCompThreads(old);
            info.CPU = cpuName();
            info.RAMGB = ramGB();
            info.HasPCT = hasPCT();
            info.GPUProbed = opts.GPU;
            if opts.GPU
                [info.GPUReady, info.GPUName, info.GPUMemGB, info.GPUNote] = gpuInfo(info);
            else
                info.GPUReady = false; info.GPUName = "not checked";
                info.GPUMemGB = NaN; info.GPUNote = "";
            end
            I = info;
        end

        % ----------------------------------------------------------------
        %  Used by the code that does the work
        % ----------------------------------------------------------------
        function tf = useWorkers(nJobs, minJobs)
            %USEWORKERS  Should NJOBS independent jobs run on a pool?
            %   True only when the user allows a pool, the toolbox is there,
            %   and there are enough jobs to be worth it. Starts the pool the
            %   first time it is wanted, so an unused pool costs nothing.
            %   MINJOBS (default MIN_PARALLEL_JOBS) is where the pool starts
            %   to pay: a few slow fits, but hundreds of quick corrections.
            if nargin < 2, minJobs = raman.util.Perf.MIN_PARALLEL_JOBS; end
            tf = false;
            s = raman.util.Perf.settings();
            if s.Workers == "off" || nJobs < minJobs
                return
            end
            % Already inside a worker: never nest pools.
            if hasPCT() && ~isempty(feval("getCurrentTask")), return, end
            tf = ~isempty(raman.util.Perf.pool());
        end

        function p = pool(start)
            %POOL  The pool the settings ask for, started if need be.
            %   Returns [] when there is no toolbox, the setting is "off", or
            %   it could not be started (the reason is printed once).
            arguments, start (1,1) logical = true, end
            persistent warned
            p = [];
            s = raman.util.Perf.settings();
            if s.Workers == "off" || ~hasPCT(), return, end
            want = ternary(s.Workers == "threads", "parallel.ThreadPool", "parallel.ProcessPool");
            p = feval("gcp", "nocreate");
            if ~isempty(p) && ~isa(p, want)
                if ~start, p = []; return, end
                delete(p); p = [];
            end
            if isempty(p) && start
                n = s.NWorkers;
                % Automatic: one per fast core. Each process worker is a
                % whole MATLAB (hundreds of MB), so not one per thread.
                if n <= 0, n = raman.util.Perf.detect().AutoThreads; end
                try
                    if s.Workers == "threads"
                        % A thread pool has a ceiling of its own; asked for
                        % more, it is started at that ceiling instead.
                        try
                            p = feval("parpool", "Threads", n);
                        catch
                            p = feval("parpool", "Threads");
                        end
                    else
                        p = feval("parpool", "Processes", n);
                    end
                catch ME
                    if isempty(warned)
                        warning("raman:perf:noPool", ...
                            "Could not start the worker pool (%s); running serially.", ...
                            ME.message);
                        warned = true;
                    end
                    p = [];
                end
            end
        end

        function A = toDevice(A)
            %TODEVICE  Move A to the GPU if that is allowed and worth it.
            %   The caller gathers the result: B = gather(f(toDevice(A))).
            %   gather is harmless on an ordinary array.
            s = raman.util.Perf.settings();
            if s.GPU == "off", return, end
            if s.GPU == "auto" && numel(A) < raman.util.Perf.GPU_MIN_ELEMENTS, return, end
            if ~raman.util.Perf.detect(GPU=true).GPUReady, return, end
            try, A = feval("gpuArray", A); catch, end
        end

        function [x, y] = decimate(x, y, maxPts)
            %DECIMATE  Fewer points for drawing, keeping every peak.
            %   Splits the line into buckets and keeps each bucket's lowest
            %   and highest point, in order, so a narrow peak or spike drawn
            %   from MAXPTS points looks the same as from all of them. Y may
            %   be a matrix with one column per line. Display only.
            if nargin < 3, maxPts = raman.util.Perf.settings().PlotPoints; end
            n = numel(x);
            if maxPts <= 0 || n <= maxPts, return, end
            nb = max(1, floor(maxPts / 2));
            edges = round(linspace(0, n, nb + 1));
            keep = false(n, 1);
            for b = 1:nb
                i = edges(b)+1 : edges(b+1);
                if isempty(i), continue, end
                [~, lo] = min(y(i, :), [], 1);
                [~, hi] = max(y(i, :), [], 1);
                keep(i([lo hi])) = true;
            end
            keep([1 n]) = true;
            x = x(keep); y = y(keep, :);
        end
    end
end

% =========================================================================
function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end

function tf = hasPCT()
% The standalone program is built without the parallel/GPU package, to keep
% it small, so there it is never available. Every call into that package
% in this file goes through feval by name, which is what keeps the compiler
% from packing it in.
persistent T
if isempty(T)
    T = ~isdeployed && license("test", "Distrib_Computing_Toolbox") && ...
        ~isempty(ver("parallel"));
end
tf = T;
end

function n = logicalCores(physical)
n = physical;
try
    if ispc
        v = str2double(getenv("NUMBER_OF_PROCESSORS"));
    elseif ismac
        [st, o] = system("sysctl -n hw.logicalcpu"); v = str2double(o) * (st == 0);
    else
        [st, o] = system("nproc"); v = str2double(o) * (st == 0);
    end
    if isfinite(v) && v >= physical, n = v; end
catch
end
end

function name = cpuName()
name = "unknown";
try
    if ispc
        name = string(winqueryreg("HKEY_LOCAL_MACHINE", ...
            'HARDWARE\DESCRIPTION\System\CentralProcessor\0', 'ProcessorNameString'));
    elseif ismac
        [st, o] = system("sysctl -n machdep.cpu.brand_string");
        if st == 0, name = string(strtrim(o)); end
    else
        t = fileread("/proc/cpuinfo");
        m = regexp(t, "model name\s*:\s*([^\n]+)", "tokens", "once");
        if ~isempty(m), name = string(strtrim(m{1})); end
    end
catch
end
name = strtrim(regexprep(name, "\s+", " "));
end

function g = ramGB()
g = NaN;
try
    if ispc
        [~, sys] = memory();
        g = sys.PhysicalMemory.Total / 2^30;
    elseif ismac
        [st, o] = system("sysctl -n hw.memsize");
        if st == 0, g = str2double(o) / 2^30; end
    else
        t = fileread("/proc/meminfo");
        m = regexp(t, "MemTotal:\s*(\d+)", "tokens", "once");
        if ~isempty(m), g = str2double(m{1}) / 2^20; end
    end
catch
end
end

function [ok, name, memGB, note] = gpuInfo(info)
ok = false; name = "none"; memGB = NaN; note = "";
if startsWith(info.OS, "macOS")
    note = "MATLAB computes on NVIDIA (CUDA) GPUs only, which macOS does not have.";
    return
end
if ~info.HasPCT
    note = "GPU computing needs the Parallel Computing Toolbox.";
    return
end
try
    if feval("canUseGPU")
        d = feval("gpuDevice");
        ok = true; name = string(d.Name); memGB = d.TotalMemory / 2^30;
    else
        note = "No supported NVIDIA GPU (or driver) found.";
    end
catch ME
    note = "GPU not usable: " + string(ME.message);
end
end
