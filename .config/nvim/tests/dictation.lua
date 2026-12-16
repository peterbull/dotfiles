local config_root = vim.fs.dirname(vim.fs.dirname(debug.getinfo(1, 'S').source:sub(2)))
vim.opt.rtp:prepend(config_root)
vim.o.lines = 50
vim.o.columns = 120

local calls, notices = {}, {}
vim.notify = function(message)
  table.insert(notices, message)
end
vim.system = function(args, options, callback)
  local call = { args = args, options = options, callback = callback }
  table.insert(calls, call)
  return {
    write = function(_, text)
      call.written = text
    end,
    kill = function()
      call.killed = true
    end,
  }
end
local dictation = require 'config.dictation'

local function reply(call, text, code)
  call.callback { code = code or 0, stdout = text or '', stderr = code and 'test failure' or '' }
  vim.wait(5, function()
    return false
  end)
end

local function record()
  dictation.toggle()
  assert(dictation.active())
  local call = calls[#calls]
  assert(call.args[1] == 'ffmpeg')
  return call
end

local function finish(call, text)
  dictation.toggle()
  assert(call.written == 'q\n')
  reply(call)
  local transcription = calls[#calls]
  assert(transcription.args[1] == 'nemo-speech')
  assert(transcription.args[#transcription.args] == 'parakeet-tdt')
  reply(transcription, text)
  assert(not dictation.active())
end

local buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'beforeafter' })
vim.api.nvim_win_set_cursor(0, { 1, 6 })
finish(record(), 'hello world\n')
assert(vim.api.nvim_get_current_line() == 'before hello world after', vim.api.nvim_get_current_line())

vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'draft' })
vim.api.nvim_win_set_cursor(0, { 1, 0 })
local cancelled = record()
local audio = cancelled.args[#cancelled.args]
vim.fn.writefile({ 'temporary recording' }, audio)
dictation.cancel()
assert(cancelled.killed)
assert(vim.fn.filereadable(audio) == 0)
local next_recording = record()
reply(cancelled, '', 1)
finish(next_recording, 'New recording')
assert(vim.api.nvim_get_current_line() == 'New recording draft', 'A cancelled callback must not clear the new insertion anchor')

cancelled = record()
dictation.toggle()
reply(cancelled)
local transcribing = calls[#calls]
dictation.cancel()
assert(transcribing.killed)
reply(transcribing, 'Must never be inserted')
assert(not vim.api.nvim_get_current_line():find('Must never', 1, true))

cancelled = record()
vim.cmd 'new'
assert(not dictation.active(), 'Changing buffers must cancel the original input')
assert(cancelled.killed)
reply(cancelled, '', 1)
vim.cmd 'close'

local recording = record()
reply(recording, '', 1)
assert(not dictation.active())
assert(notices[#notices]:find('Recording failed', 1, true))

recording = record()
dictation.toggle()
reply(recording)
reply(calls[#calls], '  \n ')
assert(not dictation.active())
assert(notices[#notices]:find('No speech detected', 1, true))

local popup_buf = vim.api.nvim_create_buf(false, true)
local popup = vim.api.nvim_open_win(popup_buf, true, { relative = 'editor', row = 3, col = 3, width = 40, height = 3, style = 'minimal' })
finish(record(), 'A popup question.')
assert(vim.api.nvim_get_current_line() == 'A popup question.')
assert(vim.api.nvim_get_current_win() == popup, 'Dictation must preserve popup focus')
vim.api.nvim_win_close(popup, true)
assert(#vim.api.nvim_list_wins() == 1, 'No recording indicator should remain')

local command_line_checked = false
vim.keymap.set('c', '<F8>', dictation.toggle)
vim.keymap.set('c', '<F10>', function()
  local command_recording = calls[#calls]
  assert(command_recording.written == 'q\n')
  reply(command_recording)
  reply(calls[#calls], 'dictated text')
  assert(vim.fn.getcmdline() == 'prefix dictated text', vim.fn.getcmdline())
  command_line_checked = true
end)
vim.fn.feedkeys(vim.keycode ':prefix<F8><F8><F10><Esc>', 'xt')
assert(command_line_checked, 'Command-line dictation must run in a real prompt')
assert(not dictation.active())

vim.fn.feedkeys(vim.keycode ':discard<F8><Esc>', 'xt')
assert(not dictation.active(), 'Leaving the command line must cancel dictation')
assert(calls[#calls].killed)
reply(calls[#calls], '', 1)
print 'PASS local dictation insertion, popups, command line, cancellation races, errors, and cleanup'
