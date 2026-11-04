" https://github.com/vim-airline/vim-airline
let g:airline_powerline_fonts = 1
let g:airline#extensions#tabline#enabled = 1
let g:airline#extensions#tabline#show_tabs = 1
let g:airline#extensions#tabline#tab_nr_type = 1
let g:airline#extensions#tabline#buffer_idx_mode = 1

" Cache the generated highlights between sessions (startup time)
let g:airline_highlighting_cache = 1

" blink.cmp floats get no airline statusline: its extra row overlaps the line being typed
augroup airline_skip_blink | au!
  au FileType blink-cmp-signature,blink-cmp-menu,blink-cmp-documentation
        \ call setbufvar(str2nr(expand('<abuf>')), 'airline_disable_statusline', 1)
augroup END
