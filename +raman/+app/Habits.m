classdef Habits < handle
%HABITS  What this user usually chooses, learned by watching.
%
%   Everyone has a way of working: this laser line, that normalisation, a
%   Voigt rather than a Lorentzian for the silicon standard, Poisson weights,
%   three restarts. None of it belongs to any one project, and setting it all
%   again on every new one is the sort of friction that eventually gets done
%   wrong. This watches what you actually pick and offers it back as the
%   starting state of the next window.
%
%       app.Habits.report()          % what it thinks you do, and how sure
%       app.Habits.applyTo(app)      % put those values in (done at startup)
%       app.Habits.forget()          % throw the lot away
%
%   HOW IT LEARNS.  Every control the window owns is watched through its
%   ValueChanged event, so nothing anywhere else has to call anything: a
%   listener sees the change, and the value is counted against that control.
%   Old choices decay; each new observation is worth 1 and everything before
%   it is multiplied by DECAY, so changing your mind is enough to change the
%   habit, and does not need to be done as many times as the old habit was.
%
%   WHAT IT WILL NOT DO.  It never applies anything a project has an opinion
%   about: a project's own settings.json is restored after this and wins,
%   because it describes that analysis rather than your habits. It only fills
%   in a control it has seen you choose the same way at least MINCOUNT times
%   and in at least MAJORITY of your choices for it, so a value you picked
%   once by accident stays a value you picked once by accident. And it learns
%   nothing about what belongs to a dataset rather than to you, which
%   spectrum, which folder, which fitted offset (see SKIP).
%
%   Turn it off in Preferences, or with:
%       raman.app.Prefs.set("Learn", false)
%
%   See also raman.app.Prefs, raman.app.Commands, RamanApp

    properties
        App                     % the RamanApp being watched
        Listeners = {}          % one per watched control
        Learning (1,1) logical = true
    end

    properties (Constant)
        PREF = "Habits"         % where the counts live, in the preference store
        DECAY = 0.85            % how fast an old choice stops counting
        MINCOUNT = 3            % how often before a choice is a habit
        MAJORITY = 0.5          % and how dominant among that control's choices

        % Controls whose value describes the data rather than the person.
        % Learning these would be learning last week's dataset: which
        % spectrum was on screen, which folder it came from, the offset a
        % standard happened to imply.
        SKIP = ["folder" "pattern" "fitSpectrum" "fitSource" "correctSource" ...
                "srcDark" "srcSi" "srcFilter" "srcBaseline" "srcBose" "srcNorm" ...
                "darkFile" "siFile" "calOffset" "projectPath" "context" ...
                "trendTerm" "trendQty" "trendVar" "figVar" "phTerm"]
    end

    methods
        function obj = Habits(app)
            obj.App = app;
            obj.Learning = logical(raman.app.Prefs.get("Learn", true));
        end

        function start(obj)
            %START  Fill the window in from what is known, then watch it.
            %   In that order: applying first and watching second means the
            %   values put in here are not immediately counted as choices.
            obj.applyTo(obj.App);
            obj.watch();
        end

        function watch(obj)
            %WATCH  Listen to every control the window owns.
            %   Through the ValueChanged event rather than the callback
            %   property, so no existing callback is touched or replaced. The
            %   event fires for what a person does and not for what code
            %   does, which is exactly the distinction wanted here.
            obj.unwatch();
            names = string(fieldnames(obj.App.Ctrl));
            for k = 1:numel(names)
                if ~obj.watchable(names(k)), continue, end
                c = obj.App.Ctrl.(names(k));
                try
                    obj.Listeners{end+1} = addlistener(c, "ValueChanged", ...
                        @(src, ~) obj.onChanged(names(k), src));
                catch
                    % a control with no such event is simply not watched
                end
            end
        end

        function unwatch(obj)
            for k = 1:numel(obj.Listeners)
                try
                    delete(obj.Listeners{k});
                catch
                    % a listener whose control has gone is already gone
                end
            end
            obj.Listeners = {};
        end

        function onChanged(obj, name, src)
            %ONCHANGED  Count one choice.
            %   The guard is here as well as on the listener: what a control
            %   holds about the dataset (which spectrum, which folder) is
            %   not something to learn about the person, wherever the call
            %   came from.
            if ~obj.Learning, return, end
            if ismember(string(name), raman.app.Habits.SKIP), return, end
            [v, type] = raman.app.Habits.encode(src.Value);
            if strlength(type) == 0, return, end     % nothing worth counting
            H = raman.app.Habits.store();
            f = matlab.lang.makeValidName(name);
            if isfield(H, f)
                e = H.(f);
            else
                e = struct('Value', string.empty(1,0), ...
                    'Weight', zeros(1,0), 'Type', type, 'N', 0);
            end
            if e.Type ~= type                       % the control changed shape
                e = struct('Value', string.empty(1,0), ...
                    'Weight', zeros(1,0), 'Type', type, 'N', 0);
            end
            % Everything already known counts for a little less, and this
            % choice counts for one. Changing your mind therefore takes a
            % handful of choices, not as many as the old habit took.
            e.Weight = e.Weight * raman.app.Habits.DECAY;
            i = find(e.Value == v, 1);
            if isempty(i)
                e.Value(end+1) = v;
                e.Weight(end+1) = 1;
            else
                e.Weight(i) = e.Weight(i) + 1;
            end
            e.N = e.N + 1;
            % Choices that have decayed to nothing are not opinions any more.
            keep = e.Weight > 0.05;
            e.Value = e.Value(keep); e.Weight = e.Weight(keep);
            H.(f) = e;
            raman.app.Prefs.set(raman.app.Habits.PREF, H);
        end

        function n = applyTo(obj, app, opts)
            %APPLYTO  Put every confident habit into the window.
            %   Returns how many were applied. A project opened afterwards
            %   restores its own settings over the top, which is the right way
            %   round: the project knows about that analysis, this only knows
            %   about you.
            %
            %   Nothing is applied to a window MATLAB was started in batch for.
            %   A script that opens the app and sets four controls means those
            %   four and the defaults, and a habit quietly changing the fifth
            %   would make the same script do different things on different
            %   machines. Force=true is for the tests of this class itself.
            arguments
                obj
                app
                opts.Force (1,1) logical = false
            end
            n = 0;
            if ~obj.Learning, return, end
            if ~opts.Force && batchStartupOptionUsed, return, end
            H = raman.app.Habits.store();
            names = string(fieldnames(H));
            for k = 1:numel(names)
                name = names(k);
                if ~obj.watchable(name), continue, end
                [v, ok] = raman.app.Habits.confident(H.(name));
                if ~ok, continue, end
                if obj.setValue(app.Ctrl.(name), v, H.(name).Type), n = n + 1; end
            end
        end

        function T = report(obj)
            %REPORT  What it thinks you do: the value, how sure, how often.
            H = raman.app.Habits.store();
            names = string(fieldnames(H));
            control = strings(0,1); value = strings(0,1);
            share = zeros(0,1); seen = zeros(0,1); used = strings(0,1);
            for k = 1:numel(names)
                e = H.(names(k));
                if isempty(e.Weight), continue, end
                [~, i] = max(e.Weight);
                [~, ok] = raman.app.Habits.confident(e);
                control(end+1,1) = names(k);              %#ok<AGROW>
                value(end+1,1) = e.Value(i);              %#ok<AGROW>
                share(end+1,1) = e.Weight(i)/sum(e.Weight); %#ok<AGROW>
                seen(end+1,1) = e.N;                      %#ok<AGROW>
                if ~obj.watchable(names(k))
                    used(end+1,1) = "not learned";        %#ok<AGROW>
                elseif ok
                    used(end+1,1) = "yes";                %#ok<AGROW>
                else
                    used(end+1,1) = "not yet";            %#ok<AGROW>
                end
            end
            T = table(control, value, share, seen, used, ...
                VariableNames=["Control" "Usually" "Share" "Seen" "Applied"]);
            if height(T) > 0, T = sortrows(T, "Share", "descend"); end
        end

        function forget(~)
            %FORGET  Throw away everything it has learned about you.
            if ispref(char(raman.app.Prefs.GROUP), char(raman.app.Habits.PREF))
                rmpref(char(raman.app.Prefs.GROUP), char(raman.app.Habits.PREF));
            end
        end

        function setLearning(obj, tf)
            obj.Learning = logical(tf);
            raman.app.Prefs.set("Learn", obj.Learning);
        end

        function show(obj)
            %SHOW  What it has learned, and the two things to do about it.
            T = obj.report();
            f = obj.App.own(raman.app.ui.window(Name="What RamanSuite has learned", ...
                Position=[280 240 640 460]));
            g = uigridlayout(f, [4 1]);
            g.RowHeight = {'fit', '1x', 26, 34};
            raman.app.ui.Theme.quiet(uilabel(g, Text= ...
                "The values this window starts with, learned by watching " + ...
                "which ones you pick." + newline + ...
                "A project's own settings are restored over the top of " + ...
                "these, so nothing here overrides an analysis.", ...
                FontColor=[0.4 0.4 0.45], WordWrap="on"));
            if height(T) == 0
                uilabel(g, Text="Nothing yet. Change something and it will " + ...
                    "start counting.", FontColor=[0.45 0.45 0.5]);
            else
                tbl = uitable(g, Data=T);
                tbl.ColumnWidth = {130, 'auto', 70, 60, 90};
            end
            learn = uicheckbox(g, Text="learn from what I do", ...
                Value=obj.Learning, ...
                ValueChangedFcn=@(src,~) obj.setLearning(src.Value));
            learn.Layout.Row = 3;
            b = uigridlayout(g, [1 3], Padding=[0 0 0 0], ColumnSpacing=6);
            b.Layout.Row = 4;
            uibutton(b, Text="Forget all of it", ...
                ButtonPushedFcn=@(~,~) obj.forgetAndClose(f));
            uibutton(b, Text="Copy to the workspace", ...
                ButtonPushedFcn=@(~,~) assignin("base", "ramanHabits", T));
            uibutton(b, Text="Close", ButtonPushedFcn=@(~,~) close(f));
        end
    end

    methods (Access = private)
        function tf = watchable(obj, name)
            %WATCHABLE  Is this control about the person or about the data?
            tf = false;
            if ~isfield(obj.App.Ctrl, name), return, end
            c = obj.App.Ctrl.(name);
            if ~isgraphics(c) || ~isprop(c, "Value"), return, end
            if isa(c, "matlab.ui.control.Table"), return, end
            tf = ~ismember(string(name), raman.app.Habits.SKIP);
        end

        function tf = setValue(~, c, v, type)
            %SETVALUE  Put a remembered value back, if it still fits.
            tf = false;
            try
                switch type
                    case "double"
                        x = str2double(v);
                        if ~isfinite(x), return, end
                        if isprop(c, "Limits")
                            lim = c.Limits;
                            if x < lim(1) || x > lim(2), return, end
                        end
                        c.Value = x;
                    case "logical"
                        c.Value = v == "true";
                    otherwise
                        if isprop(c, "Items") && ~ismember(char(v), c.Items)
                            return          % no longer one of the choices
                        end
                        c.Value = char(v);
                end
                tf = true;
            catch
                % a control that will not take it keeps what it has
            end
        end

        function forgetAndClose(obj, f)
            obj.forget();
            close(f);
            obj.App.say("Forgot every learned default.");
        end
    end

    methods (Static)
        function H = store()
            H = raman.app.Prefs.get(raman.app.Habits.PREF, struct());
            if ~isstruct(H), H = struct(); end
        end

        function [v, type] = encode(value)
            %ENCODE  A control value as text, and what it was.
            %   Only the kinds a habit can be made of: a choice, a number, a
            %   tick. A table or a colour is not an opinion about how to work.
            v = ""; type = "";
            if islogical(value) && isscalar(value)
                v = string(value); type = "logical";
            elseif isnumeric(value) && isscalar(value) && isfinite(value)
                v = string(value); type = "double";
            elseif ischar(value) || (isstring(value) && isscalar(value))
                v = string(value); type = "string";
                if strlength(v) == 0, type = ""; end
            end
        end

        function [v, ok] = confident(e)
            %CONFIDENT  Is one entry a habit yet?
            v = ""; ok = false;
            if isempty(e.Weight), return, end
            [w, i] = max(e.Weight);
            v = e.Value(i);
            ok = e.N >= raman.app.Habits.MINCOUNT && ...
                 w/sum(e.Weight) >= raman.app.Habits.MAJORITY;
        end
    end
end
