classdef StatusChips < handle
%STATUSCHIPS  A stage's live status, as a row of small chips in its bottom bar.
%
%   What the stage is working with and how it went: "5 of 6 included",
%   "✓ 2 applied", "R² 0.99360", "1 at a bound": said once, in one place,
%   in words and a symbol, and coloured by what it means (the design's rule):
%
%       info   blue    a selection, a setting, a count
%       good   green   something done, or done well
%       warn   amber   something to look at
%       bad    red     something wrong
%       muted  grey    nothing yet
%
%       S = raman.app.ui.StatusChips(parent);
%       S.update(struct('text', {"5 of 6 included", "✓ 2 applied"}, ...
%                       'kind', {"info", "good"}, 'tip', {"", ""}));
%
%   Drawn in HTML (uihtml), so a chip is a chip and not a bordered label.
%
%   See also raman.app.ui.HtmlList, raman.app.ui.Theme

    properties
        Html                % the uihtml component
        Chips struct = struct('text', {}, 'kind', {}, 'tip', {})
    end

    methods
        function obj = StatusChips(parent, opts)
            arguments
                parent
                opts.Align (1,1) string {mustBeMember(opts.Align, ["left" "right"])} = "right"
            end
            obj.Html = uihtml(parent, HTMLSource=obj.page(opts.Align));
        end

        function update(obj, chips)
            %UPDATE  Show CHIPS (text, kind, tip), in order.
            if nargin >= 2, obj.Chips = chips; end
            if isempty(obj.Html) || ~isvalid(obj.Html), return, end
            rows = cell(1, numel(obj.Chips));
            for k = 1:numel(obj.Chips)
                c = obj.Chips(k);
                tip = ""; if isfield(c, "tip") && ~isempty(c.tip), tip = string(c.tip); end
                rows{k} = struct('text', char(string(c.text)), 'kind', char(string(c.kind)), ...
                    'tip', char(tip));
            end
            obj.Html.Data = struct('chips', {rows});
        end

        function t = text(obj)
            %TEXT  The chips as one line of plain text (for scripts and tests).
            t = strjoin(string({obj.Chips.text}), "  |  ");
        end
    end

    methods (Static)
        function c = chip(text, kind, tip)
            %CHIP  One chip, for building the list.
            if nargin < 2, kind = "info"; end
            if nargin < 3, tip = ""; end
            c = struct('text', string(text), 'kind', string(kind), 'tip', string(tip));
        end
    end

    methods (Access = private)
        function html = page(~, align)
            th = raman.app.ui.Theme.colors();
            hex = @(rgb) sprintf("#%02X%02X%02X", round(255 * rgb));
            just = 'flex-end'; if align == "left", just = 'flex-start'; end
            font = char(raman.app.ui.Theme.font());
            css = [ ...
                'html,body{margin:0;padding:0;background:' hex(th.Card) ';' ...
                'font-family:"' font '",Segoe UI,Arial,sans-serif;font-size:12px;' ...
                'overflow:hidden;user-select:none}' ...
                '#row{display:flex;justify-content:' just ';align-items:center;' ...
                'gap:6px;height:100vh;padding:0 4px;box-sizing:border-box;flex-wrap:nowrap;' ...
                'overflow:hidden}' ...
                '.chip{display:inline-flex;align-items:center;gap:5px;height:24px;' ...
                'padding:0 10px;border-radius:12px;white-space:nowrap;font-weight:500;' ...
                'border:1px solid transparent}' ...
                '.chip .dot{width:7px;height:7px;border-radius:50%;flex:none}' ...
                '.info{background:#EAF1FC;color:#1F4E9A;border-color:#D4E2F7}' ...
                '.info .dot{background:#2F6BCC}' ...
                '.good{background:#E6F3EB;color:#1E6A44;border-color:#CDE7D7}' ...
                '.good .dot{background:#2E8B57}' ...
                '.warn{background:#FFF1D6;color:#8A5300;border-color:#F4DDB0}' ...
                '.warn .dot{background:#D98E04}' ...
                '.bad{background:#FBE8EC;color:#A3263B;border-color:#F2CCD4}' ...
                '.bad .dot{background:#C8364E}' ...
                '.muted{background:#F1F3F6;color:#5B6576;border-color:#E3E7EC}' ...
                '.muted .dot{background:#9AA3B2}'];
            js = [ ...
                'function setup(h){function draw(){var d=h.Data||{};var c=d.chips||[];' ...
                'if(!Array.isArray(c))c=[c];var r=document.getElementById("row");r.innerHTML="";' ...
                'c.forEach(function(x){var s=document.createElement("span");' ...
                's.className="chip "+(x.kind||"info");if(x.tip)s.title=x.tip;' ...
                'var d1=document.createElement("span");d1.className="dot";s.appendChild(d1);' ...
                'var t=document.createElement("span");t.textContent=x.text;s.appendChild(t);' ...
                'r.appendChild(s);});}' ...
                'h.addEventListener("DataChanged",draw);draw();}'];
            css = raman.app.ui.Theme.retint(css);
            html = ['<!DOCTYPE html><html><head><meta charset="utf-8"><style>' css ...
                '</style><script>' js '</script></head><body><div id="row"></div></body></html>'];
        end
    end
end
