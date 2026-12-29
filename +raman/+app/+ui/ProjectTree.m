classdef ProjectTree < handle
%PROJECTTREE  The project's folders as a tree in the rail, and where you
%   were last working.
%
%       T = raman.app.ui.ProjectTree(app, parentGrid);
%       T.refresh();            % after anything is written or opened
%
%   Every folder of the project, with how many files it holds; expanding a
%   folder lists its files. The folders written to most recently are bold
%   and lit, the very latest marked with a dot, and a line under the tree
%   says when. Click a folder for what it holds and when it was last
%   updated; double-click (or right-click > Open) opens it in Explorer,
%   Finder or the file manager.
%
%   See also raman.project.layout, RamanApp

    properties
        App
        Tree
        Info                    % the line under the tree
        Last                    % "last worked in" line above it
        Menu                    % the right-click menu
        Recent = 3              % how many recent folders are lit
        Pending                 % the timer behind LATER
        SelStyle = []           % the style that darkens the selected item
    end

    methods
        function obj = ProjectTree(app, parent)
            obj.App = app;
            th = raman.app.ui.Theme.colors();
            fn = raman.app.ui.Theme.font();
            g = uigridlayout(parent, [4 1], Padding=[0 4 0 0], RowSpacing=3, ...
                BackgroundColor=th.Navy);
            g.RowHeight = {16, 'fit', '1x', 0};      % details are a tooltip, not a line
            uilabel(g, Text="PROJECT OUTPUTS", FontSize=10, FontWeight="bold", FontName=fn, ...
                FontColor=[0.50 0.56 0.68]);
            obj.Last = uilabel(g, Text="", FontSize=10.5, FontName=fn, ...
                FontColor=[0.62 0.80 1.00], WordWrap="on");
            % A light panel with dark text: the hover and selection bands MATLAB
            % draws are light, and light text on them could not be read.
            % (In the dark theme, the dark field and light text instead.)
            treeBg = [0.94 0.96 0.99]; treeFg = [0.12 0.16 0.26];
            if raman.app.ui.Theme.resolved() ~= "light", treeBg = th.Input; treeFg = th.Text; end
            obj.Tree = uitree(g, BackgroundColor=treeBg, FontColor=treeFg, ...
                FontName=fn, FontSize=11.5, Tag="themeSkip", ...
                SelectionChangedFcn=@(~,ev) obj.onSelect(ev), ...
                DoubleClickedFcn=@(~,ev) obj.onOpen(ev), ...
                NodeExpandedFcn=@(~,ev) obj.onExpand(ev));
            obj.Info = uilabel(g, Text="", FontSize=10, FontName=fn, ...
                FontColor=[0.66 0.71 0.80], WordWrap="on");
            obj.Info.Visible = "off";
            fig = ancestor(parent, "figure");
            obj.Menu = uicontextmenu(fig);
            uimenu(obj.Menu, Text="Open folder", MenuSelectedFcn=@(~,~) obj.openSelected());
            uimenu(obj.Menu, Text="Copy path", MenuSelectedFcn=@(~,~) obj.copySelected());
            uimenu(obj.Menu, Text="Refresh", MenuSelectedFcn=@(~,~) obj.refresh());
            obj.Tree.ContextMenu = obj.Menu;
            obj.refresh();
        end

        function later(obj)
            %LATER  Refresh once things go quiet. A batch fit or a chain of
            %   corrections writes many folders in a row; the tree is read
            %   again once, half a second after the last of them, rather
            %   than after each.
            if ~isempty(obj.Pending) && isvalid(obj.Pending)
                stop(obj.Pending);
            else
                obj.Pending = timer(StartDelay=0.5, ExecutionMode="singleShot", ...
                    TimerFcn=@(~,~) refreshLater(obj));
            end
            start(obj.Pending);
        end

        function refreshIfAlive(obj)
            if isvalid(obj) && ~isempty(obj.Tree) && isvalid(obj.Tree), obj.refresh(); end
        end

        function delete(obj)
            if ~isempty(obj.Pending) && isvalid(obj.Pending)
                stop(obj.Pending); delete(obj.Pending);
            end
        end

        function refresh(obj)
            %REFRESH  Read the project folder again and rebuild the tree.
            %   Cancels a pending deferred refresh (this one supersedes it). A
            %   folder that changes or disappears while it is read, a project
            %   being closed or cleared, leaves the tree as it was rather
            %   than raising an error from a timer.
            if ~isempty(obj.Pending) && isvalid(obj.Pending), stop(obj.Pending); end
            try
                obj.rebuild();
            catch
            end
        end

        function rebuild(obj)
            if isempty(obj.Tree) || ~isvalid(obj.Tree), return, end
            delete(obj.Tree.Children);
            removeStyle(obj.Tree); obj.SelStyle = [];
            P = obj.App.Project;
            if isempty(P)
                uitreenode(obj.Tree, Text="No project open");
                obj.Last.Text = "";
                obj.Info.Text = "File > New project, or Open project.";
                obj.Tree.Tooltip = obj.Info.Text;
                return
            end
            root = string(P.Root);
            % Walk each top folder on its own, leaving out Settings and the
            % Archive, old output that can grow large and is never where
            % the work is; the Archive still shows, as a folder to open.
            T0 = dir(root);
            T0 = T0([T0.isdir] & ~startsWith({T0.name}, "."));
            L = T0(~ismember({T0.name}, {'Settings'}));
            for k = 1:numel(T0)
                if ismember(T0(k).name, {'Settings', 'Archive'}), continue, end
                L = [L; dir(fullfile(root, T0(k).name, "**"))]; %#ok<AGROW>
            end
            L = L(~ismember({L.name}, {'.', '..'}));
            isd = [L.isdir];
            % Every folder the user has a use for: not the window's own
            % Settings, nothing hidden.
            dirs = unique(string({L(isd).folder}) + filesep + string({L(isd).name}));
            dirs = dirs(~contains(dirs, filesep + ".") & ...
                ~startsWith(dirs, fullfile(root, "Settings")));
            % Only the files that are results: the .json settings and .mat
            % state written beside them are the program's, not yours.
            files = L(~isd);
            files = files(~endsWith(lower(string({files.name})), [".json" ".mat"]));
            fileDir = string({files.folder});
            fileT = [files.datenum];
            info = containers.Map();
            for d = dirs
                k = fileDir == d;
                info(char(d)) = struct('n', nnz(k), 'latest', max([fileT(k), -Inf]));
            end
            top = uitreenode(obj.Tree, Text=P.Name, NodeData=struct('path', root, ...
                'kind', "folder", 'n', nnz(fileDir == root), 'latest', -Inf));
            nodes = containers.Map(char(root), top);
            % Parents before children: sort by depth, then by name.
            rel = erase(dirs, root + filesep);
            [~, o] = sortrows([count(rel, filesep)', lower(rel)']);
            dirs = dirs(o);
            for d = dirs
                parentPath = string(fileparts(d));
                if ~isKey(nodes, char(parentPath)), continue, end
                [~, leaf] = fileparts(d);
                s = info(char(d));
                txt = leaf;
                if s.n > 0, txt = txt + "  (" + s.n + ")"; end
                nodes(char(d)) = uitreenode(nodes(char(parentPath)), Text=txt, ...
                    NodeData=struct('path', d, 'kind', "folder", 'n', s.n, ...
                    'latest', s.latest));
            end
            % A placeholder under each folder with files, so it can be
            % expanded; the files are listed only when it is.
            for d = dirs
                if isKey(nodes, char(d)) && info(char(d)).n > 0
                    uitreenode(nodes(char(d)), Text="...", NodeData=struct( ...
                        'path', "", 'kind', "placeholder", 'n', 0, 'latest', -Inf));
                end
            end
            expand(top); obj.fillFiles(top);
            obj.markRecent(nodes, dirs, info, root);
            obj.Info.Text = sprintf("%d folders, %d files. Click a folder, then hover " + ...
                "for when it was last updated; double-click to open it.", ...
                numel(dirs), numel(files));
            obj.Tree.Tooltip = obj.Info.Text;
        end

        function markRecent(obj, nodes, dirs, info, root)
            %MARKRECENT  Light the folders written to last; dot the latest.
            t = -Inf(1, numel(dirs));
            for i = 1:numel(dirs), t(i) = info(char(dirs(i))).latest; end
            [t, o] = sort(t, "descend");
            keep = o(isfinite(t));
            keep = keep(1:min(obj.Recent, numel(keep)));
            if isempty(keep), obj.Last.Text = ""; return, end
            lit = gobjects(0);
            for i = keep
                n = nodes(char(dirs(i)));
                lit(end+1) = n; %#ok<AGROW>
                % The path above it opens too, so the folder can be seen.
                p = n.Parent;
                while isa(p, "matlab.ui.container.TreeNode")
                    expand(p); obj.fillFiles(p); p = p.Parent;
                end
            end
            addStyle(obj.Tree, uistyle(FontWeight="bold", FontColor=[0.08 0.33 0.78]), ...
                "node", lit);
            latest = nodes(char(dirs(keep(1))));
            latest.Text = char(9679) + " " + string(latest.Text);
            when = datetime(info(char(dirs(keep(1)))).latest, ConvertFrom="datenum");
            obj.Last.Text = "Last: " + replace(erase(dirs(keep(1)), root + filesep), ...
                filesep, " / ") + ",  " + ago(when);
        end

        function onSelect(obj, ev)
            n = ev.SelectedNodes;
            if isempty(n), return, end
            d = n(1).NodeData;
            if ~isstruct(d) || d.kind == "placeholder", return, end
            txt = obj.describe(d);
            obj.Info.Text = txt;
            obj.Tree.Tooltip = txt;
            % The selection is drawn light grey, on which the rail's light
            % text cannot be read: the chosen item is written dark instead.
            if ~isempty(obj.SelStyle) && obj.SelStyle <= height(obj.Tree.StyleConfigurations)
                removeStyle(obj.Tree, obj.SelStyle);
            end
            addStyle(obj.Tree, uistyle(FontColor=[0.08 0.12 0.25]), "node", n(1));
            obj.SelStyle = height(obj.Tree.StyleConfigurations);
        end

        function txt = describe(obj, d)
            if d.kind == "file"
                f = dir(d.path);
                txt = sprintf("%s\nupdated %s, %s", d.name, ...
                    string(datetime(f.datenum, ConvertFrom="datenum"), "dd MMM yyyy HH:mm"), ...
                    sizeText(f.bytes));
                return
            end
            what = obj.whatIs(d.path);
            if isfinite(d.latest)
                when = datetime(d.latest, ConvertFrom="datenum");
                txt = sprintf("%d file(s), last updated %s (%s)", d.n, ...
                    string(when, "dd MMM yyyy HH:mm"), ago(when));
            else
                txt = "empty";
            end
            if strlength(what) > 0, txt = what + newline + txt; end
        end

        function w = whatIs(obj, path)
            %WHATIS  The project layout's description of a folder, if it has one.
            w = "";
            try
                T = raman.project.layout();
                rel = replace(erase(string(path), string(obj.App.Project.Root) + filesep), ...
                    filesep, "/");
                k = find(T.Path == rel, 1);
                if ~isempty(k), w = T.What(k); end
            catch
            end
        end

        function onExpand(obj, ev)
            %ONEXPAND  List a folder's files the first time it is opened.
            obj.fillFiles(ev.Node);
        end

        function fillFiles(~, n)
            %FILLFILES  Replace a folder's placeholder by its files.
            if ~isstruct(n.NodeData) || ~isfield(n.NodeData, "path"), return, end
            kids = n.Children;
            if isempty(kids), return, end
            ph = arrayfun(@(c) isstruct(c.NodeData) && c.NodeData.kind == "placeholder", kids);
            if ~any(ph), return, end
            delete(kids(ph));
            L = dir(n.NodeData.path);
            L = L(~[L.isdir]);
            L = L(~endsWith(lower(string({L.name})), [".json" ".mat"]));
            [~, o] = sort(lower({L.name})); L = L(o);
            for k = 1:min(numel(L), 300)
                uitreenode(n, Text=L(k).name, NodeData=struct( ...
                    'path', string(fullfile(L(k).folder, L(k).name)), 'kind', "file", ...
                    'name', string(L(k).name), 'n', 0, 'latest', L(k).datenum));
            end
            if numel(L) > 300
                uitreenode(n, Text=sprintf("... and %d more", numel(L) - 300));
            end
        end

        function onOpen(obj, ev)
            n = ev.InteractionInformation.Node;
            if isempty(n) || ~isstruct(n.NodeData), return, end
            obj.open(n.NodeData);
        end

        function openSelected(obj)
            n = obj.Tree.SelectedNodes;
            if isempty(n) || ~isstruct(n(1).NodeData), return, end
            obj.open(n(1).NodeData);
        end

        function copySelected(obj)
            n = obj.Tree.SelectedNodes;
            if isempty(n) || ~isstruct(n(1).NodeData), return, end
            clipboard("copy", char(n(1).NodeData.path));
            obj.App.say("Copied %s", n(1).NodeData.path);
        end

        function open(obj, d)
            %OPEN  The folder in the system's file browser; a file is shown
            %   selected in its folder.
            if d.kind == "placeholder" || strlength(d.path) == 0, return, end
            p = char(d.path);
            try
                if ispc
                    if d.kind == "file"
                        system(sprintf('explorer /select,"%s" &', p));
                    else
                        winopen(p);
                    end
                elseif ismac
                    if d.kind == "file", system(sprintf('open -R "%s" &', p));
                    else, system(sprintf('open "%s" &', p));
                    end
                else
                    if d.kind == "file", p = fileparts(p); end
                    system(sprintf('xdg-open "%s" &', p));
                end
                obj.App.say("Opened %s", d.path);
            catch ME
                obj.App.say("Could not open %s: %s", d.path, ME.message);
            end
        end
    end
end

% =========================================================================
function s = ago(t)
d = datetime("now") - t;
m = minutes(d);
if m < 1, s = "just now";
elseif m < 60, s = sprintf("%d min ago", floor(m));
elseif m < 24*60, s = sprintf("%d h ago", floor(m/60));
elseif m < 7*24*60, s = sprintf("%d days ago", floor(m/1440));
else, s = string(t, "dd MMM yyyy");
end
end

function s = sizeText(b)
if b < 1024, s = b + " B";
elseif b < 1024^2, s = sprintf("%.1f kB", b/1024);
else, s = sprintf("%.1f MB", b/1024^2);
end
end

function refreshLater(tree)
% The deferred refresh. A plain function, not a method: the tree may have
% been deleted while the timer waited, and a method call on a deleted
% object fails before any check inside it could run.
if isvalid(tree), tree.refreshIfAlive(); end
end
