" ========== Simple Markdown Preview Plugin ==========

" ========== Shared helpers ==========

" Whether the preview can be rendered by glow in a terminal window
function! s:GlowAvailable()
  return executable('glow') && has('terminal')
endfunction

" Write the given lines to a temporary markdown file and return its path
function! s:WriteTempMarkdown(content)
  let l:temp_file = tempname() . '.md'
  call writefile(a:content, l:temp_file)
  return l:temp_file
endfunction

" Build the glow command line (as a list) that renders a:file for a window
" that is a:win_width columns wide
function! s:GlowCommand(win_width, file)
  return ['glow', '-s', 'dark', '-w', string(max([a:win_width - 4, 20])), a:file]
endfunction

" Render a:content with glow in a hidden terminal buffer that is a:width
" columns and a:height rows, and wait until the output is complete. Returns
" the number of the terminal buffer, or 0 when glow could not be started.
function! s:RenderPreviewBuffer(content, width, height)
  let l:temp_file = s:WriteTempMarkdown(a:content)

  let l:preview_bufnr = term_start(
        \ s:GlowCommand(a:width, l:temp_file),
        \ {'hidden': 1, 'term_cols': a:width, 'term_rows': a:height,
        \  'term_name': 'Markdown Preview [' . bufname('%') . ']'})
  if l:preview_bufnr == 0
    call delete(l:temp_file)
    echoerr 'MarkdownPreview: failed to start glow'
    return 0
  endif

  " Wait for glow to finish (give up after 5 seconds)
  let l:start = reltime()
  while term_getstatus(l:preview_bufnr) =~# 'running' && reltimefloat(reltime(l:start)) < 5.0
    call term_wait(l:preview_bufnr, 20)
  endwhile
  call term_wait(l:preview_bufnr, 20)
  call delete(l:temp_file)

  return l:preview_bufnr
endfunction

" Turn the current (new, empty) buffer into a read-only scratch buffer that
" shows the raw markdown lines
function! s:SetupFallbackBuffer(content)
  setlocal buftype=nofile noswapfile nobuflisted
  call setline(1, a:content)
  setlocal ft=markdown readonly nomodifiable
endfunction

function! ToggleMarkdownPreview()
  " Check if preview window exists
  for winnr in range(1, winnr('$'))
    if getwinvar(winnr, 'is_markdown_preview', 0)
      " Found preview window, close it and return to source
      let l:source_winnr = getwinvar(winnr, 'source_winnr', 0)
      execute winnr . 'wincmd w'
      
      " Force close the window and its buffer
      quit!
      
      " Return to source window if it exists
      if l:source_winnr > 0 && l:source_winnr <= winnr('$')
        execute l:source_winnr . 'wincmd w'
      endif
      return
    endif
  endfor
  
  " No preview found, create one
  let l:source_winnr = winnr()
  let l:width = float2nr(&columns * 0.5)
  let l:content = getline(1, '$')
  
  if s:GlowAvailable()
    " Render in a hidden terminal first, so the window is opened only once
    " the output is complete
    let l:preview_bufnr = s:RenderPreviewBuffer(l:content, l:width, winheight(0))
    if l:preview_bufnr == 0
      return
    endif

    execute 'rightbelow vertical sbuffer ' . l:preview_bufnr
    execute 'vertical resize ' . l:width
  else
    " Basic fallback - create buffer with content directly
    execute 'rightbelow vnew'
    execute 'vertical resize ' . l:width

    call s:SetupFallbackBuffer(l:content)
  endif

  " Wipe the preview once its window is closed
  setlocal bufhidden=wipe nobuflisted
  normal! gg

  " Mark this window as preview and store source
  let w:is_markdown_preview = 1
  let w:source_winnr = l:source_winnr
  
  " Simple quit mapping - just close window and return to source
  nnoremap <buffer> q :call ToggleMarkdownPreview()<CR>
  if has('terminal') && &buftype == 'terminal'
    tnoremap <buffer> q <C-\><C-n>:call ToggleMarkdownPreview()<CR>
  endif
endfunction

" ========== In-place preview (no split) ==========

" Matches (:match, matchadd()) belong to the window, not the buffer, so the
" ones set for the source buffer would also be applied to the preview shown
" in the same window (e.g. a trailing-whitespace highlight painting the
" padding glow puts at the end of each line). Put them aside while the
" preview is displayed.
function! s:StashWindowMatches()
  let w:markdown_preview_saved_matches = getmatches()
  call clearmatches()
endfunction

" Give the current window its matches back. Does nothing in a window that
" has no stashed matches.
function! s:RestoreWindowMatches()
  if !exists('w:markdown_preview_saved_matches')
    return
  endif
  call clearmatches()
  call setmatches(w:markdown_preview_saved_matches)
  unlet w:markdown_preview_saved_matches
endfunction

" Replace the current window's content with the preview, and switch back to
" the markdown buffer when toggled again.
function! ToggleMarkdownPreviewInPlace()
  " Already showing an in-place preview: go back to the source buffer
  if get(b:, 'is_markdown_preview_inplace', 0)
    let l:preview_bufnr = bufnr('%')
    let l:source_bufnr = b:markdown_preview_source_bufnr
    let l:view = b:markdown_preview_source_view

    if bufexists(l:source_bufnr)
      execute 'buffer! ' . l:source_bufnr
      call winrestview(l:view)
    endif
    " Normally already wiped by bufhidden=wipe; this covers the leftovers
    if bufexists(l:preview_bufnr)
      execute 'bwipeout! ' . l:preview_bufnr
    endif
    return
  endif

  let l:source_bufnr = bufnr('%')
  let l:view = winsaveview()
  let l:content = getline(1, '$')

  if s:GlowAvailable()
    " Render in a hidden terminal first, so the window is swapped only once
    " the output is complete
    let l:preview_bufnr = s:RenderPreviewBuffer(l:content, winwidth(0), winheight(0))
    if l:preview_bufnr == 0
      return
    endif

    " 'hide' keeps the source buffer loaded even when it has unsaved changes
    execute 'hide buffer ' . l:preview_bufnr
    tnoremap <buffer> q <C-\><C-n>:call ToggleMarkdownPreviewInPlace()<CR>
  else
    " Basic fallback - show the raw content in a scratch buffer
    hide enew
    call s:SetupFallbackBuffer(l:content)
  endif

  " Wipe the preview whenever it is no longer displayed
  setlocal bufhidden=wipe nobuflisted
  normal! gg

  let b:is_markdown_preview_inplace = 1
  let b:markdown_preview_source_bufnr = l:source_bufnr
  let b:markdown_preview_source_view = l:view

  " Restore on BufWinLeave rather than in the toggle, so that leaving the
  " preview by other means (:bnext, :edit, ...) restores the matches as well
  call s:StashWindowMatches()
  autocmd BufWinLeave <buffer> call s:RestoreWindowMatches()

  nnoremap <buffer> q :call ToggleMarkdownPreviewInPlace()<CR>
endfunction

" Auto-resize preview when window is resized
function! ResizeMarkdownPreview()
  for winnr in range(1, winnr('$'))
    if getwinvar(winnr, 'is_markdown_preview', 0)
      let l:width = float2nr(&columns * 0.5)
      execute winnr . 'wincmd w'
      execute 'vertical resize ' . l:width
      execute 'wincmd p'
      return
    endif
  endfor
endfunction

" Set up auto-resize
augroup MarkdownPreview
  autocmd!
  autocmd VimResized * call ResizeMarkdownPreview()
augroup END

" Command
command! MarkdownPreviewToggle call ToggleMarkdownPreview()
command! InPlaceMarkdownPreviewToggle call ToggleMarkdownPreviewInPlace()
