-- which-key: after a prefix key (<leader>, g, z, <C-w>, ", ') pops up the keys that can follow

require('which-key').setup({
    delay = 500, -- ms before the popup; typing the full sequence faster never shows it
    spec = {
        -- Names for the <leader> groups (the keys themselves are defined elsewhere)
        { '<leader>b', group = 'build' },
        { '<leader>L', group = 'LSP lists' },
        { '<leader>m', group = 'markdown' },
        { '<leader>t', group = 'todo' },
    },
})
