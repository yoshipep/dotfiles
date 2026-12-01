" ============================================================================
" KEYBINDINGS
" ============================================================================
" LSP keys (gd, gy, gi, gr, K, <leader>rn, <leader>a/ac/qf, <leader>[ ], <leader>La/Lo/Ls,
" clangd only: <leader>o/O header <-> source) are buffer-local, set when a language server attaches:
" see lua/lsp_config.lua.

" --- File Operations ---
" Refresh current file
nnoremap <F5> :e <CR>
" Write current file
nnoremap <C-S> :w <CR>
" Quit VIM
nnoremap <C-Q> :q <CR>
nnoremap <C-n> :enew<CR>
" Close current buffer; <M-W> discards changes
nnoremap <M-w> :bwipeout <CR>
nnoremap <M-W> :bwipeout!<CR>

" --- Configuration ---
" Edit base.vim and cd to its directory
nnoremap <leader>s :edit ~/.config/nvim/base.vim <bar> lcd %:p:h<CR>
" Reload base.vim configuration
nnoremap <leader>r :source ~/.config/nvim/base.vim<CR>

" --- Buffer Navigation ---
nnoremap <silent> <C-J> :bprevious <CR>
nnoremap <silent> <C-K> :bnext <CR>
nmap <leader>1 <Plug>AirlineSelectTab1
nmap <leader>2 <Plug>AirlineSelectTab2
nmap <leader>3 <Plug>AirlineSelectTab3
nmap <leader>4 <Plug>AirlineSelectTab4
nmap <leader>5 <Plug>AirlineSelectTab5
nmap <leader>6 <Plug>AirlineSelectTab6
nmap <leader>7 <Plug>AirlineSelectTab7
nmap <leader>8 <Plug>AirlineSelectTab8
nmap <leader>9 <Plug>AirlineSelectTab9

" --- Window/Split Navigation ---
nnoremap <silent> <leader>k :wincmd k<CR>
nnoremap <silent> <leader>j :wincmd j<CR>
nnoremap <silent> <leader>h :wincmd h<CR>
nnoremap <silent> <leader>l :wincmd l<CR>

" --- Arrow keys off in normal mode (use h/j/k/l) ---
nnoremap <Up> <Nop>
nnoremap <Down> <Nop>
nnoremap <Left> <Nop>
nnoremap <Right> <Nop>

" --- Word Manipulation ---
" Remove backwards to the first non-blank character (keeps the indentation)
nnoremap Q d^

" --- Search ---
" Search next / previous instance of current word
nnoremap <C-F> *
nnoremap <C-D> #

" --- Clipboard-friendly Delete/Paste ---
" Delete without yanking (normal / visual)
nnoremap <leader>d "_d
vnoremap <leader>d "_d
" Paste without yanking
vnoremap <leader>p "_dP

" --- Neo-tree ---
nnoremap <silent> <leader>e :Neotree toggle<CR>

" --- Documentation Generator (Doge) ---
nmap <silent> <leader>dg <Plug>(doge-generate)

" --- LaTeX ---
nnoremap <F2> :set spelllang=en_us<CR>:lua require('lsp_config').set_ltex_language('en-US')<CR>
nnoremap <F3> :set spelllang=es_es<CR>:lua require('lsp_config').set_ltex_language('es')<CR>
nnoremap <leader>c <Plug>(vimtex-compile)
nnoremap <leader>v :VimtexView<CR>

" --- Telescope ---
nnoremap <leader>f <cmd>Telescope find_files<cr>
nnoremap <leader>g <cmd>Telescope live_grep<cr>

" --- Clipboard ---
nnoremap <leader>cp :let @+=expand('%:p')<CR>

" --- vim-fugitive ---
nnoremap <silent> <leader>G :Git<CR>

" --- gitsigns.nvim ---
nnoremap <silent> <leader>ph :Gitsigns preview_hunk<CR>
nnoremap <silent> <leader>rh :Gitsigns reset_hunk<CR>
nnoremap <silent> ]c :Gitsigns next_hunk<CR>
nnoremap <silent> [c :Gitsigns prev_hunk<CR>

" --- todo-comments.nvim ---
nnoremap <silent> ]t <cmd>lua require('todo-comments').jump_next()<CR>
nnoremap <silent> [t <cmd>lua require('todo-comments').jump_prev()<CR>
nnoremap <silent> <leader>tt <cmd>TodoTelescope<CR>
nnoremap <silent> <leader>tf <cmd>TodoTelescope cwd=%:p:h<CR>
nnoremap <silent> <leader>tq <cmd>TodoQuickFix<CR>
nnoremap <silent> <leader>tl <cmd>TodoLocList<CR>
