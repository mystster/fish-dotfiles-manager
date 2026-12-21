-- dot-tui: xplr config for dotfiles management
-- Loaded via: xplr --config ~/.config/fish/dot-tui/init.lua
-- Does NOT touch ~/.config/xplr/ at all.

version = "1.0.0"

-- Show dotfiles by default (this tool manages dotfiles)
xplr.config.general.show_hidden = true

-- --------------------------------------------------------------------------
-- Script directory resolution
-- Load bundled plugins relative to this file regardless of cwd.
-- --------------------------------------------------------------------------
local script_path = debug.getinfo(1, "S").source
if script_path:sub(1, 1) == "@" then
    script_path = script_path:sub(2)
end
local script_dir = script_path:match("(.*/)") or "./"

-- -----------------------------------------------------------------------------
-- Dot status cache
-- Populated once at startup from environment variables passed by dot-tui.fish:
-- DOT_TRACKED_FILE : path to tmp file listing git-tracked files (one per line)
-- DOT_GITIGNORE_FILE path to ~/.gitignore (to parse whitelisted paths)
-- -----------------------------------------------------------------------------

-- Status constants
local STATUS = {
    IGNORED_UNTRACKED = "ignored_untracked",     -- .gitignore not whitelisted / git untracked (normal)
    FREE_UNTRACKED = "free_untracked",           -- .gitignore whitelisted / git untracked (unusual)
    TRACKED_WHITELISTED = "tracked_whitelisted", -- .gitignore whitelisted / git tracked (normal managed)
    TRACKED_IGNORED = "tracked_ignored",         -- .gitignore not whitelisted / git tracked (irregular!)
}

-- Icon + color for each status
local STATUS_DISPLAY = {
    [STATUS.IGNORED_UNTRACKED] = { icon = "○", style = { add_modifiers = { "Dim"}}},
    [STATUS.FREE_UNTRACKED] = { icon = "?", style = { fg = "Yellow"}},
    [STATUS.TRACKED_WHITELISTED] = { icon = "✓", style = { fg = "Green" } },
    [STATUS.TRACKED_IGNORED] = { icon = "⚠", style = { fg = "Red", add_modifiers = { "Bold" }}},
}

-- Filter mode constants
local FILTER = {
    ALL = "all",
    TRACKED = "tracked",
    ISSUES = "issues",
}

-- Global dot state (shared with Lua callbacks)
local dot = {
    tracked = {}, -- absolute_path → true
    whitelisted = {}, -- absolute_path → true
    home = (os.getenv("HOME") or ""):gsub("/+$", ""),
    filter_mode = FILTER.ALL,
    status_cache= {}, -- absolute_path STATUS constant
}

-- -----------------------------------------------------------------------------
-- Load tracked files from env-supplied tmp file
-- -----------------------------------------------------------------------------
local function load_tracked()
    local f = os.getenv("DOT_TRACKED_FILE")
    if not f then return end
    local fh = io.open(f, "r")
    if not fh then return end
    for line in fh:lines() do
        local trimmed = line:match("^%s*(.-)%s*$") -- trim
        if trimmed ~= "" then
            -- git ls-files paths are relative to HOME (work-tree)
            dot.tracked[dot.home .. "/" .. trimmed] = true
        end
    end
    fh:close()
end

-- -----------------------------------------------------------------------------
-- load whitelisted files by parsing ~/.gitignore for "!/..." lines
-- -----------------------------------------------------------------------------
local function load_whitelisted()
    local f = os.getenv("DOT_GITIGNORE_FILE")
    if not f then return end
    local fh = io.open(f, "r")
    if not fh then return end
    for line in fh:lines() do
        -- Match lines like "!/.config/fish/config.fish"
        local rel = line:match("^!/(.+)$")
        if rel then
            dot.whitelisted[dot.home .. "/".. rel] = true
        end
    end
    fh:close()
end

load_tracked()
load_whitelisted()

-- -----------------------------------------------------------------------------
-- Status determination
-- -----------------------------------------------------------------------------
local function get_status(absolute_path)
    if dot.status_cache[absolute_path] then
        return dot.status_cache[absolute_path]
    end
    local tracked = dot.tracked[absolute_path] == true
    local whitelisted = dot.whitelisted[absolute_path] == true
    local s
    if tracked and whitelisted then
        s = STATUS.TRACKED_WHITELISTED
    elseif tracked and not whitelisted then
        s = STATUS.TRACKED_IGNORED
    elseif not tracked and whitelisted then
        s = STATUS.FREE_UNTRACKED
    else
        s = STATUS.IGNORED_UNTRACKED
    end
    dot.status_cache[absolute_path] = s
    return s
end

-- -----------------------------------------------------------------------------
-- Custom render_node: prepend status icon to the standard filename rendering
-- -----------------------------------------------------------------------------
local tree_view_plugin = dofile(script_dir .. "tree-view.xplr/init.lua")
local original_render_node = tree_view_plugin.render_node

local function strip_ansi(str)
    return (str:gsub("\27%[[0-9;]*m", ""))
end

local function dot_render_node(node)
    if node.is_dir then
        return original_render_node(node)
    end
    local status = get_status(node.absolute_path)
    local display = STATUS_DISPLAY[status] or STATUS_DISPLAY[STATUS.IGNORED_UNTRACKED]
    local icon = xplr.util.paint(display.icon, display.style)
    local base = icon .. " " .. original_render_node(node)

    -- Apply filter: dim non-matching files (tree structure stays intact)
    local visible = true
    if dot.filter_mode == FILTER.TRACKED then
        visible = (status == STATUS.TRACKED_WHITELISTED)
    elseif dot.filter_mode == FILTER.ISSUES then
        visible = (status == STATUS.TRACKED_IGNORED or status == STATUS.FREE_UNTRACKED)
    end
    if not visible then
        -- Strip existing ANSI codes so Dim/DarkGray applies uniformly
        return xplr.util.paint(strip_ansi(base), { add_modifiers = { "Dim" }, fg = "DarkGray" })
    end
    return base
end

-- -----------------------------------------------------------------------------
-- Tree-view plugin setup (use as default layout, tree starts at HOME)
-- -----------------------------------------------------------------------------
tree_view_plugin.setup({
    as_default_layout = true,
    render_node = dot_render_node,
    -- Disable esc toggle so we don't accidentally leave the layout
    toggle_layout_key = "ctrl-t",
    -- Use standard keys for tree navigation
    toggle_expansion_key = "o",
    toggle_expansion_all_key = "O",
    focus_next_key = "]",
    focus_prev_key = "[",
})
-- -----------------------------------------------------------------------------
-- Filter mode: cycle through ALL -> TRACKED -> ISSUES -> ALL
-- xplr's built-in filters only match on path strings and cannot check our
-- dot status. Instead we keep all nodes visible in the tree (preserving
-- tree-view.xplr's internal index) and dim non-matching entries in
-- dot_render_node below.
-- -----------------------------------------------------------------------------
xplr.fn.custom.dot_cycle_filter = function(_)
    if dot.filter_mode == FILTER.ALL then
        dot.filter_mode = FILTER.TRACKED
    elseif dot.filter_mode == FILTER.TRACKED then
        dot.filter_mode = FILTER.ISSUES
    else
        dot.filter_mode = FILTER.ALL
    end
    return { "Refresh" }
end

-- -----------------------------------------------------------------------------
-- Toggle dot management for focused file (Space key)
-- Calls external fish helper via pipe to avoid blocking xplr
-- -----------------------------------------------------------------------------
xplr.fn.custom.dot_toggle = function(app)
    if not app.focused_node then return end
    local node = app.focused_node
    if node.is_dir then return end

    local path = node.absolute_path
    local status = get_status(path)

    -- Determine action
    local action
    if status == STATUS.IGNORED_UNTRACKED or status == STATUS.FREE_UNTRACKED then
        action = "add"
    elseif status == STATUS.TRACKED_WHITELISTED or status == STATUS.TRACKED_IGNORED then
        action = "remove"
    end
    if not action then return end

    -- Build relative path from HOME
    local rel = path
    if dot.home ~= "" and path:sub(1, #dot.home + 1) == dot.home .. "/" then
        rel = path:sub(#dot.home + 2)
    end

    -- Write action to xplr pipe so fish can process it
    -- We use Calllua to write to a named pipe that dot-tui.fish reads
    local pipe_path = os.getenv("DOT_ACTION_PIPE")
    if pipe_path then
        local pf = io.open(pipe_path, "w")
        if pf then
            pf:write(action.. "\n" .. rel .. "\n")
            pf:close()
        end
    end

    -- Optimistically update local cache
    if action == "add" then
        dot.tracked[path] = true
        dot.whitelisted[path] = true
    else
        dot.tracked[path] = nil
        dot.whitelisted [path] = nil
    end
    dot.status_cache[path] = nil -- force recalculation
    return { "Refresh" }
end

-- -----------------------------------------------------------------------------
-- Key_bindings
-- -----------------------------------------------------------------------------
-- Space: toggle_dot_management
xplr.config.modes.builtin.default.key_bindings.on_key.space = {
    help = "toggle dot management",
    messages = {
        { CallLuaSilently = "custom.dot_toggle" },
    },
}

-- f: cycle filter (all/tracked /issues)
xplr.config.modes.builtin.default.key_bindings.on_key.f = {
    help = "cycle filter (all/tracked/issues)",
    messages = {
        { CallLuaSilently = "custom.dot_cycle_filter" },
    },
}

-- q/ctrl-c: quit
xplr.config.modes.builtin.default.key_bindings.on_key.q = {
    help = "quit",
    messages = { "Quit" },
}

-- -----------------------------------------------------------------------------
-- Status bar: show current filter mode
-- -----------------------------------------------------------------------------
xplr.fn.custom.dot_status_bar = function(_)
    local filter_label = ({
        [FILTER.ALL] = "all",
        [FILTER.TRACKED] = "tracked only",
        [FILTER.ISSUES] = "issues only",
    })[dot.filter_mode] or "all"

    local icons = "○=unmanaged ✓=managed ⚠=needs fix ?=unusual"
    local keys = "[Space]=toggle [f]=filter(" .. filter_label .. ") [o]=expand [q]=quit"

    return {
        CustomParagraph = {
            ui = {
                title = { format = " dot-tui " },
                borders = { "Top" },
                style = {},
            },
            body = icons .. "\n" .. keys,
        },
    }
end

-- Show fullscreen tree view above our compact custom status bar
xplr.config.layouts.builtin.default = {
    Vertical = {
        config = {
            constraints = {
                { Min = 1 },
                { Length = 4 },
            },
        },
        splits = {
            xplr.config.layouts.custom.tree_view_fullscreen,
            { Dynamic = "custom.dot_status_bar" },
        },
    },
}
