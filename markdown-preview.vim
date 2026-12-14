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

" ========== Folding by heading ==========

" Headings of the markdown lines a:content as a list of
" {'lnum': line of the heading text, 'level': 1-6, 'title': heading text}.
" Knows ATX (# ...) and setext (underlined) headings, and skips fenced code
" blocks and the front matter.
function! s:SourceHeadings(content)
  let l:headings = []
  let l:count = len(a:content)
  let l:idx = 0

  " Front matter: its closing --- must not be taken for a setext underline
  if l:count > 0 && a:content[0] =~# '^---\s*$'
    let l:end = match(a:content, '^\%(---\|\.\.\.\)\s*$', 1)
    if l:end > 0
      let l:idx = l:end + 1
    endif
  endif
  let l:first = l:idx

  let l:fence = ''
  while l:idx < l:count
    let l:line = a:content[l:idx]
    let l:idx += 1

    if l:fence !=# ''
      " Closed by a fence of the same character that is at least as long
      if l:line =~# '^ \{0,3}' . l:fence[0] . '\{' . len(l:fence) . ',}\s*$'
        let l:fence = ''
      endif
      continue
    endif
    let l:fence = matchstr(l:line, '^ \{0,3}\zs\%(`\{3,}\|\~\{3,}\)')
    if l:fence !=# ''
      continue
    endif

    let l:atx = matchlist(l:line, '^ \{0,3}\(#\{1,6}\)\%(\s\+\(.\{-}\)\)\?\%(\s\+#\+\)\?\s*$')
    if !empty(l:atx)
      call add(l:headings, {'lnum': l:idx, 'level': len(l:atx[1]), 'title': l:atx[2]})
      continue
    endif

    " Setext: an underline right below a line of plain paragraph text
    if l:idx - 2 >= l:first && l:line =~# '^ \{0,3}\%(=\+\|-\+\)\s*$'
      let l:above = a:content[l:idx - 2]
      if l:above =~# '\S' && l:above !~# '^\s*\%([-*+>|#]\|\d\+[.)]\s\|`\{3,}\|\~\{3,}\)'
            \ && (empty(l:headings) || l:headings[-1].lnum != l:idx - 2)
        call add(l:headings, {'lnum': l:idx - 1,
              \ 'level': l:line =~# '=' ? 1 : 2,
              \ 'title': substitute(l:above, '^\s*\|\s*$', '', 'g')})
      endif
    endif
  endwhile
  return l:headings
endfunction

" Lines of the current buffer (a preview of a:content) that are headings,
" as a dictionary of line number to heading level
function! s:PreviewHeadingLevels(content, rendered)
  let l:levels = {}
  let l:headings = s:SourceHeadings(a:content)
  if !a:rendered
    " The raw fallback shows the source lines as they are
    for l:heading in l:headings
      let l:levels[l:heading.lnum] = l:heading.level
    endfor
    return l:levels
  endif

  " glow shows the headings of level 2 and below with their # marks, at the
  " left margin (code is indented more, quotes have a bar in front)
  let l:lines = getline(1, '$')
  let l:lnum = 0
  for l:line in l:lines
    let l:lnum += 1
    let l:marks = matchstr(l:line, '^  \zs#\{2,6}\ze \S')
    if l:marks !=# ''
      let l:levels[l:lnum] = len(l:marks)
    endif
  endfor

  " A level 1 heading is a colored bar without any mark: one more column
  " of indent, then the title. Tell it from other lines indented like that
  " (table rows) by looking for the titles in the order of the source.
  let l:idx = 0
  for l:heading in filter(l:headings, 'v:val.level == 1')
    " The part of the title that is rendered literally for sure
    let l:plain = substitute(matchstr(l:heading.title, '^[^`*_~\[\]<>!\\&]*'), '\s\+$', '', '')
    let l:found = l:idx
    while l:found < len(l:lines)
      let l:line = l:lines[l:found]
      if l:line =~# '^   \S' && !has_key(l:levels, l:found + 1)
            \ && strpart(l:line, 3, len(l:plain)) ==# l:plain
        break
      endif
      let l:found += 1
    endwhile
    " A title that does not turn up is skipped without losing the place
    if l:found < len(l:lines)
      let l:levels[l:found + 1] = 1
      let l:idx = l:found + 1
    endif
  endfor
  return l:levels
endfunction

" 'foldexpr' of a preview: a fold starts at each heading and lasts until
" the next heading of the same or a higher level
function! MarkdownPreviewFoldExpr(lnum)
  let l:level = get(get(b:, 'markdown_preview_fold_levels', {}), a:lnum, 0)
  return l:level ? '>' . l:level : '='
endfunction

" 'foldtext' of a preview: the heading as it is, and the size of the fold
function! MarkdownPreviewFoldText()
  let l:heading = substitute(getline(v:foldstart), '[[:space:] ]\+$', '', '')
  return l:heading . '  [+' . (v:foldend - v:foldstart) . ' lines] '
endfunction

" Text that identifies each heading of the current preview: its line with
" the number of earlier headings that look the same, for those that repeat.
" Returns a dictionary of line number to that text.
function! s:PreviewHeadingKeys()
  let l:keys = {}
  let l:seen = {}
  for l:lnum in sort(map(keys(b:markdown_preview_fold_levels), 'str2nr(v:val)'), 'n')
    let l:text = substitute(getline(l:lnum), '^\s*\|[[:space:] ]*$', '', 'g')
    let l:seen[l:text] = get(l:seen, l:text, 0) + 1
    let l:keys[l:lnum] = l:seen[l:text] . ':' . l:text
  endfor
  return l:keys
endfunction

" Called in a preview: the headings whose folds are closed now (as the
" texts of s:PreviewHeadingKeys()), to be given to s:SetupPreviewFolds() of
" the preview that replaces this one
function! s:ClosedPreviewFolds()
  if !exists('b:markdown_preview_fold_levels')
    return []
  endif
  let l:closed = []
  for [l:lnum, l:key] in items(s:PreviewHeadingKeys())
    if foldclosed(l:lnum) == l:lnum
      call add(l:closed, l:key)
    endif
  endfor
  return l:closed
endfunction

" Called in a preview that was just displayed: make its sections foldable
" with the usual fold commands (za, zc, zo, zM, zR, zj, zk, ...). All folds
" start open, except the ones of the headings in a:closed.
" g:markdown_preview_fold = 0 turns the folding off.
function! s:SetupPreviewFolds(content, rendered, closed)
  if !has('folding') || !get(g:, 'markdown_preview_fold', 1)
    return
  endif
  let b:markdown_preview_fold_levels = s:PreviewHeadingLevels(a:content, a:rendered)

  setlocal foldmethod=expr foldexpr=MarkdownPreviewFoldExpr(v:lnum)
  setlocal foldtext=MarkdownPreviewFoldText() foldlevel=99 foldminlines=0
  setlocal foldenable

  if empty(a:closed)
    return
  endif
  " From the bottom, so that the folds inside a closed one close as well
  let l:keys = s:PreviewHeadingKeys()
  for l:lnum in reverse(sort(map(keys(l:keys), 'str2nr(v:val)'), 'n'))
    if index(a:closed, l:keys[l:lnum]) >= 0 && foldlevel(l:lnum) > 0
      execute l:lnum . 'foldclose'
    endif
  endfor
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
  " The line may be inside a closed fold
  if has('folding')
    normal! zv
  endif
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

" ========== Split preview ==========

" Number of the split preview window in the current tab page, or 0
function! s:SplitPreviewWinnr()
  for winnr in range(1, winnr('$'))
    if getwinvar(winnr, 'is_markdown_preview', 0)
      return winnr
    endif
  endfor
  return 0
endfunction

" Window IDs [preview, source] of the split preview in the current tab page.
" Gives an error message and returns [0, 0] unless both windows exist.
function! s:SplitPreviewWindows()
  let l:preview_winnr = s:SplitPreviewWinnr()
  if l:preview_winnr == 0
    echohl ErrorMsg | echo 'MarkdownPreview: no split preview is open' | echohl None
    return [0, 0]
  endif
  let l:source_winid = getwinvar(l:preview_winnr, 'markdown_preview_source_winid', 0)
  if win_id2win(l:source_winid) == 0
    echohl ErrorMsg | echo 'MarkdownPreview: the source window is gone' | echohl None
    return [0, 0]
  endif
  return [win_getid(l:preview_winnr), l:source_winid]
endfunction

" What the split preview needs to know about the current (source) window
function! s:CaptureSource()
  return {'bufnr': bufnr('%'), 'lnum': line('.'), 'winline': winline(),
        \ 'content': getline(1, '$'), 'preview_name': s:PreviewName()}
endfunction

" Display the preview of a:source, rendered for a window of a:width columns
" and a:height rows, at the position of the source cursor. With a:split it
" goes to a new window beside the current one, otherwise it replaces the
" buffer of the current window. Returns 0 when the preview could not be
" rendered, in which case nothing has changed.
function! s:ShowSplitPreview(source, width, height, split)
  let l:rendered = s:GlowAvailable()
  " A preview that is being replaced hands its closed folds over
  let l:closed = a:split ? [] : s:ClosedPreviewFolds()

  if l:rendered
    " Render in a hidden terminal first, so the window changes only once
    " the output is complete
    let l:preview_bufnr = s:RenderPreviewBuffer(a:source.content, a:width, a:height, a:source.preview_name)
    if l:preview_bufnr == 0
      return 0
    endif
    execute (a:split ? 'rightbelow vertical sbuffer ' : 'buffer! ') . l:preview_bufnr
  else
    " Basic fallback - create buffer with content directly
    execute a:split ? 'rightbelow vnew' : 'enew!'
    call s:SetupFallbackBuffer(a:source.content)
  endif
  if a:split
    execute 'vertical resize ' . a:width
  endif

  " Wipe the preview once it is no longer displayed
  setlocal bufhidden=wipe nobuflisted
  call s:SetupPreviewFolds(a:source.content, l:rendered, l:closed)
  call s:SyncPreviewToSource(a:source.bufnr, a:source.content, a:source.lnum, a:source.winline, a:width, l:rendered)

  " Simple quit mapping - just close window and return to source
  nnoremap <buffer> q :call ToggleMarkdownPreview()<CR>
  if has('terminal') && &buftype == 'terminal'
    tnoremap <buffer> q <C-\><C-n>:call ToggleMarkdownPreview()<CR>
  endif
  return 1
endfunction

function! ToggleMarkdownPreview()
  let l:preview_winnr = s:SplitPreviewWinnr()
  if l:preview_winnr
    " Found preview window, close it and return to source
    let l:source_winid = getwinvar(l:preview_winnr, 'markdown_preview_source_winid', 0)
    execute l:preview_winnr . 'wincmd w'

    " Force close the window and its buffer
    quit!

    " Return to source window if it exists
    call win_gotoid(l:source_winid)
    return
  endif

  " No preview found, create one
  let l:source_winid = win_getid()
  if !s:ShowSplitPreview(s:CaptureSource(), float2nr(&columns * 0.5), winheight(0), 1)
    return
  endif

  " Mark this window as preview and store source
  let w:is_markdown_preview = 1
  let w:markdown_preview_source_winid = l:source_winid
endfunction

" Render the split preview again from what its source window shows now, and
" move it to the source cursor position. Works from any window and leaves
" the cursor in the window it was in.
function! ReloadMarkdownPreview()
  let [l:preview_winid, l:source_winid] = s:SplitPreviewWindows()
  if l:preview_winid == 0
    return
  endif
  let l:current_winid = win_getid()

  call win_gotoid(l:source_winid)
  let l:source = s:CaptureSource()
  call win_gotoid(l:preview_winid)
  call s:ShowSplitPreview(l:source, winwidth(0), winheight(0), 0)

  call win_gotoid(l:current_winid)
endfunction

" Move the cursor of the source window to the line that the cursor of the
" split preview is on. Works from any window and leaves the cursor in the
" window it was in.
function! SyncMarkdownSourceToPreview()
  let [l:preview_winid, l:source_winid] = s:SplitPreviewWindows()
  if l:preview_winid == 0
    return
  endif
  let l:sync = getbufvar(winbufnr(l:preview_winid), 'markdown_preview_sync')
  if winbufnr(l:source_winid) != l:sync.source_bufnr
    echohl ErrorMsg | echo 'MarkdownPreview: the source window shows another buffer (reload the preview first)' | echohl None
    return
  endif
  let l:current_winid = win_getid()

  call win_gotoid(l:preview_winid)
  let l:preview_lnum = line('.')
  let l:preview_winline = winline()
  let l:source_lnum = s:PreviewToSourceLine(l:sync, l:preview_lnum)

  call win_gotoid(l:source_winid)
  " Keep the old position in the jumplist
  normal! m'
  call s:ShowLineAt(l:source_lnum, l:preview_winline)

  call win_gotoid(l:current_winid)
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
  call s:SetupPreviewFolds(l:content, l:rendered, [])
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

" While a split preview is open, `m reloads it at the source cursor position
" and `u moves the source to the preview cursor position. Without one, the
" keys keep their meaning (jump to mark m / u).
nnoremap <silent> <expr> `m <SID>SplitPreviewWinnr() ? ":\<C-u>call ReloadMarkdownPreview()\<CR>" : '`m'
nnoremap <silent> <expr> `u <SID>SplitPreviewWinnr() ? ":\<C-u>call SyncMarkdownSourceToPreview()\<CR>" : '`u'

" Command
command! MarkdownPreviewToggle call ToggleMarkdownPreview()
command! InPlaceMarkdownPreviewToggle call ToggleMarkdownPreviewInPlace()
command! MarkdownPreviewReload call ReloadMarkdownPreview()
command! MarkdownPreviewSyncSource call SyncMarkdownSourceToPreview()
