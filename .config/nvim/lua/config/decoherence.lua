-- One long-running Decoherence thread you can talk to from a floating window. The thread stays
-- selected across sessions until you pick another, so follow-ups keep their context.
local M = {}

M.config = {
  bin = 'decoherence',
  context_lines = 40,
  transcript_turns = 8,
  refresh_interval = 2000,
  state_file = vim.fn.stdpath 'data' .. '/decoherence_thread.json',
}

local TAG = '[nvim]'

---@class DecoherenceThread
---@field id string
---@field title string
---@field project string
---@field project_root string
---@field cwd string
---@field status string

---@class DecoherenceTurn
---@field prompt string
---@field answer string
---@field status string
---@field tool? string
---@field waiting? string
---@field error? string

---@class DecoherenceContext
---@field label string
---@field text string

local state = {
  ---@type DecoherenceThread|nil
  thread = nil,
  ---@type DecoherenceTurn[]
  turns = {},
  ---@type vim.SystemObj|nil
  job = nil,
  transcript_request = nil,
  transcript_error = nil,
  ui = nil,
}

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = 'decoherence' })
end

local function load_thread()
  local f = io.open(M.config.state_file, 'r')
  if not f then
    return nil
  end
  local ok, data = pcall(vim.json.decode, f:read '*a')
  f:close()
  if ok and type(data) == 'table' and data.id then
    return data
  end
  notify('Ignoring unreadable ' .. M.config.state_file, vim.log.levels.WARN)
  return nil
end

---@param thread DecoherenceThread
local function save_thread(thread)
  local f, err = io.open(M.config.state_file, 'w')
  if not f then
    notify('Could not save the thread choice: ' .. tostring(err), vim.log.levels.ERROR)
    return
  end
  f:write(vim.json.encode(thread))
  f:close()
end

---Run a decoherence command that prints one JSON value.
---@param args string[]
---@param callback fun(value: any|nil, err: string|nil)
local function call_json(args, callback)
  local cmd = vim.list_extend({ M.config.bin }, args)
  local ok, err = pcall(vim.system, cmd, { text = true, timeout = 10000 }, function(obj)
    vim.schedule(function()
      if obj.code ~= 0 then
        callback(nil, vim.trim(obj.stderr ~= '' and obj.stderr or ('exit ' .. obj.code)))
        return
      end
      local decoded, value = pcall(vim.json.decode, obj.stdout)
      if not decoded then
        callback(nil, 'unexpected output: ' .. obj.stdout:sub(1, 200))
        return
      end
      callback(value)
    end)
  end)
  if not ok then
    callback(nil, tostring(err))
  end
end

---@param bufnr integer
---@param row integer
---@return string|nil
local function gitsigns_hunk(bufnr, row)
  local ok, gitsigns = pcall(require, 'gitsigns')
  if not ok then
    return nil
  end
  local hunks = gitsigns.get_hunks(bufnr)
  for _, hunk in ipairs(hunks or {}) do
    local first = hunk.added.start
    local last = first + math.max(hunk.added.count, 1) - 1
    if row >= first and row <= last then
      return hunk.head .. '\n' .. table.concat(hunk.lines, '\n')
    end
  end
  return nil
end

---@param path string
local function display_path(path)
  local root = vim.fs.root(path, '.git')
  if root and path:sub(1, #root + 1) == root .. '/' then
    return path:sub(#root + 2)
  end
  return vim.fn.fnamemodify(path, ':~')
end

---Lines around the cursor (or the visual selection), plus the git hunk under the cursor and
---the other side of a diff window.
---@param selection? { first: integer, last: integer }
---@return DecoherenceContext
function M.capture_context(selection)
  local bufnr = vim.api.nvim_get_current_buf()
  local row = vim.api.nvim_win_get_cursor(0)[1]
  local name = vim.api.nvim_buf_get_name(bufnr)
  local ft = vim.bo[bufnr].filetype
  local line_count = vim.api.nvim_buf_line_count(bufnr)

  local first, last
  if selection then
    first, last = selection.first, selection.last
  else
    first = math.max(1, row - M.config.context_lines)
    last = math.min(line_count, row + M.config.context_lines)
  end

  local numbered = {}
  for i, line in ipairs(vim.api.nvim_buf_get_lines(bufnr, first - 1, last, false)) do
    local lnum = first + i - 1
    local mark = (not selection and lnum == row) and '>' or ' '
    table.insert(numbered, string.format('%s%5d  %s', mark, lnum, line))
  end

  local where = name ~= '' and name or '[No Name]'
  local short = name ~= '' and display_path(name) or '[No Name]'
  local label = selection and string.format('%s:%d-%d', short, first, last) or string.format('%s:%d', short, row)
  local header = selection and string.format('Context: %s:%d-%d (%s), selected lines', where, first, last, ft)
    or string.format('Context: %s:%d (%s), cursor on that line', where, row, ft)

  local parts = { header, '```' .. ft, table.concat(numbered, '\n'), '```' }

  local hunk = gitsigns_hunk(bufnr, row)
  if hunk then
    table.insert(parts, 'Git hunk under the cursor (against the base gitsigns shows):')
    vim.list_extend(parts, { '```diff', hunk, '```' })
  end

  if vim.wo.diff then
    local others = {}
    for _, win in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
      if win ~= vim.api.nvim_get_current_win() and vim.wo[win].diff then
        table.insert(others, vim.api.nvim_buf_get_name(vim.api.nvim_win_get_buf(win)))
      end
    end
    if #others > 0 then
      table.insert(parts, 'This window is in diff mode against: ' .. table.concat(others, ', '))
    end
  end

  return { label = label, text = table.concat(parts, '\n') }
end

---@param question string
---@param context DecoherenceContext|nil
local function frame(question, context)
  local parts = { TAG, '', 'Q: ' .. question }
  if context then
    vim.list_extend(parts, { '', context.text })
  end
  return table.concat(parts, '\n')
end

---Show the question from a framed message, or the whole message when it came from elsewhere.
---@param prompt string
---@return string question, string|nil context_label
local function unframe(prompt)
  if prompt:sub(1, #TAG) ~= TAG then
    return vim.trim(prompt), nil
  end
  local question = prompt:match '\nQ: (.-)\n\nContext: ' or prompt:match '\nQ: (.*)$' or prompt
  local where = prompt:match '\nContext: (%S+)'
  return vim.trim(question), where and display_path(where) or nil
end

local function ui_valid()
  return state.ui and vim.api.nvim_win_is_valid(state.ui.chat_win) and vim.api.nvim_win_is_valid(state.ui.input_win)
end

local function render()
  if not ui_valid() then
    return
  end
  local lines = {}
  local function add(text)
    vim.list_extend(lines, vim.split(text, '\n', { plain = true }))
  end
  if state.transcript_error then
    add('**Transcript refresh failed; messages may be out of date:** ' .. state.transcript_error)
    add ''
  end
  if #state.turns == 0 then
    add '_No messages yet. Ask about the code under your cursor._'
  end
  for i, turn in ipairs(state.turns) do
    if i > 1 then
      add ''
      add '---'
      add ''
    end
    local question, where = unframe(turn.prompt)
    add('**You**' .. (where and ('  `' .. where .. '`') or ''))
    add(question)
    add ''
    add '**Decoherence**'
    if turn.answer ~= '' then
      add(turn.answer)
    end
    if turn.waiting then
      add('⏸ Waiting in Decoherence: ' .. turn.waiting)
    elseif turn.status == 'queued' then
      add '_queued behind the active run…_'
    elseif turn.status == 'running' then
      add('_' .. (turn.tool and ('· ' .. turn.tool) or 'thinking…') .. '_')
    elseif turn.status == 'interrupted' then
      add '_interrupted_'
    elseif turn.status == 'failed' and not turn.error then
      add '_failed; open Decoherence for details_'
    end
    if turn.error then
      add('**Error:** ' .. turn.error)
    end
  end

  local buf = state.ui.chat_buf
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = false
  if vim.api.nvim_get_current_win() ~= state.ui.chat_win then
    vim.api.nvim_win_set_cursor(state.ui.chat_win, { #lines, 0 })
  end
end

local function refresh_transcript()
  if not state.thread or state.job or state.transcript_request then
    return
  end
  local request = {}
  state.transcript_request = request
  local thread_id = state.thread.id
  call_json({ 'transcript', thread_id, '--limit', tostring(M.config.transcript_turns) }, function(turns, err)
    if state.transcript_request ~= request then
      return
    end
    state.transcript_request = nil
    if not state.thread or state.thread.id ~= thread_id or state.job then
      return
    end
    if err then
      if state.transcript_error ~= err then
        notify('Could not load the transcript: ' .. err, vim.log.levels.ERROR)
        state.transcript_error = err
        render()
      end
      return
    end
    local updated = {}
    for _, t in ipairs(turns) do
      table.insert(updated, { prompt = t.prompt, answer = t.answer, status = t.status })
    end
    local changed = state.transcript_error or not vim.deep_equal(state.turns, updated)
    state.transcript_error = nil
    state.turns = updated
    if changed then
      render()
    end
  end)
end

local function input_title()
  local ctx = state.ui and state.ui.context
  return ctx and (' ask · 📎 ' .. ctx.label .. ' ') or ' ask '
end

local function chat_title()
  local t = state.thread
  return t and string.format(' %s · %s ', t.project, t.title) or ' decoherence '
end

function M.close()
  if not state.ui then
    return
  end
  vim.fn.timer_stop(state.ui.refresh_timer)
  state.transcript_request = nil
  for _, win in ipairs { state.ui.chat_win, state.ui.input_win } do
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
  end
  state.ui = nil
end

---@param bufnr integer
local function no_completion(bufnr)
  vim.b[bufnr].completion = false
  vim.bo[bufnr].omnifunc = ''
  vim.bo[bufnr].completefunc = ''
end

local function layout()
  local width = math.floor(math.min(vim.o.columns * 0.6, 100))
  local chat_height = math.max(8, math.floor(vim.o.lines * 0.5))
  local input_height = 3
  local total = chat_height + input_height + 4
  local row = math.floor((vim.o.lines - total) / 2)
  local col = math.floor((vim.o.columns - width) / 2)
  return {
    chat = { relative = 'editor', width = width, height = chat_height, row = row, col = col },
    input = { relative = 'editor', width = width, height = input_height, row = row + chat_height + 2, col = col },
  }
end

---@param context DecoherenceContext|nil
local function open_window(context)
  if ui_valid() then
    state.ui.context = context
    vim.api.nvim_win_set_config(state.ui.input_win, { title = input_title(), title_pos = 'left' })
    vim.api.nvim_set_current_win(state.ui.input_win)
    vim.cmd 'startinsert!'
    return
  end

  local pos = layout()
  local chat_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[chat_buf].bufhidden = 'wipe'
  vim.bo[chat_buf].filetype = 'markdown'
  no_completion(chat_buf)
  local chat_win = vim.api.nvim_open_win(
    chat_buf,
    false,
    vim.tbl_extend('force', pos.chat, {
      style = 'minimal',
      border = 'rounded',
      title = chat_title(),
      title_pos = 'center',
      footer = ' i ask · F8 dictate · ^c stop · y yank · q close ',
      footer_pos = 'right',
    })
  )
  vim.wo[chat_win].wrap = true
  vim.wo[chat_win].linebreak = true
  vim.wo[chat_win].conceallevel = 2

  local input_buf = vim.api.nvim_create_buf(false, true)
  vim.bo[input_buf].bufhidden = 'wipe'
  vim.bo[input_buf].filetype = 'markdown'
  no_completion(input_buf)
  local input_win =
    vim.api.nvim_open_win(input_buf, true, vim.tbl_extend('force', pos.input, { style = 'minimal', border = 'rounded', title_pos = 'left', title = ' ask ' }))
  vim.wo[input_win].wrap = true

  state.ui = { chat_buf = chat_buf, chat_win = chat_win, input_buf = input_buf, input_win = input_win, context = context }
  state.ui.refresh_timer = vim.fn.timer_start(M.config.refresh_interval, function()
    if ui_valid() then
      refresh_transcript()
    end
  end, { ['repeat'] = -1 })
  vim.api.nvim_win_set_config(input_win, { title = input_title(), title_pos = 'left' })

  local function submit()
    local dictation = package.loaded['config.dictation']
    if dictation and dictation.active() then
      notify('Finish dictation with F8, or cancel it with F9', vim.log.levels.WARN)
      return
    end
    local text = vim.trim(table.concat(vim.api.nvim_buf_get_lines(input_buf, 0, -1, false), '\n'))
    if text == '' then
      return
    end
    vim.api.nvim_buf_set_lines(input_buf, 0, -1, false, {})
    M.send(text)
  end

  local function map(buf, modes, lhs, fn, desc)
    vim.keymap.set(modes, lhs, fn, { buffer = buf, nowait = true, desc = desc })
  end
  for _, buf in ipairs { chat_buf, input_buf } do
    map(buf, 'n', 'q', M.close, 'Close')
    map(buf, 'n', '<Esc>', M.close, 'Close')
    map(buf, { 'n', 'i' }, '<C-c>', M.interrupt, 'Stop the run')
    map(buf, 'n', 'y', M.yank_answer, 'Yank the last answer')
    map(buf, 'n', '<Tab>', function()
      local target = vim.api.nvim_get_current_win() == chat_win and input_win or chat_win
      vim.api.nvim_set_current_win(target)
    end, 'Switch between transcript and input')
  end
  map(input_buf, { 'n', 'i' }, '<CR>', submit, 'Send')
  map(input_buf, 'i', '<C-x>', function()
    state.ui.context = nil
    vim.api.nvim_win_set_config(input_win, { title = input_title(), title_pos = 'left' })
  end, 'Drop the attached context')
  for _, lhs in ipairs { 'i', 'a' } do
    map(chat_buf, 'n', lhs, function()
      vim.api.nvim_set_current_win(input_win)
      vim.cmd 'startinsert!'
    end, 'Ask')
  end

  vim.api.nvim_create_autocmd('WinClosed', {
    pattern = { tostring(chat_win), tostring(input_win) },
    once = true,
    callback = function()
      vim.schedule(M.close)
    end,
  })

  render()
  vim.cmd 'startinsert'
end

---@param turn DecoherenceTurn
---@param line table
local function apply_line(turn, line)
  if line.type == 'status' then
    turn.status = line.status
  elseif line.type == 'text' then
    turn.answer = line.text
    turn.waiting = nil
  elseif line.type == 'tool' then
    turn.tool = line.title
  elseif line.type == 'waiting' then
    turn.waiting = line.title
  elseif line.type == 'reconnecting' then
    turn.tool = 'reconnecting: ' .. line.reason
  elseif line.type == 'done' then
    turn.status = line.status
    turn.answer = line.text
    turn.error = line.error ~= vim.NIL and line.error or nil
    turn.waiting = nil
  end
end

---@param question string
function M.send(question)
  if not state.thread then
    notify('Pick a thread first', vim.log.levels.WARN)
    return
  end
  if state.job then
    notify('Wait for the current reply, or press <C-c> to stop it', vim.log.levels.WARN)
    return
  end
  state.transcript_request = nil
  local context = state.ui and state.ui.context
  if state.ui then
    state.ui.context = nil
    vim.api.nvim_win_set_config(state.ui.input_win, { title = input_title(), title_pos = 'left' })
  end

  local prompt = frame(question, context)
  ---@type DecoherenceTurn
  local turn = { prompt = prompt, answer = '', status = 'queued' }
  table.insert(state.turns, turn)
  render()

  local pending = ''
  local function on_stdout(_, data)
    if not data then
      return
    end
    pending = pending .. data
    local lines = {}
    while true do
      local nl = pending:find('\n', 1, true)
      if not nl then
        break
      end
      table.insert(lines, pending:sub(1, nl - 1))
      pending = pending:sub(nl + 1)
    end
    vim.schedule(function()
      for _, raw in ipairs(lines) do
        local ok, line = pcall(vim.json.decode, raw)
        if ok and type(line) == 'table' then
          apply_line(turn, line)
        else
          turn.error = 'unexpected output: ' .. raw:sub(1, 200)
        end
      end
      render()
    end)
  end

  local cmd = { M.config.bin, 'ask', state.thread.id }
  local ok, job = pcall(vim.system, cmd, { stdin = prompt, stdout = on_stdout, text = true }, function(obj)
    vim.schedule(function()
      state.job = nil
      if obj.code ~= 0 and not turn.error then
        turn.error = vim.trim(obj.stderr ~= '' and obj.stderr or ('exit ' .. obj.code))
      end
      if turn.status == 'queued' or turn.status == 'running' then
        turn.status = obj.code == 0 and 'completed' or 'failed'
      end
      render()
      if turn.error then
        notify('Decoherence: ' .. turn.error, vim.log.levels.ERROR)
      elseif not ui_valid() then
        notify 'Decoherence replied; <leader>hc to read it'
      end
    end)
  end)
  if not ok then
    turn.error = tostring(job)
    turn.status = 'failed'
    render()
    notify('Could not send to Decoherence: ' .. turn.error, vim.log.levels.ERROR)
    return
  end
  state.job = job
end

function M.interrupt()
  if not state.thread then
    return
  end
  local call = vim.json.encode { method = 'threads.interrupt', params = { thread_id = state.thread.id } }
  vim.system({ M.config.bin, 'rpc', call }, { text = true }, function(obj)
    if obj.code ~= 0 then
      vim.schedule(function()
        notify('Could not stop the run: ' .. vim.trim(obj.stderr), vim.log.levels.ERROR)
      end)
    end
  end)
end

function M.yank_answer()
  local last = state.turns[#state.turns]
  if not last or last.answer == '' then
    return
  end
  vim.fn.setreg('+', last.answer)
  notify 'Answer yanked'
end

---@param thread DecoherenceThread
local function use_thread(thread)
  local changed = not state.thread or state.thread.id ~= thread.id
  state.transcript_request = nil
  state.transcript_error = nil
  state.thread = thread
  save_thread(thread)
  if changed then
    state.turns = {}
  end
  if ui_valid() then
    vim.api.nvim_win_set_config(state.ui.chat_win, { title = chat_title(), title_pos = 'center' })
  end
  render()
  refresh_transcript()
end

---@param on_pick? fun()
function M.pick_thread(on_pick)
  if state.job then
    notify('Wait for the current reply before switching threads', vim.log.levels.WARN)
    return
  end
  local file = vim.api.nvim_buf_get_name(0)
  local here = file ~= '' and vim.fn.filereadable(file) == 1 and file or vim.uv.cwd()

  call_json({ 'threads' }, function(threads, err)
    if err then
      notify('Could not list threads: ' .. err, vim.log.levels.ERROR)
      return
    end
    local new = { new = true }
    local items = { new }
    vim.list_extend(items, threads)
    vim.ui.select(items, {
      prompt = 'Decoherence thread',
      format_item = function(t)
        if t.new then
          return '+ New thread for ' .. display_path(here)
        end
        local current = state.thread and state.thread.id == t.id and '● ' or '  '
        return string.format('%s%-14s %-8s %s', current, t.project, t.status, t.title)
      end,
    }, function(choice)
      if not choice then
        return
      end
      if not choice.new then
        use_thread(choice)
        if on_pick then
          on_pick()
        end
        return
      end
      vim.ui.input({ prompt = 'Thread title: ', default = 'nvim: ' .. vim.fs.basename(vim.fs.root(here, '.git') or here) }, function(title)
        if not title then
          return
        end
        call_json({ 'new-thread', here, '--title', title }, function(thread, create_err)
          if create_err then
            notify('Could not start a thread: ' .. create_err, vim.log.levels.ERROR)
            return
          end
          use_thread(thread)
          if on_pick then
            on_pick()
          end
        end)
      end)
    end)
  end)
end

---Open the chat with the code under the cursor (or the selection) attached.
---@param selection? { first: integer, last: integer }
function M.ask(selection)
  local context = M.capture_context(selection)
  if not state.thread then
    M.pick_thread(function()
      open_window(context)
    end)
    return
  end
  open_window(context)
  refresh_transcript()
end

---Open the chat without attaching context.
function M.chat()
  if not state.thread then
    M.pick_thread(function()
      open_window(nil)
    end)
    return
  end
  open_window(nil)
  refresh_transcript()
end

function M.ask_visual()
  local first, last = vim.fn.line 'v', vim.fn.line '.'
  if first > last then
    first, last = last, first
  end
  vim.api.nvim_feedkeys(vim.keycode '<Esc>', 'nx', false)
  M.ask { first = first, last = last }
end

state.thread = load_thread()

vim.api.nvim_create_autocmd('FocusGained', {
  group = vim.api.nvim_create_augroup('DecoherenceDiscussion', { clear = true }),
  callback = function()
    if ui_valid() then
      refresh_transcript()
    end
  end,
})

vim.api.nvim_create_user_command('Decoherence', function()
  M.chat()
end, { desc = 'Open the Decoherence discussion window' })
vim.api.nvim_create_user_command('DecoherenceThread', function()
  M.pick_thread()
end, { desc = 'Choose the Decoherence thread for discussions' })

return M
