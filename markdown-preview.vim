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

" Buffer name for the preview of the current buffer
function! s:PreviewName()
  return 'Markdown Preview [' . bufname('%') . ']'
endfunction

" Render a:content with glow in a hidden terminal buffer named a:name that
" is a:width columns and a:height rows, and wait until the output is
" complete. Returns
" the number of the terminal buffer, or 0 when glow could not be started.
function! s:RenderPreviewBuffer(content, width, height, name)
  let l:temp_file = s:WriteTempMarkdown(a:content)

  let l:preview_bufnr = term_start(
        \ s:GlowCommand(a:width, l:temp_file),
        \ {'hidden': 1, 'term_cols': a:width, 'term_rows': a:height,
        \  'term_name': a:name})
  if l:preview_bufnr == 0
    call delete(l:temp_file)
    echoerr 'MarkdownPreview: failed to start glow'
    return 0
  endif

  " Wait for glow to finish (give up after 5 seconds)
  let l:start = reltime()
  while term_getstatus(l:preview_bufnr) =~# 'running' && reltimefloat(reltime(l:start)) < 5.0
    call term_wait(l:preview_bufnr, 5)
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

" ========== Position sync between source and preview ==========

" Preview line that shows source line a:lnum of a:content, or 0 when it
" could not be determined. Rendering only the lines up to a:lnum ends with
" the line in question, so the answer is the last line of that output. It
" is rendered in a terminal like the preview itself, because glow wraps
" some lines differently when its output is not a terminal.
function! s:SourceToPreviewLine(content, lnum, win_width)
  let l:bufnr = s:RenderPreviewBuffer(a:content[: a:lnum - 1], a:win_width, 24, 'Markdown Preview [measure]')
  if l:bufnr == 0
    return 0
  endif
  let l:lines = getbufline(l:bufnr, 1, '$')
  execute 'bwipeout! ' . l:bufnr

  " Skip the margin glow leaves below the output
  let l:last = len(l:lines)
  while l:last > 1 && l:lines[l:last - 1] =~# '^\s*$'
    let l:last -= 1
  endwhile
  return l:last
endfunction

" Put the cursor on line a:lnum of the current window, a:winline screen
" lines below the top of the window
function! s:ShowLineAt(lnum, winline)
  let l:lnum = min([max([a:lnum, 1]), line('$')])
  call winrestview({'lnum': l:lnum, 'col': 0,
        \ 'topline': max([l:lnum - a:winline + 1, 1])})
endfunction

" Called in a preview that was just displayed: move it to the place that
" corresponds to the source position (a:source_lnum, shown a:source_winline
" screen lines below the top of its window) and remember how the two relate.
" a:rendered tells whether the preview is glow output or the raw fallback.
function! s:SyncPreviewToSource(source_bufnr, content, source_lnum, source_winline, win_width, rendered)
  let l:last = max([prevnonblank(line('$')), 1])

  let l:lnum = a:rendered ? s:SourceToPreviewLine(a:content, a:source_lnum, a:win_width) : a:source_lnum
  if l:lnum == 0
    " glow failed for the partial content: fall back to the proportion
    let l:lnum = a:source_lnum * l:last / len(a:content)
  endif
  call s:ShowLineAt(l:lnum, a:source_winline)

  let b:markdown_preview_sync = {
        \ 'source_bufnr': a:source_bufnr,
        \ 'win_width': a:win_width,
        \ 'rendered': a:rendered,
        \ 'source_lnum': a:source_lnum,
        \ 'preview_lnum': line('.'),
        \ 'preview_last': l:last,
        \ }
endfunction

" Source line shown at line a:preview_lnum of the preview described by
" a:sync (the b:markdown_preview_sync of that preview). It does not depend
" on the current buffer or window.
"
" The first estimate interpolates between the position the preview was
" opened at and the ends of the buffers. Unless turned off with
" g:markdown_preview_refine_position, it is then corrected by rendering up
" to the estimated line and comparing, at most s:refine_max_renders times.
let s:refine_max_renders = 3

function! s:PreviewToSourceLine(sync, preview_lnum)
  let l:content = getbufline(a:sync.source_bufnr, 1, '$')
  let l:source_last = len(l:content)
  if !a:sync.rendered
    " The raw fallback shows the source lines as they are
    return min([max([a:preview_lnum, 1]), l:source_last])
  endif

  " Known pairs of [source line, preview line] around the wanted line
  if a:preview_lnum <= a:sync.preview_lnum
    let l:low = [1, 1]
    let l:high = [a:sync.source_lnum, a:sync.preview_lnum]
  else
    let l:low = [a:sync.source_lnum, a:sync.preview_lnum]
    let l:high = [l:source_last, max([a:sync.preview_last, a:preview_lnum])]
  endif

  let l:renders = get(g:, 'markdown_preview_refine_position', 1) ? s:refine_max_renders : 0
  while 1
    let l:estimate = s:Interpolate(l:low, l:high, a:preview_lnum)
    if l:renders == 0 || l:high[0] - l:low[0] <= 1
      break
    endif
    let l:renders -= 1

    " Probe a line strictly between the known ones
    let l:probe = min([max([l:estimate, l:low[0] + 1]), l:high[0] - 1])
    let l:probe_preview = s:SourceToPreviewLine(l:content, l:probe, a:sync.win_width)
    if l:probe_preview == 0
      break
    elseif l:probe_preview < a:preview_lnum
      let l:low = [l:probe, l:probe_preview]
    else
      let l:high = [l:probe, l:probe_preview]
    endif
  endwhile
  return l:estimate
endfunction

" Source line for a:preview_lnum by linear interpolation between two
" [source line, preview line] pairs. A source line is rendered up to the
" preview line paired with it, so lines past a:low belong to a later one.
function! s:Interpolate(low, high, preview_lnum)
  if a:preview_lnum <= a:low[1]
    return a:low[0]
  elseif a:preview_lnum >= a:high[1]
    return a:high[0]
  endif
  let l:offset = (a:high[0] - a:low[0]) * (a:preview_lnum - a:low[1])
  let l:span = a:high[1] - a:low[1]
  " Round up
  return a:low[0] + (l:offset + l:span - 1) / l:span
endfunction

" Called in a preview: the view to give the source window so that it shows
" what the preview shows now. a:saved_view is the view the source had when
" the preview was opened; it is returned as is when the cursor has not left
" the line the preview was opened at, so that a mere open and close does not
" move anything.
function! s:SourceViewForPreview(saved_view)
  let l:sync = b:markdown_preview_sync
  if line('.') == l:sync.preview_lnum
    return a:saved_view
  endif
  let l:lnum = s:PreviewToSourceLine(l:sync, line('.'))
  return {'lnum': l:lnum, 'col': 0, 'topline': max([l:lnum - winline() + 1, 1])}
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
  let l:source_bufnr = bufnr('%')
  let l:source_lnum = line('.')
  let l:source_winline = winline()
  let l:width = float2nr(&columns * 0.5)
  let l:content = getline(1, '$')
  let l:rendered = s:GlowAvailable()
  
  if l:rendered
    " Render in a hidden terminal first, so the window is opened only once
    " the output is complete
    let l:preview_bufnr = s:RenderPreviewBuffer(l:content, l:width, winheight(0), s:PreviewName())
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
  call s:SyncPreviewToSource(l:source_bufnr, l:content, l:source_lnum, l:source_winline, l:width, l:rendered)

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
    let l:view = s:SourceViewForPreview(b:markdown_preview_source_view)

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
  let l:source_winline = winline()
  let l:win_width = winwidth(0)
  let l:content = getline(1, '$')
  let l:rendered = s:GlowAvailable()

  if l:rendered
    " Render in a hidden terminal first, so the window is swapped only once
    " the output is complete
    let l:preview_bufnr = s:RenderPreviewBuffer(l:content, l:win_width, winheight(0), s:PreviewName())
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
  call s:SyncPreviewToSource(l:source_bufnr, l:content, l:view.lnum, l:source_winline, l:win_width, l:rendered)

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
