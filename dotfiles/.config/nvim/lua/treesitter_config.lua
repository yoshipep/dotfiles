-- Treesitter (main branch)

require('nvim-treesitter').install({
  "c", "cpp", "python", "bash", "lua", "vim", "vimdoc",
  "markdown", "markdown_inline", "latex", "rust",
  "json", "yaml", "toml", "html", "css", "javascript",
  "make", "cmake", "dockerfile", "gitignore", "gitcommit", "diff", "regex"
})

vim.api.nvim_create_autocmd('FileType', {
  pattern = {
    "c", "cpp", "python", "bash", "sh", "lua", "vim", "help",
    "markdown", "rust", "json", "yaml", "toml",
    "html", "css", "javascript", "make", "cmake", "dockerfile"
  },
  callback = function()
    pcall(vim.treesitter.start)
    -- ts indent misplaces a fresh // line (O in a class body); cindent doesn't
    if vim.bo.filetype == "c" or vim.bo.filetype == "cpp" then
      vim.bo.indentexpr = ""
      vim.bo.cindent = true
    else
      vim.bo.indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
    end
  end,
})

-- Highlight only (no indent queries). tex is left to VimTeX's own syntax.
vim.api.nvim_create_autocmd('FileType', {
  pattern = { "gitignore", "gitcommit", "diff" },
  callback = function() pcall(vim.treesitter.start) end,
})
