let s:stdout = []
let s:stderr = []

function! himalaya#job#vim8#start(cmd, on_data) abort
  if v:version < 800 | throw 'incompatible vim version' | endif
  if !has('job') | throw 'job feature missing' | endif
  if !has('channel') | throw 'channel feature missing' | endif

  let s:stdout = []
  let s:stderr = []

  let cmd = split(a:cmd, ' -- ')
  let opts = {
  \ 'out_mode': 'nl',
  \ 'out_cb': {_, line -> s:on_out(line)},
  \ 'err_cb': {_, line -> s:on_err(line)},
  \ 'close_cb': {channel -> s:on_close(channel, a:on_data)},
  \}

  if len(cmd) > 1
    let opts.in_mode = 'raw'
  else
    let opts.in_io = 'null'
  endif

  let job = job_start(['/bin/sh', '-c', cmd[0]], opts)

  if len(cmd) > 1
    let channel = job_getchannel(job)
    call ch_sendraw(channel, join(cmd[1:], ' -- '))
    call ch_close_in(channel)
  endif
endfunction

function! s:on_out(line) abort
  let s:stdout += [a:line]
endfunction

function! s:on_err(line) abort
  let s:stderr += [a:line]
endfunction

function! s:on_close(channel, callback) abort
  let exitval = 0
  try
    let exitval = job_info(ch_getjob(a:channel)).exitval
  catch
  endtry

  if exitval != 0 || !empty(s:stderr)
    let errors = !empty(s:stderr) ? s:stderr : s:stdout
    if !empty(errors)
      for line in errors
        if !empty(line)
          call himalaya#log#err(line)
        endif
      endfor
    else
      call himalaya#log#err(printf('Himalaya exited with status %d', exitval))
    endif
    redraw
    return
  endif

  call a:callback(s:stdout)
endfunction
