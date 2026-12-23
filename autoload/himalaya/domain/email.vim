" Represents the current email id being selected.
let s:id = ''

" Represents the id of the email being replied to (used to flag it as answered).
let s:reply_id = ''

" Represents the current list envelopes query.
let s:query = ''

function! himalaya#domain#email#list(...) abort
  if a:0 > 0
    call himalaya#domain#account#select(a:1)
  endif
  let account = himalaya#domain#account#current()
  let folder = himalaya#domain#folder#current()
  let page = himalaya#domain#folder#current_page()
  call himalaya#domain#email#list_with(account, folder, page, s:query)
endfunction

function! himalaya#domain#email#list_with(account, folder, page, query) abort
  let query = trim(a:query)
  let page_size = max([1, winheight(0) - 1])
  let account_arg = empty(a:account) ? '' : '--account ' . shellescape(a:account)
  if empty(query) || query ==# 'all'
    let cmd = 'envelope list --mailbox %s --page-size %d --page %d %s'
    let args = [shellescape(a:folder), page_size, a:page, account_arg]
  else
    let cmd = 'envelope search --mailbox %s --page-size %d --page %d %s %s'
    let args = [shellescape(a:folder), page_size, a:page, account_arg, query]
  endif
  call himalaya#request#json({
  \ 'cmd': cmd,
  \ 'args': args,
  \ 'msg': printf('Fetching %s envelopes', a:folder),
  \ 'on_data': {data -> s:list_with(a:folder, a:page, data)}
  \})
endfunction

function! s:format_addresses(addresses) abort
  if type(a:addresses) != v:t_list
    return ''
  endif
  let formatted = []
  for address in a:addresses
    let name = get(address, 'name', '')
    let email = get(address, 'email', '')
    if type(name) != v:t_string
      let name = ''
    endif
    if type(email) != v:t_string
      let email = ''
    endif
    if !empty(name)
      call add(formatted, printf('%s <%s>', name, email))
    elseif !empty(email)
      call add(formatted, email)
    endif
  endfor
  return join(formatted, ', ')
endfunction

function! s:format_row(cells, widths) abort
  let padded = []
  for i in range(len(a:widths))
    let cell = substitute(get(a:cells, i, ''), '[\r\n\t|]', ' ', 'g')
    call add(padded, cell . repeat(' ', max([0, a:widths[i] - strlen(cell)])))
  endfor
  return join(padded, ' | ')
endfunction

function! s:format_envelopes(data) abort
  let envelopes = type(a:data) == v:t_dict ? get(a:data, 'envelopes', []) : []
  let headers = ['ID', 'FLAGS', 'SUBJECT', 'FROM', 'DATE']
  let rows = []

  for envelope in envelopes
    let id = get(envelope, 'id', '')
    let flags = []
    for flag in get(envelope, 'flags', [])
      let iana = get(flag, 'iana', '')
      if type(iana) == v:t_string && !empty(iana)
        call add(flags, iana)
      else
        let raw = get(flag, 'raw', '')
        if type(raw) == v:t_string
          call add(flags, substitute(raw, '^\$', '', ''))
        endif
      endif
    endfor
    let subject = get(envelope, 'subject', '')
    if type(subject) != v:t_string
      let subject = ''
    endif
    let sender = s:format_addresses(get(envelope, 'from', []))
    let date = get(envelope, 'date', '')
    if type(date) != v:t_string
      let date = ''
    endif
    let date = substitute(date, 'T', ' ', '')
    let date = date[:15]
    call add(rows, [id, join(flags, ','), subject, sender, date])
  endfor

  let widths = map(copy(headers), 'strlen(v:val)')
  for row in rows
    for i in range(len(headers))
      let widths[i] = max([widths[i], strlen(get(row, i, ''))])
    endfor
  endfor

  let lines = [s:format_row(headers, widths)]
  call add(lines, join(map(copy(widths), 'repeat("-", v:val)'), '-+-'))
  for row in rows
    call add(lines, s:format_row(row, widths))
  endfor
  return lines
endfunction

function! s:list_with(folder, page, data) abort
  let buftype = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? 'file' : 'edit'
  let query = empty(trim(s:query)) ? 'all' : trim(s:query)
  execute printf('silent! %s Himalaya envelopes [%s] [%s] [page %d]', buftype, a:folder, query, a:page)
  setlocal modifiable
  silent %delete _
  let lines = s:format_envelopes(a:data)
  if !empty(lines)
    call setline(1, lines)
  endif
  setlocal filetype=himalaya-email-listing
  let &modified = 0
  execute 0
endfunction

function! himalaya#domain#email#read() abort
  let s:id = s:get_email_id_under_cursor()
  if empty(s:id) || s:id == 'ID'
    return
  endif
  let folder = himalaya#domain#folder#current()
  call himalaya#request#plain({
  \ 'cmd': 'message read %s --mailbox %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(s:id)],
  \ 'msg': printf('Fetching email %s', s:id),
  \ 'on_data': {data -> s:read(s:id, data)},
  \})
endfunction

function! s:to_lines(text) abort
  return split(substitute(a:text, "\r", '', 'g'), "\n", 1)
endfunction

function! s:read(id, email) abort
  call s:close_open_buffers('Himalaya read email')
  execute printf('silent! botright new Himalaya read email [%s]', a:id)
  setlocal modifiable
  silent %delete _
  let lines = s:to_lines(a:email)
  if !empty(lines)
    call setline(1, lines)
  endif
  setlocal filetype=himalaya-email-reading
  let &modified = 0
  execute 0
endfunction

function! himalaya#domain#email#download_attachments() abort
  let folder = himalaya#domain#folder#current()
  let id = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursor() : s:id
  if empty(id) || id == 'ID'
    return
  endif
  call himalaya#request#plain({
  \ 'cmd': 'attachment download %s --mailbox %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(id)],
  \ 'msg': 'Downloading attachments',
  \ 'on_data': {data -> himalaya#log#info(data)},
  \})
endfunction

function! himalaya#domain#email#write(...) abort
  if a:0 > 0
    call s:write('edit', a:1)
  else
    let s:reply_id = ''
    call himalaya#request#plain({
    \ 'cmd': 'message compose %s',
    \ 'args': [himalaya#domain#account#arg()],
    \ 'msg': 'Fetching new template',
    \ 'on_data': {data -> s:write('write', data)},
    \})
  endif
endfunction

function! himalaya#domain#email#reply() abort
  let folder = himalaya#domain#folder#current()
  let id = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursor() : s:id
  if empty(id) || id == 'ID'
    return
  endif
  let s:reply_id = id
  call himalaya#request#plain({
  \ 'cmd': 'message reply %s --mailbox %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(id)],
  \ 'msg': 'Fetching reply template',
  \ 'on_data': {data -> s:write(printf('reply [%s]', id), data)},
  \})
endfunction

function! himalaya#domain#email#reply_all() abort
  let folder = himalaya#domain#folder#current()
  let id = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursor() : s:id
  if empty(id) || id == 'ID'
    return
  endif
  let s:reply_id = id
  call himalaya#request#plain({
  \ 'cmd': 'message reply %s --mailbox %s --all %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(id)],
  \ 'msg': 'Fetching reply all template',
  \ 'on_data': {data -> s:write(printf('reply all [%s]', id), data)},
  \})
endfunction

function! himalaya#domain#email#forward() abort
  let folder = himalaya#domain#folder#current()
  let id = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursor() : s:id
  if empty(id) || id == 'ID'
    return
  endif
  let s:reply_id = ''
  call himalaya#request#plain({
  \ 'cmd': 'message forward %s --mailbox %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(id)],
  \ 'msg': 'Fetching forward template',
  \ 'on_data': {data -> s:write(printf('forward [%s]', id), data)},
  \})
endfunction

function! himalaya#domain#email#set_list_envelopes_query() abort
  let s:query = input('Query: ')
  call himalaya#domain#email#list()
endfunction

function! s:ensure_write_headers(lines) abort
  let lines = copy(a:lines)
  let header_end = index(lines, '')
  if header_end == -1
    let header_end = len(lines)
  endif
  let headers = header_end > 0 ? lines[:header_end - 1] : []
  let missing = []
  for name in ['From', 'To', 'Subject']
    let found = 0
    for line in headers
      if line =~? '^' . name . ':'
        let found = 1
        break
      endif
    endfor
    if !found
      call add(missing, name . ': ')
    endif
  endfor
  if !empty(missing)
    call extend(lines, missing, 0)
  endif
  return lines
endfunction

function! s:write(msg, email) abort
  let bufname = printf('Himalaya %s', a:msg)
  if a:msg == 'write'
    execute printf('silent! botright new %s', bufname)
  endif
  if winnr('$') == 1
    execute printf('silent! botright split %s', bufname)
  else
    execute printf('silent! edit %s', bufname)
  endif
  setlocal modifiable
  silent %delete _
  let lines = s:ensure_write_headers(s:to_lines(a:email))
  if !empty(lines)
    call setline(1, lines)
  endif
  setlocal filetype=himalaya-email-writing
  let &modified = 0
  if a:msg ==# 'write'
    let to_lnum = 1
    for lnum in range(1, line('$'))
      if getline(lnum) =~? '^To:'
        let to_lnum = lnum
        break
      endif
    endfor
    call cursor(to_lnum, 1)
  else
    call cursor(line('$'), 1)
  endif
endfunction

function! himalaya#domain#email#complete_contact(findstart, base) abort
  if a:findstart
    if !exists('g:himalaya_complete_contact_cmd')
      echoerr 'You must set "g:himalaya_complete_contact_cmd" to complete contacts'
      return -3
    endif

    " search for everything up to the last colon or comma
    let line_to_cursor = getline('.')[:col('.') - 1]
    let start = match(line_to_cursor, '[^:,]*$')

    " don't include leading spaces
    while start <= len(line_to_cursor) && line_to_cursor[start] == ' '
      let start += 1
    endwhile

    return start
  else
    let output = system(substitute(g:himalaya_complete_contact_cmd, '%s', a:base, ''))
    let lines = split(output, "\n")
    return map(lines, 's:line_to_complete_item(v:val)')
  endif
endfunction

function! himalaya#domain#email#save_draft() abort
  redraw
  call himalaya#log#info('Save draft [OK]')
  let &modified = 0
endfunction

function! s:after_save_draft(draft, data) abort
  call delete(a:draft)
  if !empty(a:data)
    call himalaya#log#info(a:data)
  endif
endfunction

function! s:after_send(draft, data) abort
  call delete(a:draft)
  if !empty(a:data)
    call himalaya#log#info(a:data)
  endif
  if !empty(s:reply_id)
    let reply_id = s:reply_id
    let s:reply_id = ''
    let folder = himalaya#domain#folder#current()
    call himalaya#request#plain({
    \ 'cmd': 'flag add %s --mailbox %s --flag answered %s',
    \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(reply_id)],
    \ 'msg': 'Adding answered flag',
    \ 'on_data': {data -> himalaya#log#info(data)},
    \})
  endif
endfunction

function! himalaya#domain#email#process_draft() abort
  try
    while 1
      let choice = input('(s)end, (d)raft, (q)uit or (c)ancel? ')
      let choice = tolower(choice)[0]
      redraw | echo

      if choice ==# 's'
        let draft = tempname()
        call writefile(getline(1, '$'), draft)

        call himalaya#request#plain({
        \ 'cmd': 'message send %s < %s',
        \ 'args': [himalaya#domain#account#arg(), shellescape(draft)],
        \ 'msg': 'Sending email',
        \ 'on_data': {data -> s:after_send(draft, data)},
        \})
        return
      elseif choice ==# 'd'
        let draft = tempname()
        call writefile(getline(1, '$'), draft)
        call himalaya#request#plain({
        \ 'cmd': 'message add %s --mailbox drafts --flag draft < %s',
        \ 'args': [himalaya#domain#account#arg(), shellescape(draft)],
        \ 'msg': 'Saving draft',
        \ 'on_data': {data -> s:after_save_draft(draft, data)},
        \})
        return
      elseif choice ==# 'q'
        return
      elseif choice ==# 'c'
        call himalaya#domain#email#write(join(getline(1, '$'), "\n") . "\n")
        throw 'Prompt:Interrupt'
      endif
    endwhile
  catch
    if v:exception =~ ':Interrupt$'
      call interrupt()
    else
      call himalaya#log#err(v:exception)
    endif
  endtry
endfunction

function! s:quote_ids(ids) abort
  return join(map(split(a:ids), 'shellescape(v:val)'), ' ')
endfunction

function! himalaya#domain#email#select_folder_then_copy() abort
  call himalaya#domain#folder#open_picker('himalaya#domain#email#copy')
endfunction

function! himalaya#domain#email#copy(folder) abort
  let id = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursor() : s:id
  if empty(id) || id == 'ID'
    return
  endif
  let folder = himalaya#domain#folder#current()
  call himalaya#request#plain({
  \ 'cmd': 'message copy %s --from %s --to %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(a:folder), s:quote_ids(id)],
  \ 'msg': 'Copying email',
  \ 'on_data': {data -> himalaya#domain#email#list_with(himalaya#domain#account#current(), folder, himalaya#domain#folder#current_page(), s:query)},
  \})
endfunction

function! himalaya#domain#email#select_folder_then_move() abort
  call himalaya#domain#folder#open_picker('himalaya#domain#email#move')
endfunction

function! himalaya#domain#email#move(folder) abort
  let id = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursor() : s:id
  if empty(id) || id == 'ID'
    return
  endif

  if get(g:, 'himalaya_always_confirm', 1) != 0
    let choice = input(printf('Are you sure you want to move the email %s? (y/N) ', id))
    redraw | echo
    if choice !=# 'y' | return | endif
  endif

  let folder = himalaya#domain#folder#current()
  call himalaya#request#plain({
  \ 'cmd': 'message move %s --from %s --to %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(a:folder), s:quote_ids(id)],
  \ 'msg': 'Moving email',
  \ 'on_data': {data -> himalaya#domain#email#list_with(himalaya#domain#account#current(), folder, himalaya#domain#folder#current_page(), s:query)},
  \})
endfunction

function! himalaya#domain#email#delete() abort range
  let ids = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursors(a:firstline, a:lastline) : s:id
  if empty(ids) || ids == 'ID'
    return
  endif

  if get(g:, 'himalaya_always_confirm', 1) != 0
    let choice = input(printf('Are you sure you want to delete email(s) %s? (y/N) ', ids))
    redraw | echo
    if choice !=# 'y' | return | endif
  endif

  let folder = himalaya#domain#folder#current()
  call himalaya#request#plain({
  \ 'cmd': 'message delete %s --mailbox %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), s:quote_ids(ids)],
  \ 'msg': 'Deleting email',
  \ 'on_data': {data -> himalaya#domain#email#list_with(himalaya#domain#account#current(), folder, himalaya#domain#folder#current_page(), s:query)},
  \})
endfunction

function! s:flag_args(flags) abort
  let flagsarr = split(a:flags)
  return join(map(copy(flagsarr), '"--flag " . shellescape(v:val)'), ' ')
endfunction

function! himalaya#domain#email#flag_add() abort range
  let ids = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursors(a:firstline, a:lastline) : s:id
  if empty(ids) || ids == 'ID'
    return
  endif
  let flags = input(printf("Flag to add: "), "", "custom,himalaya#domain#email#flags#complete")
  redraw | echo

  let flagargs = s:flag_args(flags)
  if empty(flagargs)
    return
  endif

  let folder = himalaya#domain#folder#current()
  call himalaya#request#plain({
  \ 'cmd': 'flag add %s --mailbox %s %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), flagargs, s:quote_ids(ids)],
  \ 'msg': 'Adding flags: ' . flags . ' to email',
  \ 'on_data': {data -> himalaya#domain#email#list_with(himalaya#domain#account#current(), folder, himalaya#domain#folder#current_page(), s:query)},
  \})
endfunction

function! himalaya#domain#email#flag_remove() abort range
  let ids = stridx(bufname('%'), 'Himalaya envelopes') == 0 ? s:get_email_id_under_cursors(a:firstline, a:lastline) : s:id
  if empty(ids) || ids == 'ID'
    return
  endif
  let flags = input(printf("Flag to remove: "), "", "custom,himalaya#domain#email#flags#complete")
  redraw | echo

  let flagargs = s:flag_args(flags)
  if empty(flagargs)
    return
  endif

  let folder = himalaya#domain#folder#current()
  call himalaya#request#plain({
  \ 'cmd': 'flag remove %s --mailbox %s %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), flagargs, s:quote_ids(ids)],
  \ 'msg': 'Removing flags:' . flags . ' from email',
  \ 'on_data': {data -> himalaya#domain#email#list_with(himalaya#domain#account#current(), folder, himalaya#domain#folder#current_page(), s:query)},
  \})
endfunction

function! s:open_message_in_browser(data) abort
  let body = get(a:data, 'html', '')
  if type(body) != v:t_string || empty(body)
    let text = get(a:data, 'text', '')
    if type(text) != v:t_string
      let text = ''
    endif
    let body = '<html><body><pre>' . escape(text, '&<>') . '</pre></body></html>'
  endif
  let path = tempname() . '.html'
  call writefile(split(substitute(body, "\r", '', 'g'), "\n", 1), path)
  let opener = executable('xdg-open') ? 'xdg-open' : 'open'
  call system(opener . ' ' . shellescape(path) . ' &')
endfunction

function! himalaya#domain#email#open_browser() abort
  if empty(s:id) || s:id == 'ID'
    return
  endif
  let folder = himalaya#domain#folder#current()
  call himalaya#request#json({
  \ 'cmd': 'message read %s --mailbox %s %s',
  \ 'args': [himalaya#domain#account#arg(), shellescape(folder), shellescape(s:id)],
  \ 'msg': 'Opening message in the browser',
  \ 'on_data': {data -> s:open_message_in_browser(data)},
  \})
endfunction

function! s:bufwidth() abort " https://newbedev.com/get-usable-window-width-in-vim-script
  let width = winwidth(0)
  let numberwidth = max([&numberwidth, strlen(line('$'))+1])
  let numwidth = (&number || &relativenumber)? numberwidth : 0
  let foldwidth = &foldcolumn

  if &signcolumn == 'yes'
    let signwidth = 2
  elseif &signcolumn == 'auto'
    let signs = execute(printf('sign place buffer=%d', bufnr('')))
    let signs = split(signs, "\n")
    let signwidth = len(signs)>2? 2: 0
  else
    let signwidth = 0
  endif
  return width - numwidth - foldwidth - signwidth
endfunction

function! s:get_email_id_from_line(line) abort
  let cells = split(a:line, '|')
  if empty(cells)
    return ''
  endif
  let id = trim(cells[0])
  if id ==# 'ID' || id =~# '^-\+$'
    return ''
  endif
  return id
endfunction

function! s:get_email_id_under_cursor() abort
  return s:get_email_id_from_line(getline('.'))
endfunction

function! s:get_email_id_under_cursors(from, to) abort
  let ids = []
  for lnum in range(a:from, a:to)
    let id = s:get_email_id_from_line(getline(lnum))
    if !empty(id)
      call add(ids, id)
    endif
  endfor
  if empty(ids)
    throw 'emails not found'
  endif
  return join(ids, ' ')
endfunction

function! s:close_open_buffers(name) abort
  let open_buffers = filter(range(1, bufnr('$')), 'bufexists(v:val)')
  let target_buffers = filter(open_buffers, 'buffer_name(v:val) =~ a:name')
  for buffer_to_close in target_buffers
    execute ':bwipeout ' . buffer_to_close
  endfor
endfunction

function! s:line_to_complete_item(line) abort
  let fields = split(a:line, '\t')
  let email = fields[0]
  let name = ''
  if len(fields) > 1
    let name = printf('"%s"', fields[1])
  endif
  return name . printf('<%s>', email)
endfunction
