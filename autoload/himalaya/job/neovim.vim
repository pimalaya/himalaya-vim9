let s:stdout = []
let s:stderr = []

function! himalaya#job#neovim#start(cmd, on_data) abort
  let s:stdout = []
  let s:stderr = []

  let cmd = split(a:cmd, ' -- ')
  let opts = {
  \ 'on_stdout': {_, lines -> s:on_stdout(lines)},
  \ 'on_stderr': {_, lines -> s:on_stderr(lines)},
  \ 'on_exit': {_, exit_code -> s:on_exit(exit_code, a:on_data)},
  \}

  if len(cmd) > 1
    let job = jobstart(['/bin/sh', '-c', cmd[0]], opts)
    call chansend(job, join(cmd[1:], ' -- '))
    call chanclose(job, 'stdin')
  else
    let opts.stdin = 'null'
    let job = jobstart(['/bin/sh', '-c', cmd[0]], opts)
  endif
endfunction

function! s:on_stdout(lines) abort
  let s:stdout += s:compact_lines(a:lines)
endfunction

function! s:on_stderr(lines) abort
  let s:stderr += s:compact_lines(a:lines)
endfunction

function! s:on_exit(exit_code, callback) abort
  if a:exit_code != 0
    let errors = !empty(s:stderr) ? s:stderr : s:stdout
    if !empty(errors)
      for line in errors
        if !empty(line)
          call himalaya#log#err(line)
        endif
      endfor
    else
      call himalaya#log#err(printf('Himalaya exited with status %d', a:exit_code))
    endif
    redraw
    return
  endif

  call a:callback(s:stdout)
endfunction

function! s:compact_lines(lines) abort
  let lines = copy(a:lines)

  " removes empty strings at the begining
  while len(lines) > 0 && empty(lines[0])
    let lines = lines[1:]
  endwhile

  " removes empty strings at the end
  while len(lines) > 0 && empty(lines[len(lines) - 1])
    let lines = lines[:len(lines) - 2]
  endwhile

  " concat lines if there is at least one string
  if reduce(lines, {acc, val -> acc + len(val)}, 0) > 0
    return lines
  endif

  return []
endfunction
