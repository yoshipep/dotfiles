-- lualine: statusline (airline's layout) and a buffer tabline. Colors follow the colorscheme.

-- Hunk counts from gitsigns instead of lualine running its own git diff
local function gitsigns_diff()
    local g = vim.b.gitsigns_status_dict
    if g then
        return { added = g.added, modified = g.changed, removed = g.removed }
    end
end

require('lualine').setup({
    options = {
        theme = 'auto',
        globalstatus = false, -- one statusline per window, like airline
    },
    sections = {
        lualine_a = { 'mode' },
        lualine_b = { 'branch', { 'diff', source = gitsigns_diff }, 'diagnostics' },
        lualine_c = { { 'filename', path = 1 } }, -- path relative to the cwd
        lualine_x = { 'encoding', 'fileformat', 'filetype' },
        lualine_y = { 'progress' },
        lualine_z = { '%l/%L:%c' }, -- current line / total lines : column, like airline
    },
    tabline = {
        lualine_a = { 'buffers' },
        lualine_z = {
            {
                'tabs',
                cond = function() -- only when there's more than one tab
                    return vim.fn.tabpagenr('$') > 1
                end,
            },
        },
    },
})
