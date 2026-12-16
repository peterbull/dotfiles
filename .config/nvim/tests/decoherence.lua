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
  return { kill = function() end }
end

local discussion = require 'config.decoherence'
discussion.config.state_file = vim.fn.tempname()
discussion.config.refresh_interval = 30
local thread = { id = 'test-thread', title = 'Discussion', project = 'test', project_root = config_root, cwd = config_root }
vim.ui.select = function(_, _, callback)
  callback(thread)
end

local function flush()
  vim.wait(5, function()
    return false
  end)
end

local function reply(call, value, code)
  call.callback { code = code or 0, stdout = vim.json.encode(value), stderr = code and 'offline' or '' }
  flush()
end

local function turns(answer)
  return { { prompt = 'Question', answer = answer, status = 'completed' } }
end

local function transcript()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local buf = vim.api.nvim_win_get_buf(win)
    if vim.bo[buf].filetype == 'markdown' and not vim.bo[buf].modifiable then
      return table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), '\n'), buf
    end
  end
  error 'No discussion window'
end

local function last_call(command)
  local call = calls[#calls]
  assert(call.args[2] == command, vim.inspect(call.args))
  return call
end

discussion.pick_thread(discussion.chat)
reply(last_call 'threads', { thread })
reply(last_call 'transcript', turns 'First answer')
assert(transcript():find('First answer', 1, true))
discussion.close()
flush()
local count = #calls
discussion.chat()
assert(#calls == count + 1, 'Reopening must fetch a populated transcript')
reply(last_call 'transcript', turns 'Reply from another client')
assert(transcript():find('Reply from another client', 1, true))

count = #calls
assert(
  vim.wait(100, function()
    return #calls > count
  end),
  'Visible discussions must poll'
)
local pending = last_call 'transcript'
count = #calls
vim.wait(65, function()
  return false
end)
assert(#calls == count, 'Do not overlap transcript requests')
reply(pending, turns 'Live update')
assert(transcript():find('Live update', 1, true))

vim.api.nvim_exec_autocmds('FocusGained', {})
pending = last_call 'transcript'
reply(pending, {}, 1)
assert(transcript():find('messages may be out of date', 1, true))
vim.api.nvim_exec_autocmds('FocusGained', {})
reply(last_call 'transcript', turns 'Recovered')
assert(not transcript():find('messages may be out of date', 1, true))

local input_buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, { 'Keep this unsent draft' })
package.loaded['config.dictation'] = {
  active = function()
    return true
  end,
}
count = #calls
for _, map in ipairs(vim.api.nvim_buf_get_keymap(input_buf, 'i')) do
  if map.lhs == '<CR>' then
    map.callback()
  end
end
assert(#calls == count, 'Do not send while dictation is unfinished')
assert(vim.api.nvim_get_current_line() == 'Keep this unsent draft')
package.loaded['config.dictation'] = nil

vim.api.nvim_exec_autocmds('FocusGained', {})
pending = last_call 'transcript'
discussion.send 'A follow-up'
local sending = last_call 'ask'
assert(sending.options.stdin == '[nvim]\n\nQ: A follow-up', sending.options.stdin)
count = #calls
vim.wait(65, function()
  return false
end)
assert(#calls == count, 'Polling must not replace an active streamed reply')
sending.options.stdout(nil, vim.json.encode { type = 'done', status = 'completed', text = 'Fresh streamed reply' } .. '\n')
sending.callback { code = 0, stderr = '' }
flush()
reply(pending, turns 'Stale snapshot from before send')
assert(transcript():find('Fresh streamed reply', 1, true), 'Late snapshots must not overwrite a completed send')
assert(transcript():find('A follow-up', 1, true), 'Tagged messages must display the question')
assert(not transcript():find('[nvim]', 1, true), 'Hide message framing in the editor')
assert(not transcript():find('Stale snapshot', 1, true))

discussion.close()
flush()
local buf = vim.api.nvim_get_current_buf()
vim.api.nvim_buf_set_lines(buf, 0, -1, false, { 'local current_code = true' })
discussion.ask()
pending = last_call 'transcript'
discussion.chat()
discussion.send 'No attached context'
sending = last_call 'ask'
assert(not sending.options.stdin:find('Context:', 1, true), 'Opening plain chat must clear an old attachment')
sending.callback { code = 0, stderr = '' }
flush()
reply(pending, turns 'Ignored snapshot')
discussion.close()
flush()
count = #calls
vim.wait(65, function()
  return false
end)
assert(#calls == count, 'Closing must stop transcript polling')
print 'PASS discussion reopen, polling, recovery, streaming races, context, and cleanup'
