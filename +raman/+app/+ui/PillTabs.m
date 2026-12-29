classdef PillTabs < handle
%PILLTABS  Named tabs as a row of pills, the pages below them.
%
%   The design puts a stage's tabs across the top, Klemens | Spectral
%   weight | Your analysis, with the cards they fill underneath. MATLAB's
%   tab group draws its tabs inside the card, so this does the job instead:
%   the pills are a raman.app.ui.HtmlList, the pages are panels in one cell
%   of a grid, and only the selected one is shown.
%
%   It answers to what code already asks of a uitabgroup:
%
%       T = raman.app.ui.PillTabs(barParent, pageParent);
%       page = T.addTab("1 Data");          % a panel: build the tab into it
%       T.SelectedTab.Title                 % "1 Data"
%       T.SelectedTab = T.Children(2);      % select by page, as before
%       T.SelectionChangedFcn = @(T, ev) ...
%
%   A leading "1 " in a title is the tab's order, not its name; the pill
%   shows the name.
%
%   See also raman.app.ui.HtmlList, raman.app.PhysicsStage

    properties
        Bar                         % raman.app.ui.HtmlList
        Host                        % the grid the pages share
        Pages struct = struct('Title', {}, 'Panel', {})
        SelectionChangedFcn = []
        Current (1,1) double = 0
    end

    properties (Dependent)
        SelectedTab
        Children
    end

    methods
        function obj = PillTabs(barParent, pageParent)
            obj.Bar = raman.app.ui.HtmlList(barParent, Style="tabs", ...
                OnSelect=@(k) obj.pick(str2double(k)));
            obj.Host = uigridlayout(pageParent, [1 1], Padding=[0 0 0 0]);
        end

        function p = addTab(obj, title)
            %ADDTAB  A new page, returned as the panel to build it into.
            p = uipanel(obj.Host, BorderType="none", BackgroundColor=[1 1 1], ...
                Visible="off");
            p.Layout.Row = 1; p.Layout.Column = 1;
            obj.Pages(end+1) = struct('Title', string(title), 'Panel', p);
            if obj.Current == 0, obj.Current = 1; p.Visible = "on"; end
            obj.redraw();
        end

        function t = get.SelectedTab(obj)
            t = [];
            if obj.Current >= 1, t = obj.Pages(obj.Current); end
        end

        function set.SelectedTab(obj, t)
            k = find([obj.Pages.Title] == string(t.Title), 1);
            if ~isempty(k), obj.show(k); end
        end

        function c = get.Children(obj)
            c = obj.Pages;
        end

        function pick(obj, k)
            %PICK  A pill pressed: show its page and say so.
            if ~isfinite(k) || k < 1 || k > numel(obj.Pages) || k == obj.Current, return, end
            old = obj.SelectedTab;
            obj.show(k);
            if ~isempty(obj.SelectionChangedFcn)
                obj.SelectionChangedFcn(obj, struct('OldValue', old, 'NewValue', obj.SelectedTab));
            end
        end
    end

    methods (Access = private)
        function show(obj, k)
            for i = 1:numel(obj.Pages)
                obj.Pages(i).Panel.Visible = matlab.lang.OnOffSwitchState(i == k);
            end
            obj.Current = k;
            obj.Bar.select(string(k));
        end

        function redraw(obj)
            n = numel(obj.Pages);
            labels = regexprep(strtrim([obj.Pages.Title]), "^\d+\s+", "");
            items = struct('key', cellstr(string(1:n)), 'label', cellstr(labels), ...
                'icon', repmat({""}, 1, n), 'checked', repmat({[]}, 1, n), ...
                'note', repmat({""}, 1, n), 'muted', repmat({false}, 1, n), ...
                'tip', repmat({""}, 1, n));
            obj.Bar.update(items, string(obj.Current));
        end
    end
end
