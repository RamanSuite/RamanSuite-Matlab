classdef Console < handle
%CONSOLE  A running account of what the app has done, inside a stage.
%
%   The footer says the last thing that happened and the session log holds all
%   of it, but a stage that writes several folders in one press needs to show
%   its work where the work is being done. This is that panel: the tail of the
%   session log, newest first, with the folder each line wrote to.
%
%       obj.Console = raman.app.ui.Console(app, parentGrid, Lines=8);
%
%   It keeps itself up to date, the app refreshes every console it holds
%   whenever anything is logged, so a stage never has to remember to redraw
%   it. A console whose figure has gone is skipped rather than erroring, so
%   closing a window is not an event anything has to handle.
%
%   NEWEST FIRST, and a table rather than a text area. A uitextarea written to
%   while its panel is hidden comes back blank when the panel is shown again,
%   which is exactly what a stage console does every time you work on another
%   stage; a uitable does not, and it needs no scrolling to show the line that
%   has just arrived.
%
%   See also RamanApp, RamanApp/note, RamanApp/wrote

    properties
        App                     % the RamanApp this belongs to
        Table                   % the uitable it draws into
        Lines (1,1) double = 8  % how much of the tail to show
        Placeholder (1,1) string = "Nothing has happened yet."
    end

    methods
        function obj = Console(app, parent, opts)
            arguments
                app
                parent
                opts.Lines (1,1) double = 8
                opts.Placeholder (1,1) string = "Nothing has happened yet."
            end
            obj.App = app;
            obj.Lines = opts.Lines;
            obj.Placeholder = opts.Placeholder;
            obj.Table = uitable(parent, ...
                Data=table("", opts.Placeholder, VariableNames=["Time" "Event"]), ...
                RowName={}, FontName="Consolas", FontSize=11, ...
                ColumnWidth={62, '1x'});
            app.addConsole(obj);
            obj.refresh();
        end

        function tf = alive(obj)
            tf = ~isempty(obj.Table) && isgraphics(obj.Table);
        end

        function refresh(obj)
            %REFRESH  Show the tail of the log, newest first.
            if ~obj.alive(), return, end
            e = obj.App.Events;
            if isempty(e)
                obj.Table.Data = table("", obj.Placeholder, ...
                    VariableNames=["Time" "Event"]);
                return
            end
            e = e(end : -1 : max(1, numel(e) - obj.Lines + 1));
            when = strings(numel(e), 1);
            what = strings(numel(e), 1);
            for k = 1:numel(e)
                when(k) = string(e(k).When, "HH:mm:ss");
                what(k) = e(k).Text;
                if strlength(e(k).Folder) > 0
                    % Enough of the path to recognise, not enough to push the
                    % line off the panel; the log window has all of it.
                    what(k) = what(k) + "   -> " + ...
                        obj.App.IO.shortPath(e(k).Folder);
                end
            end
            obj.Table.Data = table(when, what, VariableNames=["Time" "Event"]);
        end
    end
end
