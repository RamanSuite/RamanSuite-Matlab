classdef TableFit
%TABLEFIT  A table as tall as its data: its slot grows and shrinks with it.
%
%       raman.app.ui.TableFit.attach(tbl)                 % 3 to 12 rows
%       raman.app.ui.TableFit.attach(tbl, MinRows=2, MaxRows=20)
%
%   Whenever the table's Data changes, the space it is given becomes exactly
%   what its rows need (header, rows, its toolbar if it has one) between
%   MINROWS and MAXROWS rows, scrolling beyond. Whatever shares that space
%   (a plot, another card) takes the rest; nothing is left as an empty white
%   box under the last row.
%
%   The space is found by walking out from the table: the row of the grid
%   it sits in, or, when the table is all its card holds, the card's own
%   row (raman.app.ui.Card.fitHeight). A grid the person sized by hand
%   (dragged a gap: raman.app.ui.Splitter) is left as they made it.
%
%   Works for MATLAB's uitable (with or without raman.app.ui.TableTools) and
%   for raman.app.ui.HtmlTable.
%
%   See also raman.app.ui.HtmlTable, raman.app.ui.Card, raman.app.ui.Splitter

    properties (Constant)
        ROW = 23.5      % one uitable row, as drawn
        HEAD = 28       % its header
        SCROLL = 14     % room for a horizontal scroll bar
    end

    methods (Static)
        function attach(tbl, opts)
            arguments
                tbl
                opts.MinRows (1,1) double = 3
                opts.MaxRows (1,1) double = 12
            end
            h = raman.app.ui.TableFit.handleOf(tbl);
            setappdata(h, "TableFit", struct('min', opts.MinRows, 'max', opts.MaxRows));
            if isa(tbl, "raman.app.ui.HtmlTable")
                tbl.MinRows = opts.MinRows; tbl.MaxRows = opts.MaxRows;
                tbl.FitHook = @() raman.app.ui.TableFit.fit(tbl);
            else
                addlistener(tbl, "Data", "PostSet", @(~,~) raman.app.ui.TableFit.fit(tbl));
            end
            raman.app.ui.TableFit.fit(tbl);
        end

        function px = fit(tbl)
            %FIT  Size the table's slot to its rows now.
            px = NaN;
            h = raman.app.ui.TableFit.handleOf(tbl);
            if isempty(h) || ~isvalid(h), return, end
            o = struct('min', 3, 'max', 12);
            if isappdata(h, "TableFit"), o = getappdata(h, "TableFit"); end
            n = min(max(size(tbl.Data, 1), o.min), o.max);
            if isa(tbl, "raman.app.ui.HtmlTable")
                px = tbl.ShowToolbar * tbl.BARPX + tbl.HEADPX + n * tbl.ROWPX + 4;
                slot = tbl.Html;
            else
                px = raman.app.ui.TableFit.HEAD + n * raman.app.ui.TableFit.ROW + ...
                    raman.app.ui.TableFit.SCROLL + 4;
                slot = tbl;
                T = raman.app.ui.TableTools.of(tbl);
                if ~isempty(T) && ~isempty(T.Grid) && isvalid(T.Grid)
                    px = px + 29; slot = T.Grid;      % its toolbar, and the gap
                end
            end
            raman.app.ui.TableFit.give(slot, px);
        end
    end

    methods (Static, Access = private)
        function h = handleOf(tbl)
            if isa(tbl, "raman.app.ui.HtmlTable"), h = tbl.Html; else, h = tbl; end
        end

        function give(slot, px)
            %GIVE  PX to SLOT's row, or to its card's, when it is alone in it.
            g = slot.Parent;
            if ~isa(g, "matlab.ui.container.GridLayout"), return, end
            if isappdata(g, "UserSized") && getappdata(g, "UserSized"), return, end
            k = slot.Layout.Row;
            if ~isscalar(k), return, end
            rows = g.RowHeight;
            others = setdiff(1:numel(rows), k);
            flexOther = any(cellfun(@(r) ischar(r) && endsWith(r, "x"), rows(others)));
            card = raman.app.ui.Card.of(g);
            if ~flexOther && ~isempty(card) && isvalid(card) && card.Body == g.Parent
                % All the card holds: the card itself is made to fit.
                fixed = 0;
                for r = rows(others)
                    if isnumeric(r{1}), fixed = fixed + r{1}; end
                    if ischar(r{1}) && r{1} == "fit", fixed = fixed + 28; end   % about one row
                end
                pad = g.Padding(2) + g.Padding(4) + g.RowSpacing * (numel(rows) - 1);
                card.fitHeight(px + fixed + pad + 35);
                return
            end
            if flexOther
                raman.app.ui.Theme.setRow(g, k, round(px));
            end
        end
    end
end
