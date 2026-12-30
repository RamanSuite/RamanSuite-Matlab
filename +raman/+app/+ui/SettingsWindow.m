classdef SettingsWindow < handle
%SETTINGSWINDOW  The application's settings, in one window.
%
%     Appearance      [ Light ]  [ Dark ]  [ System ]          Restart now
%     Saving          Save each stage as it runs   [x]
%                     When output exists           [ Ask me each time  v]
%     This machine    8 maths threads, no worker pool ...   Hardware and speed...
%     Recent projects 3 remembered                          Clear the list
%
%   Everything is the application's, not a project's, and takes effect as
%   it is changed, except the theme, which the open window takes when it
%   restarts (Restart now reopens the same project).
%
%       w = raman.app.ui.SettingsWindow(app);
%       w.chooseTheme("dark")      % what a click on a tile does
%
%   See also raman.app.ui.Theme, raman.app.Prefs, raman.app.ui.PerformanceDialog

    properties
        App
        Fig
        Picker                  % the theme tiles (uihtml)
        Ctrl = struct()
        Started (1,1) string = ""   % the theme the window was built with
    end

    methods
        function obj = SettingsWindow(app)
            obj.App = app;
            obj.Started = raman.app.ui.Theme.resolved();
            obj.build();
        end

        function chooseTheme(obj, m)
            %CHOOSETHEME  Light, Dark or System, remembered at once.
            raman.app.ui.Theme.setMode(m);
            obj.refreshTheme();
        end
    end

    methods (Access = private)
        function build(obj)
            th = raman.app.ui.Theme.colors();
            f = raman.app.ui.window(Name="Settings", Position=RamanApp.fitToScreen([820 660]), ...
                Color=th.Workspace, Resize="on");
            raman.app.ui.Theme.claim(f);
            movegui(f, "center");
            obj.Fig = obj.App.own(f);
            g = uigridlayout(f, [5 1], RowSpacing=8, Padding=[12 12 12 12], ...
                BackgroundColor=th.Workspace);
            g.RowHeight = {228, 154, 92, 92, 34};

            % ---- appearance ----
            ap = raman.app.ui.Card(g, "Appearance", App=obj.App, Undock=false, Fold="none");
            ag = uigridlayout(ap.Body, [2 2], Padding=[12 8 12 10], RowSpacing=6, ColumnSpacing=10);
            ag.RowHeight = {'1x', 28}; ag.ColumnWidth = {'1x', 'fit'};
            obj.Picker = uihtml(ag, HTMLSource=obj.pickerPage(), ...
                HTMLEventReceivedFcn=@(~, ev) obj.chooseTheme(string(ev.HTMLEventData)));
            obj.Picker.Layout.Column = [1 2];
            obj.Ctrl.themeNote = uilabel(ag, Text="", FontColor=th.Muted);
            obj.Ctrl.restart = uibutton(ag, Text="Restart now", FontWeight="bold", ...
                Icon=raman.app.ui.Theme.icon("reset", "on"), Visible="off", ...
                Tooltip="Close and reopen the window in the new theme, on the same project", ...
                ButtonPushedFcn=@(~,~) obj.restart());

            % ---- saving ----
            sv = raman.app.ui.Card(g, "Saving", App=obj.App, Undock=false, Fold="none");
            sg = uigridlayout(sv.Body, [3 2], Padding=[12 10 12 10], RowSpacing=10, ColumnSpacing=12);
            sg.RowHeight = {26, 26, 26}; sg.ColumnWidth = {170, '1x'};
            uilabel(sg, Text="Auto save", FontWeight="bold");
            obj.Ctrl.auto = uicheckbox(sg, Text="Write the output as each stage runs", ...
                Tooltip="Off: nothing is written until you Save (Ctrl+S, or Save in the status bar)", ...
                Value=obj.App.AutoSave, ValueChangedFcn=@(src,~) obj.setAuto(src.Value));
            uilabel(sg, Text="Recovery backup", FontWeight="bold");
            bk = uigridlayout(sg, [1 4], Padding=[0 0 0 0], ColumnSpacing=8);
            bk.ColumnWidth = {'fit', 70, 'fit', '1x'};
            on = logical(raman.app.Prefs.get("Backup", true));
            obj.Ctrl.backup = uicheckbox(bk, Text="Back up everything every", Value=on, ...
                Tooltip="Kept in the project's Settings/recovery folder; offered " + ...
                        "back if RamanSuite crashes or hangs", ...
                ValueChangedFcn=@(src,~) obj.setBackup(src.Value, obj.Ctrl.backupMin.Value));
            obj.Ctrl.backupMin = uispinner(bk, Value=double(raman.app.Prefs.get("BackupMinutes", 5)), ...
                Limits=[1 60], Step=1, ...
                ValueChangedFcn=@(src,~) obj.setBackup(obj.Ctrl.backup.Value, src.Value));
            uilabel(bk, Text="min");
            uilabel(bk, Text="");
            uilabel(sg, Text="When output exists", FontWeight="bold");
            obj.Ctrl.policy = uidropdown(sg, ...
                Items={'Ask me each time', 'Move the old output to an archive', 'Replace it'}, ...
                ItemsData={'ask', 'archive', 'replace'}, Value=char(obj.App.OverwritePolicy), ...
                ValueChangedFcn=@(src,~) obj.setPolicy(src.Value));

            % ---- this machine ----
            mc = raman.app.ui.Card(g, "This machine", App=obj.App, Undock=false, Fold="none");
            mg = uigridlayout(mc.Body, [1 2], Padding=[12 10 12 10], ColumnSpacing=12);
            mg.ColumnWidth = {'1x', 'fit'};
            uilabel(mg, Text=obj.machineText(), FontColor=th.Muted, WordWrap="on");
            uibutton(mg, Text="Hardware and speed...", Icon=raman.app.ui.Theme.icon("settings", "ink"), ...
                ButtonPushedFcn=@(~,~) obj.App.showPerformance());

            % ---- recent projects ----
            rc = raman.app.ui.Card(g, "Recent projects", App=obj.App, Undock=false, Fold="none");
            rg = uigridlayout(rc.Body, [1 2], Padding=[12 10 12 10], ColumnSpacing=12);
            rg.ColumnWidth = {'1x', 'fit'};
            obj.Ctrl.recent = uilabel(rg, Text="", FontColor=th.Muted);
            uibutton(rg, Text="Clear the list", Icon=raman.app.ui.Theme.icon("delete", "ink"), ...
                Tooltip="Forget the recent projects (the folders are not touched)", ...
                ButtonPushedFcn=@(~,~) obj.clearRecent());
            obj.refreshRecent();

            b = uigridlayout(g, [1 2], Padding=[0 0 0 0], BackgroundColor=th.Workspace);
            b.ColumnWidth = {'1x', 100};
            uilabel(b, Text="");
            uibutton(b, Text="Close", Tooltip="Changes are kept as they are made", ...
                ButtonPushedFcn=@(~,~) delete(f));
            obj.refreshTheme();
            raman.app.ui.Theme.apply(f);
        end

        function refreshTheme(obj)
            m = raman.app.ui.Theme.mode();
            if ~isempty(obj.Picker) && isvalid(obj.Picker)
                obj.Picker.Data = struct('mode', char(m), ...
                    'system', char(raman.app.ui.Theme.resolvedSystem()));
            end
            changed = raman.app.ui.Theme.resolved() ~= obj.Started;
            if isfield(obj.Ctrl, "restart") && isgraphics(obj.Ctrl.restart)
                obj.Ctrl.restart.Visible = matlab.lang.OnOffSwitchState(changed);
                if changed
                    obj.Ctrl.themeNote.Text = "The open windows change when RamanSuite restarts.";
                else
                    obj.Ctrl.themeNote.Text = "";
                end
            end
        end

        function setAuto(obj, v)
            obj.App.setAutoSave(logical(v));       % the status bar follows
        end

        function setBackup(obj, on, minutes)
            raman.app.Prefs.set("Backup", logical(on));
            raman.app.Prefs.set("BackupMinutes", max(1, round(minutes)));
            R = obj.App.Recovery;
            if ~isempty(R) && isvalid(R), R.start(); end
        end

        function setPolicy(obj, v)
            obj.App.OverwritePolicy = string(v);
            raman.app.Prefs.set("OverwritePolicy", string(v));
        end

        function refreshRecent(obj)
            n = numel(raman.app.Prefs.recent());
            obj.Ctrl.recent.Text = sprintf("%d %s remembered", n, ...
                raman.app.ui.Theme.plural(n, "project", "projects"));
        end

        function clearRecent(obj)
            raman.app.Prefs.set("Recent", string.empty(1, 0));
            try, obj.App.Cmd.refreshRecent(); catch, end
            obj.refreshRecent();
        end

        function t = machineText(~)
            t = "Threads, worker pool, GPU and plot detail for this computer.";
            try
                I = raman.util.Perf.detect();
                t = sprintf("%s  ·  %d cores  ·  %d maths threads", ...
                    string(I.CPU), I.Cores, I.AutoThreads);
            catch
            end
        end

        function restart(obj)
            pick = uiconfirm(obj.Fig, "The window closes and opens again in the " + ...
                "new theme, on the same project. Work not yet saved in this window " + ...
                "is lost.", "Restart RamanSuite", Options=["Restart", "Cancel"], ...
                DefaultOption=1, CancelOption=2, Icon="question");
            if pick ~= "Restart", return, end
            app = obj.App;
            delete(obj.Fig);
            app.restart();
        end

        function html = pickerPage(~)
            th = raman.app.ui.Theme.colors();
            hex = @(v) char(raman.app.ui.Theme.hex(v));
            font = char(raman.app.ui.Theme.font());
            sun = ['<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" ' ...
                'stroke-linecap="round"><circle cx="12" cy="12" r="4.2"/><path d="M12 2.5v2.2M12 19.3v2.2' ...
                'M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.6 1.6M17.1 17.1l1.6 1.6M5.3 18.7l1.6-1.6M17.1 6.9l1.6-1.6"/></svg>'];
            moon = ['<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" ' ...
                'stroke-linejoin="round"><path d="M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z"/></svg>'];
            mon = ['<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" ' ...
                'stroke-linecap="round"><rect x="3" y="4" width="18" height="12" rx="2"/>' ...
                '<path d="M8 20h8M12 16v4"/></svg>'];
            css = sprintf([ ...
                '*{box-sizing:border-box}html,body{margin:0;height:100%%;background:%s;' ...
                'font-family:"%s",Segoe UI,Arial,sans-serif;font-size:12.5px;color:%s;user-select:none}' ...
                '#row{display:flex;gap:12px;height:100%%;padding:2px}' ...
                '.t{flex:1;border:1.5px solid %s;border-radius:10px;cursor:pointer;display:flex;' ...
                'flex-direction:column;overflow:hidden;background:%s}' ...
                '.t:hover{border-color:%s}' ...
                '.t.on{border-color:%s;box-shadow:0 0 0 3px rgba(38,107,204,.18)}' ...
                '.pv{flex:1;display:flex;gap:5px;padding:8px}' ...
                '.pv .r{width:24%%;border-radius:5px}.pv .m{flex:1;border-radius:5px;display:flex;' ...
                'flex-direction:column;gap:4px;padding:6px}.pv .m i{display:block;height:7px;border-radius:3px}' ...
                '.lb{display:flex;align-items:center;gap:7px;padding:7px 10px;border-top:1px solid %s;font-weight:600}' ...
                '.lb svg{width:16px;height:16px}.lb .ck{margin-left:auto;color:%s;font-size:14px;visibility:hidden}' ...
                '.t.on .ck{visibility:visible}' ...
                '.lb .s{font-weight:400;color:%s;font-size:11.5px}'], ...
                hex(th.Card), font, hex(th.Text), hex(th.Soft), hex(th.Card), ...
                hex(th.Line), hex(th.Accent), hex(th.Soft), hex(th.Accent), hex(th.Muted));
            % Each tile is a little picture of the window in that theme.
            tile = @(k, lbl, svg, side, bg, card, ln) sprintf([ ...
                '<div class="t" data-k="%s"><div class="pv" style="background:%s">' ...
                '<div class="r" style="background:%s"></div><div class="m" style="background:%s">' ...
                '<i style="background:%s;width:70%%"></i><i style="background:%s;width:45%%"></i>' ...
                '<i style="background:#266BCC;width:30%%"></i></div></div>' ...
                '<div class="lb">%s<span>%s</span><span class="s" id="s_%s"></span><span class="ck">&#10003;</span></div></div>'], ...
                k, bg, side, card, ln, ln, svg, lbl, k);
            paper = ['<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" ' ...
                'stroke-linejoin="round"><path d="M6 3h9l4 4v14H6z"/><path d="M15 3v4h4M9 12h7M9 16h5"/></svg>'];
            body = ['<div id="row">' ...
                tile('light', 'Light', sun, '#1B2842', '#FFFFFF', '#FFFFFF', '#D6DEE8') ...
                tile('sepia', 'Sepia', paper, '#3E3024', '#F8F2E7', '#F8F2E7', '#D7C7B0') ...
                tile('dark', 'Dark', moon, '#121826', '#232833', '#232833', '#3A4152') ...
                tile('system', 'System', mon, '#1B2842', 'linear-gradient(90deg,#EFF1F5 50%,#191D26 50%)', ...
                    'linear-gradient(90deg,#FFFFFF 50%,#232833 50%)', '#8A93A3') ...
                '</div>'];
            js = ['function setup(h){var T=document.querySelectorAll(".t");' ...
                'function draw(){var d=h.Data||{};T.forEach(function(t){' ...
                ' t.className="t"+(t.getAttribute("data-k")===d.mode?" on":"");});' ...
                ' var s=document.getElementById("s_system"); if(s) s.textContent=d.system?"("+d.system+" now)":"";}' ...
                'T.forEach(function(t){t.addEventListener("click",function(){' ...
                ' h.sendEventToMATLAB("theme",t.getAttribute("data-k"));});});' ...
                'h.addEventListener("DataChanged",draw);draw();}'];
            html = ['<!DOCTYPE html><html><head><meta charset="utf-8"><style>' css ...
                '</style><script>' js '</script></head><body>' body '</body></html>'];
        end
    end
end
