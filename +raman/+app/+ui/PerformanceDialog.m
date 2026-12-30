classdef PerformanceDialog < handle
%PERFORMANCEDIALOG  Hardware & speed: what this machine has, and how hard
%   RamanSuite may drive it.
%
%       raman.app.ui.PerformanceDialog(app)
%
%   The top card says what was found (OS, processor, cores, memory, GPU).
%   A preset fills in everything below it; Low-spec, Balanced, High-end,
%   or Auto, which picks one from the hardware, and every setting can then
%   be changed by hand. Save keeps the settings for every later session.
%
%   This window only shows and edits the settings; what they mean, and the
%   code that obeys them, live in raman.util.Perf.
%
%   See also raman.util.Perf

    properties
        App
        Fig
        Info                    % raman.util.Perf.detect()
        C = struct()            % the controls
    end

    properties (Constant)
        PLOT_ITEMS = {'All points (sharpest)', '8000 per line', ...
                      '4000 per line', '1500 per line (fastest)'}
        PLOT_DATA  = {0, 8000, 4000, 1500}
    end

    methods
        function obj = PerformanceDialog(app)
            obj.App = app;
            obj.Info = raman.util.Perf.detect();
            obj.build();
            obj.show(raman.util.Perf.settings());
        end

        function build(obj)
            th = raman.app.ui.Theme.colors();
            f = obj.App.own(raman.app.ui.window(Name="Hardware & speed", ...
                Position=RamanApp.fitToScreen([660 860])));
            movegui(f, "center");
            obj.Fig = f;
            g = uigridlayout(f, [6 1], RowSpacing=10, Padding=[14 12 14 12]);
            g.RowHeight = {'fit', 'fit', 'fit', 'fit', '1x', 34};
            muted = [0.38 0.41 0.48];

            % ---- this machine ------------------------------------------
            p = uipanel(g, Title="This machine", FontWeight="bold", ...
                BackgroundColor=[1 1 1]);
            m = uigridlayout(p, [4 4], RowSpacing=4, ColumnSpacing=10, ...
                BackgroundColor=[1 1 1]);
            m.RowHeight = repmat({20}, 1, 4);
            m.ColumnWidth = {'fit', '1x', 'fit', 'fit'};
            obj.C.hw = struct();
            names = ["System" "Processor" "Memory" "GPU"];
            for k = 1:numel(names)
                l = uilabel(m, Text=names(k), FontColor=muted);
                l.Layout.Row = k; l.Layout.Column = 1;
                v = uilabel(m, Text="", WordWrap="off");
                v.Layout.Row = k; v.Layout.Column = [2 3];
                obj.C.hw.(names(k)) = v;
            end
            b = uibutton(m, Text="Check GPU", ...
                Tooltip="Look for a usable NVIDIA GPU (takes a few seconds)", ...
                ButtonPushedFcn=@(~,~) obj.probeGPU());
            b.Layout.Row = 4; b.Layout.Column = 4;
            obj.C.gpuBtn = b;

            % ---- preset ------------------------------------------------
            p = uipanel(g, Title="Preset", FontWeight="bold", BackgroundColor=[1 1 1]);
            m = uigridlayout(p, [2 2], RowSpacing=4, ColumnSpacing=10, ...
                BackgroundColor=[1 1 1]);
            m.RowHeight = {26, 'fit'}; m.ColumnWidth = {220, '1x'};
            rec = raman.util.Perf.recommend(obj.Info);
            obj.C.preset = uidropdown(m, ...
                Items={char("Auto (" + presetName(rec) + " for this machine)"), ...
                       'Low-spec', 'Balanced', 'High-end', 'Custom'}, ...
                ItemsData={'auto', 'low', 'balanced', 'high', 'custom'}, ...
                ValueChangedFcn=@(~,~) obj.onPreset());
            obj.C.presetNote = uilabel(m, Text="", FontColor=muted, WordWrap="on");
            l = uilabel(m, Text="Low-spec suits ≤ 2 cores or < 4 GB memory: " + ...
                "no worker pool, light plots. High-end uses all fast cores, a " + ...
                "worker pool and full-detail plots.", WordWrap="on", FontColor=muted);
            l.Layout.Row = 2; l.Layout.Column = [1 2];
            raman.app.ui.Theme.quiet(l, obj.C.preset);

            % ---- processor ---------------------------------------------
            p = uipanel(g, Title="Processor", FontWeight="bold", BackgroundColor=[1 1 1]);
            m = uigridlayout(p, [3 4], RowSpacing=6, ColumnSpacing=10, ...
                BackgroundColor=[1 1 1]);
            m.RowHeight = {26, 26, 'fit'}; m.ColumnWidth = {150, 120, 'fit', '1x'};
            uilabel(m, Text="Maths threads");
            obj.C.threads = uispinner(m, Limits=[1 max(1, obj.Info.Logical)], ...
                Step=1, Value=obj.Info.AutoThreads, ValueChangedFcn=@(~,~) obj.custom(), ...
                Tooltip="How many CPU threads MATLAB's own maths may use");
            obj.C.allCores = uicheckbox(m, Text="automatic", Value=true, ...
                Tooltip=sprintf("MATLAB's own choice: %d here. On a CPU with " + ...
                    "performance and efficiency cores it counts only the fast ones.", ...
                    obj.Info.AutoThreads), ...
                ValueChangedFcn=@(~,~) obj.custom());
            uilabel(m, Text=sprintf("automatic = %d of %d cores", obj.Info.AutoThreads, ...
                obj.Info.Cores), FontColor=muted);
            uilabel(m, Text="Worker pool");
            obj.C.workers = uidropdown(m, Items={'Off', 'Threads', 'Processes'}, ...
                ItemsData={'off', 'threads', 'processes'}, ...
                ValueChangedFcn=@(~,~) obj.custom(), ...
                Tooltip="Threads: light and quick to start. Processes: " + ...
                        "separate MATLABs, more memory, start slowly");
            uilabel(m, Text="workers");
            obj.C.nWorkers = uidropdown(m, ValueChangedFcn=@(~,~) obj.custom());
            n = max(1, obj.Info.Cores);
            obj.C.nWorkers.Items = [{'automatic'}, cellstr(string(1:n))];
            obj.C.nWorkers.ItemsData = num2cell(0:n);
            obj.C.poolNote = uilabel(m, Text="", FontColor=muted, WordWrap="on");
            obj.C.poolNote.Layout.Row = 3; obj.C.poolNote.Layout.Column = [1 4];

            % ---- GPU and display ---------------------------------------
            p = uipanel(g, Title="GPU and display", FontWeight="bold", ...
                BackgroundColor=[1 1 1]);
            m = uigridlayout(p, [4 2], RowSpacing=6, ColumnSpacing=10, ...
                BackgroundColor=[1 1 1]);
            m.RowHeight = {26, 'fit', 26, 26}; m.ColumnWidth = {150, '1x'};
            uilabel(m, Text="GPU");
            obj.C.gpu = uidropdown(m, ...
                Items={'Off', 'Auto (large data sets only)', 'Always'}, ...
                ItemsData={'off', 'auto', 'on'}, ValueChangedFcn=@(~,~) obj.custom());
            obj.C.gpuNote = uilabel(m, Text="", FontColor=muted, WordWrap="on");
            obj.C.gpuNote.Layout.Column = [1 2];
            uilabel(m, Text="Plot detail");
            obj.C.plot = uidropdown(m, Items=obj.PLOT_ITEMS, ItemsData=obj.PLOT_DATA, ...
                ValueChangedFcn=@(~,~) obj.custom(), ...
                Tooltip="Lines are thinned for drawing only, keeping every " + ...
                        "peak's top and bottom; the data are never changed");
            obj.C.defer = uicheckbox(m, Text="Hidden tabs redraw only when opened", ...
                ValueChangedFcn=@(~,~) obj.custom(), ...
                Tooltip="Loading or fitting does not redraw tabs you are not " + ...
                        "looking at; they catch up the moment you open them");
            obj.C.defer.Layout.Column = [1 2];

            % ---- where each is used ------------------------------------
            % One row per setting: what it is, and where it makes a difference.
            p = uipanel(g, Title="Where each setting is used", FontWeight="bold", ...
                BackgroundColor=[1 1 1]);
            use = [ ...
                "Maths threads", "Every calculation: fits, corrections, smoothing."; ...
                "Worker pool",   "Fit all of 16 or more spectra with Seed = model or data " + ...
                                 "(Seed = previous starts each fit from the last, so it " + ...
                                 "runs in order).  Restarts of 8 or more.  Corrections " + ...
                                 "of 200 or more spectra."; ...
                "",              "A thread pool starts in 1-2 s; a process pool in about 30 s " + ...
                                 "and uses much more memory."; ...
                "GPU",           "Bose correction of large sets.  One spectrum is too small " + ...
                                 "to gain from it."; ...
                "Plot detail",   "Every plot.  Lines are thinned for drawing only; each " + ...
                                 "peak's top is always kept."; ...
                "Hidden tabs",   "A tab you are not looking at catches up when you open it."];
            m = uigridlayout(p, [size(use,1) 2], RowSpacing=5, ColumnSpacing=12, ...
                BackgroundColor=[1 1 1], Scrollable="on");
            m.RowHeight = repmat({'fit'}, 1, size(use,1));
            m.ColumnWidth = {110, '1x'};
            for k = 1:size(use,1)
                uilabel(m, Text=use(k,1), FontWeight="bold", VerticalAlignment="top", ...
                    FontColor=[0.20 0.28 0.42]);
                c = muted; if strlength(use(k,1)) == 0, c = [0.50 0.53 0.60]; end
                uilabel(m, Text=use(k,2), WordWrap="on", VerticalAlignment="top", ...
                    FontColor=c);
            end
            % Off the page: each row goes to its own control's tooltip.
            tipTo = {obj.C.threads, obj.C.workers, obj.C.workers, obj.C.gpu, ...
                     obj.C.plot, obj.C.defer};
            for k = 1:size(use,1)
                t = string(tipTo{k}.Tooltip);
                if strlength(t) > 0, t = t + newline; end
                tipTo{k}.Tooltip = t + "Used for: " + use(k,2);
            end
            p.Visible = "off";
            raman.app.ui.Theme.setRow(g, 5, 0);
            f.Position(4) = min(f.Position(4), 600);
            movegui(f, "center");

            % ---- buttons -----------------------------------------------
            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=8);
            b.ColumnWidth = {'1x', 120, 120};
            uibutton(b, Text="Use recommended", ...
                ButtonPushedFcn=@(~,~) obj.show(raman.util.Perf.preset("auto", obj.Info)));
            uibutton(b, Text="Save", FontWeight="bold", BackgroundColor=th.Accent, ...
                FontColor=[1 1 1], ButtonPushedFcn=@(~,~) obj.save());
            uibutton(b, Text="Cancel", ButtonPushedFcn=@(~,~) delete(obj.Fig));
            obj.C.grid = g;
            % Measured once the window has laid itself out.
            % A few looks, until the layout has settled and there is
            % something to trim.
            t = timer(StartDelay=0.4, Period=0.4, TasksToExecute=8, ...
                ExecutionMode="fixedSpacing", ...
                TimerFcn=@(src,~) tryFit(src), StopFcn=@(src,~) delete(src));
            start(t);
            function tryFit(src)
                try
                    if obj.fitHeight(), stop(src); end
                catch
                    stop(src);
                end
            end
        end

        function done = fitHeight(obj)
            %FITHEIGHT  The window as tall as what it holds: no empty band at
            %   the bottom. Measured once laid out, so it holds at any
            %   screen scaling; the top edge stays where it was.
            done = true;
            if ~isvalid(obj), return, end
            g = obj.C.grid; f = obj.Fig;
            if ~isgraphics(g) || ~isgraphics(f), return, end
            done = false;
            drawnow
            % The rows are laid out from the top. What they need: the span
            % of the panels as drawn, one more gap, the row of buttons (34)
            % and the margins, all read off one layout, so they agree.
            k = findobj(g.Children, "flat", "Type", "uipanel", "Visible", "on");
            if isempty(k), return, end
            pos = vertcat(k.Position);
            if any(pos(:, 4) < 20), return, end          % not laid out yet
            [~, o] = sort(pos(:, 2), "descend"); pos = pos(o, :);
            topMost = pos(1, 2) + pos(1, 4);
            gaps = pos(1:end-1, 2) - (pos(2:end, 2) + pos(2:end, 4));
            gap = 8; if ~isempty(gaps), gap = median(gaps); end
            topPad = f.Position(4) - topMost;
            need = round((topMost - pos(end, 2)) + gap + 34 + topPad + g.Padding(2));
            if need < 300, return, end
            done = abs(need - f.Position(4)) < 3;
            if done, return, end
            top = f.Position(2) + f.Position(4);
            f.Position(4) = need;
            f.Position(2) = top - need;
        end

        function show(obj, s)
            %SHOW  Put settings S into the controls.
            I = obj.Info;
            obj.C.hw.System.Text = sprintf("%s  ·  MATLAB %s", I.OS, I.MATLAB);
            obj.C.hw.Processor.Text = sprintf("%s  ·  %d cores, %d threads", ...
                I.CPU, I.Cores, I.Logical);
            if isfinite(I.RAMGB)
                obj.C.hw.Memory.Text = sprintf("%.1f GB", I.RAMGB);
            else
                obj.C.hw.Memory.Text = "unknown";
            end
            obj.showGPU();

            obj.C.preset.Value = char(s.Preset);
            obj.C.allCores.Value = s.Threads <= 0;
            obj.C.threads.Value = min(max(1, ternary(s.Threads > 0, s.Threads, I.AutoThreads)), ...
                obj.C.threads.Limits(2));
            obj.C.workers.Value = char(s.Workers);
            obj.C.nWorkers.Value = min(s.NWorkers, numel(obj.C.nWorkers.ItemsData) - 1);
            obj.C.gpu.Value = char(s.GPU);
            [~, k] = min(abs(cell2mat(obj.PLOT_DATA) - s.PlotPoints));
            obj.C.plot.Value = obj.PLOT_DATA{k};
            obj.C.defer.Value = s.DeferHidden;
            obj.sync();
        end

        function s = current(obj)
            %CURRENT  The settings the controls now say.
            s = raman.util.Perf.defaults();
            s.Preset = string(obj.C.preset.Value);
            s.Threads = ternary(obj.C.allCores.Value, 0, obj.C.threads.Value);
            s.Workers = string(obj.C.workers.Value);
            s.NWorkers = obj.C.nWorkers.Value;
            s.GPU = string(obj.C.gpu.Value);
            s.PlotPoints = obj.C.plot.Value;
            s.DeferHidden = obj.C.defer.Value;
        end

        function onPreset(obj)
            v = string(obj.C.preset.Value);
            if v == "custom", obj.sync(); return, end
            obj.show(raman.util.Perf.preset(v, obj.Info));
        end

        function custom(obj)
            %CUSTOM  Any change by hand makes the settings your own.
            obj.C.preset.Value = 'custom';
            obj.sync();
        end

        function sync(obj)
            %SYNC  Enable what this machine can do, and say what each means.
            I = obj.Info;
            on = @(tf) matlab.lang.OnOffSwitchState(tf);
            obj.C.threads.Enable = on(~obj.C.allCores.Value);
            obj.C.workers.Enable = on(I.HasPCT);
            obj.C.nWorkers.Enable = on(I.HasPCT && obj.C.workers.Value ~= "off");
            if isdeployed
                obj.C.poolNote.Text = "The standalone program runs on the CPU " + ...
                    "threads above; the worker pool and the GPU are in the MATLAB " + ...
                    "version only, which keeps this one small.";
            elseif ~I.HasPCT
                obj.C.poolNote.Text = "A worker pool needs the Parallel Computing " + ...
                    "Toolbox, which is not installed; everything runs on one core " + ...
                    "with the maths threads above.";
            else
                p = feval("gcp", "nocreate");
                state = "No pool running";
                if ~isempty(p), state = sprintf("A pool of %d is running", p.NumWorkers); end
                obj.C.poolNote.Text = state;
                obj.C.poolNote.Tooltip = "A pool is started the first time it is " + ...
                    "needed, never at launch.";
            end
            obj.C.gpu.Enable = on(~startsWith(I.OS, "macOS") && I.HasPCT);
            switch string(obj.C.preset.Value)
                case "auto",     t = "From this machine";
                case "custom",   t = "Custom";
                otherwise,       t = "";
            end
            obj.C.presetNote.Text = t;
        end

        function showGPU(obj)
            I = obj.Info;
            if I.GPUProbed && I.GPUReady
                obj.C.hw.GPU.Text = sprintf("%s  ·  %.1f GB", I.GPUName, I.GPUMemGB);
            elseif I.GPUProbed
                obj.C.hw.GPU.Text = "none usable";
            else
                obj.C.hw.GPU.Text = "not checked yet";
            end
            % Only a problem with the GPU is worth a line; why a GPU helps
            % little on one spectrum is the dropdown's tooltip.
            obj.C.gpuNote.Text = I.GPUNote;
            obj.C.gpu.Tooltip = "A GPU only pays for large sets (maps, long series): " + ...
                "copying one spectrum to the card costs more than it saves.";
            obj.C.gpuBtn.Enable = matlab.lang.OnOffSwitchState(~I.GPUProbed);
        end

        function probeGPU(obj)
            d = uiprogressdlg(obj.Fig, Title="Checking", ...
                Message="Looking for a GPU...", Indeterminate="on");
            obj.Info = raman.util.Perf.detect(GPU=true);
            close(d);
            obj.showGPU();
            obj.sync();
        end

        function save(obj)
            s = obj.current();
            old = raman.util.Perf.settings();
            raman.util.Perf.save(s);
            % A pool the settings no longer want only holds memory.
            p = [];
            if obj.Info.HasPCT, p = feval("gcp", "nocreate"); end
            if ~isempty(p) && (s.Workers == "off" || ...
                    (s.Workers == "threads") ~= isa(p, "parallel.ThreadPool"))
                delete(p);
            end
            delete(obj.Fig);
            if old.PlotPoints ~= s.PlotPoints
                obj.App.Stages.(obj.App.Stage).onShow();
            end
            obj.App.say("Hardware & speed saved: %s, %s, worker pool %s, GPU %s.", ...
                ternary(s.Threads > 0, s.Threads + " threads", "automatic threads"), ...
                ternary(s.PlotPoints > 0, s.PlotPoints + " points per line", "all points"), ...
                s.Workers, s.GPU);
        end
    end
end

function v = ternary(c, a, b)
if c, v = a; else, v = b; end
end

function t = presetName(p)
t = struct('low', "Low-spec", 'balanced', "Balanced", 'high', "High-end").(char(p));
end
