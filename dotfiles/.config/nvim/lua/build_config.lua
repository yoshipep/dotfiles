-- Build with ~/scripts/cbuild through overseer: output in a task buffer, errors/warnings in the
-- quickfix list. cbuild runs in the project's container when .cbuild names one, else on the host.
--   <leader>bb  build: the last command, else build= from .cbuild, else make / cmake --build build
--   <leader>bc  build with a command you type (make run, cmake --build build, ...)
--   <leader>bo  toggle overseer's task list (Enter on a task shows its full output)

local overseer = require('overseer')
overseer.setup({})

local cbuild = vim.fn.expand('~/scripts/cbuild')

-- rustc (two-line: "error[E..]: msg" + "  --> file:l:c"), gcc/clang, gas, cmake
local errorformat = table.concat({
    '%-G',
    '%-Gerror: aborting %.%#',
    '%-Gerror: could not compile %.%#',
    '%-Gwarning: %.%# generated %.%#',
    '%Eerror[E%n]: %m',
    '%Eerror: %m',
    '%Wwarning: %m',
    '%C %#--> %f:%l:%c',
    '%ECMake Error at %f:%l (%m):',
    '%ECMake Error at %f:%l%m',
    '%WCMake Warning%.%#at %f:%l (%m):',
    '%WCMake Warning%.%#at %f:%l%m',
    '%f:%l:%c: fatal %trror: %m',
    '%f:%l:%c: %trror: %m',
    '%f:%l:%c: %tarning: %m',
    '%f:%l: %trror: %m',
    '%f:%l: %tarning: %m',
    '%-G%.%#',
}, ',')

local last_cmd = {} -- project root -> last command typed with <leader>bc

-- The directory with .cbuild (container builds, or a host build= command); else nvim's cwd
local function project_root()
    return vim.fs.root(0, '.cbuild') or vim.fs.root(vim.fn.getcwd(), '.cbuild') or vim.fn.getcwd()
end

local function build(cmd)
    local root = project_root()
    if vim.fn.executable(cbuild) == 0 then
        vim.notify('build: ' .. cbuild .. ' missing (copy scripts/cbuild there)', vim.log.levels.ERROR)
        return
    end
    local args = { cbuild }
    if cmd and cmd ~= '' then
        table.insert(args, cmd) -- cbuild joins its arguments into one shell command
    end
    local task = overseer.new_task({
        name = 'build: ' .. (cmd or 'default'),
        cmd = args,
        cwd = root,
        -- Plain buffer: a terminal hard-wraps long lines, which breaks the errorformat
        strategy = { 'jobstart', use_terminal = false },
        components = {
            {
                'on_output_quickfix',
                errorformat = errorformat,
                items_only = true, -- quickfix gets the errors, not the whole log
                tail = false,
                open_on_match = true,
                close = true, -- clean build: close the previous build's quickfix
            },
            { 'open_output', on_start = 'never', on_complete = 'failure' },
            'unique', -- rerunning the same command replaces the old task
            'default',
        },
    })
    -- A failed build docks its output at the bottom; close it once a build succeeds
    task:subscribe('on_complete', function(_, status)
        if status == 'SUCCESS' then
            overseer.close()
        end
    end)
    task:start()
end

vim.keymap.set('n', '<leader>bb', function()
    build(last_cmd[project_root() or ''])
end, { desc = 'Build (last command, else build=, else make / cmake)' })

vim.keymap.set('n', '<leader>bc', function()
    local root = project_root() or ''
    vim.ui.input({ prompt = 'Build command: ', default = last_cmd[root] }, function(cmd)
        if cmd and cmd ~= '' then
            last_cmd[root] = cmd
            build(cmd)
        end
    end)
end, { desc = 'Build with a command' })

vim.keymap.set('n', '<leader>bo', '<cmd>OverseerToggle<CR>', { desc = 'Build tasks / output' })
