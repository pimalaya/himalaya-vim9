function! s:base_cmd() abort
  let config = exists('g:himalaya_config_path') ? ' --config ' . shellescape(g:himalaya_config_path) : ''
  return g:himalaya_executable . config
endfunction

function! himalaya#request#json(opts) abort
  let args = get(a:opts, 'args', [])
  call himalaya#log#info(printf('%s…', a:opts.msg))
  let cmd = call('printf', [s:base_cmd() . ' --json ' . a:opts.cmd] + args)
  call himalaya#job#start(cmd, {data -> s:on_json_data(data, a:opts)})
endfunction

function! s:on_json_data(data, opts) abort
  let raw = join(a:data, "\n")
  try
    let data = json_decode(raw)
  catch
    call himalaya#log#err('Invalid JSON output from Himalaya: ' . raw)
    redraw
    return
  endtry
  if type(data) == v:t_dict && has_key(data, 'error')
    call himalaya#log#err(get(data, 'error', 'Himalaya error'))
    redraw
    return
  endif
  call a:opts.on_data(data)
  redraw
  call himalaya#log#info(printf('%s [OK]', a:opts.msg))
endfunction

function! himalaya#request#plain(opts) abort
  call himalaya#log#info(printf('%s…', a:opts.msg))
  let args = get(a:opts, 'args', [])
  let cmd = call('printf', [s:base_cmd() . ' ' . a:opts.cmd] + args)
  call himalaya#job#start(cmd, {data -> s:on_plain_data(data, a:opts)})
endfunction

function! s:on_plain_data(data, opts) abort
  call a:opts.on_data(join(a:data, "\n"))
  redraw
  call himalaya#log#info(printf('%s [OK]', a:opts.msg))
endfunction
