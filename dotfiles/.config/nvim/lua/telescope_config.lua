-- Telescope

require('telescope').setup{
  defaults = {
    file_ignore_patterns = { "node_modules", ".git/", "*.o", "*.a", "*.so" },
    layout_strategy = 'horizontal',
    layout_config = {
      horizontal = {
        preview_width = 0.55,
      },
    },
  },
  extensions = {
    fzf = {
      fuzzy = true,
      override_generic_sorter = true,
      override_file_sorter = true,
      case_mode = "smart_case",
    },
    -- vim.ui.select (code actions, ...) as a small picker
    ["ui-select"] = { require('telescope.themes').get_dropdown() },
  }
}
require('telescope').load_extension('fzf')
require('telescope').load_extension('ui-select')
