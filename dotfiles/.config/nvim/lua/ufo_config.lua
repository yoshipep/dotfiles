-- nvim-ufo: folds from Treesitter (indentation where there's no parser), closed folds show the
-- line count, errors, warnings and the closing line; zp peeks into a fold without opening it.

local ufo = require('ufo')

local function fold_line(virt_text, lnum, end_lnum, width, truncate)
    local errors, warnings = 0, 0
    for l = lnum - 1, end_lnum - 1 do
        for _, d in ipairs(vim.diagnostic.get(0, { lnum = l })) do
            if d.severity == vim.diagnostic.severity.ERROR then
                errors = errors + 1
            elseif d.severity == vim.diagnostic.severity.WARN then
                warnings = warnings + 1
            end
        end
    end
    local closing = vim.trim(vim.api.nvim_buf_get_lines(0, end_lnum - 1, end_lnum, false)[1] or '')

    local suffix = {
        { ('  ↙ %d lines'):format(end_lnum - lnum + 1), 'MoreMsg' },
    }
    if errors > 0 then
        table.insert(suffix, { ('  ✘ %d'):format(errors), 'DiagnosticError' })
    end
    if warnings > 0 then
        table.insert(suffix, { ('  ⚠ %d'):format(warnings), 'DiagnosticWarn' })
    end
    table.insert(suffix, { '  ' .. closing, 'MoreMsg' })

    -- Truncate the first line so the suffix always fits
    local suffix_width = 0
    for _, chunk in ipairs(suffix) do
        suffix_width = suffix_width + vim.fn.strdisplaywidth(chunk[1])
    end
    local target = width - suffix_width
    local result, cur = {}, 0
    for _, chunk in ipairs(virt_text) do
        local text, w = chunk[1], vim.fn.strdisplaywidth(chunk[1])
        if cur + w > target then
            text = truncate(text, target - cur)
            w = vim.fn.strdisplaywidth(text)
        end
        table.insert(result, { text, chunk[2] })
        cur = cur + w
        if cur >= target then
            break
        end
    end
    vim.list_extend(result, suffix)
    return result
end

ufo.setup({
    provider_selector = function()
        return { 'treesitter', 'indent' }
    end,
    fold_virt_text_handler = fold_line,
})

-- ufo keeps 'foldlevel' fixed, so close/open all goes through it
vim.keymap.set('n', 'zR', ufo.openAllFolds, { desc = 'Open all folds' })
vim.keymap.set('n', 'zM', ufo.closeAllFolds, { desc = 'Close all folds' })
-- In the peek window: <Tab> moves into it, q closes it
vim.keymap.set('n', 'zp', ufo.peekFoldedLinesUnderCursor, { desc = 'Peek into fold' })
