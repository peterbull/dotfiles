local M = {}

M.config = {
  recorder = 'ffmpeg',
  transcriber = 'nemo-speech',
  model = 'parakeet-tdt',
  max_seconds = 120,
}

---@class DictationJob
---@field phase 'recording'|'stopping'|'transcribing'
---@field audio string
---@field process? vim.SystemObj
---@field bufnr? integer
---@field mark? integer
---@field command_line boolean
---@field group? integer
---@field status_win? integer
---@field stop_timer? integer

---@type DictationJob|nil
local current
local namespace = vim.api.nvim_create_namespace 'LocalDictation'

local function notify(message, level)
  vim.notify(message, level or vim.log.levels.INFO, { title = 'dictation' })
end

local function show_status(job, label)
  if job.status_win and vim.api.nvim_win_is_valid(job.status_win) then
    vim.api.nvim_buf_set_lines(vim.api.nvim_win_get_buf(job.status_win), 0, -1, false, { label })
    vim.api.nvim_win_set_width(job.status_win, math.min(#label, vim.o.columns - 4))
    return
  end
  local buf = vim.api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = 'wipe'
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, { label })
  job.status_win = vim.api.nvim_open_win(buf, false, {
    relative = 'editor',
    anchor = 'SE',
    row = math.max(1, vim.o.lines - vim.o.cmdheight - 2),
    col = math.max(1, vim.o.columns - 2),
    width = math.min(#label, vim.o.columns - 4),
    height = 1,
    style = 'minimal',
    border = 'rounded',
    focusable = false,
    noautocmd = true,
    zindex = 200,
  })
end

local function cleanup(job)
  if job.stop_timer then
    vim.fn.timer_stop(job.stop_timer)
    job.stop_timer = nil
  end
  if job.group then
    vim.api.nvim_del_augroup_by_id(job.group)
    job.group = nil
  end
  if job.status_win and vim.api.nvim_win_is_valid(job.status_win) then
    vim.api.nvim_win_close(job.status_win, true)
    job.status_win = nil
  end
  if job.mark and job.bufnr and vim.api.nvim_buf_is_valid(job.bufnr) then
    vim.api.nvim_buf_del_extmark(job.bufnr, namespace, job.mark)
    job.mark = nil
  end
  if vim.fn.filereadable(job.audio) == 1 then
    local ok, err = os.remove(job.audio)
    if not ok then
      notify('Could not remove the temporary recording: ' .. tostring(err), vim.log.levels.ERROR)
    end
  end
end

local function fail(job, message)
  if current ~= job then
    return
  end
  current = nil
  cleanup(job)
  notify(message, vim.log.levels.ERROR)
end

local function detail(result)
  local message = vim.trim(result.stderr or '')
  return message ~= '' and message or ('exit ' .. result.code)
end

local function insert(job, text)
  local function spaced(line, col)
    if line:sub(1, col):match '[%w.,;:!?%)%]]$' then
      text = ' ' .. text
    end
    if line:sub(col + 1):match '^%w' then
      text = text .. ' '
    end
    return text
  end
  if job.command_line then
    if vim.fn.getcmdtype() == '' then
      return false
    end
    local line, col = vim.fn.getcmdline(), vim.fn.getcmdpos() - 1
    text = spaced(line, col)
    vim.fn.setcmdline(line:sub(1, col) .. text .. line:sub(col + 1), col + #text + 1)
    return true
  end
  local buf = job.bufnr
  if not buf or not vim.api.nvim_buf_is_loaded(buf) or not vim.bo[buf].modifiable then
    return false
  end
  local position = vim.api.nvim_buf_get_extmark_by_id(buf, namespace, job.mark, {})
  if #position == 0 then
    return false
  end
  local row, col = unpack(position)
  text = spaced(vim.api.nvim_buf_get_lines(buf, row, row + 1, false)[1], col)
  vim.api.nvim_buf_set_text(buf, row, col, row, col, { text })
  if vim.api.nvim_get_current_buf() == buf then
    vim.api.nvim_win_set_cursor(0, { row + 1, col + #text })
  end
  return true
end

local function transcribe(job)
  if job.stop_timer then
    vim.fn.timer_stop(job.stop_timer)
    job.stop_timer = nil
  end
  job.phase = 'transcribing'
  show_status(job, 'Transcribing locally · F9 cancel')
  local ok, process = pcall(vim.system, {
    M.config.transcriber,
    '--quiet',
    'transcribe',
    job.audio,
    '--model',
    M.config.model,
  }, { text = true, timeout = 120000 }, function(result)
    vim.schedule(function()
      if current ~= job then
        cleanup(job)
        return
      end
      if result.code ~= 0 then
        fail(job, 'Transcription failed: ' .. detail(result))
        return
      end
      local text = vim.trim(result.stdout):gsub('%s+', ' ')
      if text == '' then
        fail(job, 'No speech detected. Check the default microphone and terminal microphone access.')
        return
      end
      if not insert(job, text) then
        fail(job, 'The dictation input is no longer editable.')
        return
      end
      current = nil
      cleanup(job)
    end)
  end)
  if not ok then
    fail(job, 'Could not start transcription: ' .. tostring(process))
    return
  end
  job.process = process
end

function M.active()
  return current ~= nil
end

function M.cancel()
  local job = current
  if not job then
    return
  end
  current = nil
  if job.process then
    job.process:kill(15)
  end
  cleanup(job)
end

function M.toggle()
  if current then
    if current.phase == 'recording' then
      current.phase = 'stopping'
      show_status(current, 'Finishing recording · F9 cancel')
      local ok, err = pcall(current.process.write, current.process, 'q\n')
      if not ok then
        M.cancel()
        notify('Could not stop the microphone: ' .. tostring(err), vim.log.levels.ERROR)
        return
      end
      local job = current
      job.stop_timer = vim.fn.timer_start(5000, function()
        if current == job and job.phase == 'stopping' then
          M.cancel()
          notify('The microphone did not stop. Check terminal microphone access.', vim.log.levels.ERROR)
        end
      end)
    end
    return
  end
  for _, bin in ipairs { M.config.recorder, M.config.transcriber } do
    if vim.fn.executable(bin) == 0 then
      notify('Dictation requires ' .. bin .. ' on PATH', vim.log.levels.ERROR)
      return
    end
  end
  local system = vim.uv.os_uname().sysname
  if system ~= 'Darwin' and system ~= 'Linux' then
    notify('Dictation requires macOS or Linux', vim.log.levels.ERROR)
    return
  end
  local command_line = vim.fn.getcmdtype() ~= ''
  local buf = vim.api.nvim_get_current_buf()
  if not command_line and (not vim.bo[buf].modifiable or vim.bo[buf].buftype == 'terminal') then
    notify('Dictation needs an editable buffer or prompt', vim.log.levels.WARN)
    return
  end
  local job = { phase = 'recording', audio = vim.fn.tempname() .. '.wav', command_line = command_line }
  if not command_line then
    job.bufnr = buf
    local cursor = vim.api.nvim_win_get_cursor(0)
    job.mark = vim.api.nvim_buf_set_extmark(buf, namespace, cursor[1] - 1, cursor[2], { right_gravity = true })
  end
  current = job
  job.group = vim.api.nvim_create_augroup('LocalDictationTarget', { clear = true })
  vim.api.nvim_create_autocmd(command_line and 'CmdlineLeave' or { 'BufLeave', 'WinLeave', 'BufWipeout' }, {
    group = job.group,
    callback = M.cancel,
  })
  show_status(job, 'Recording · F8 finish · F9 cancel')
  local args = { M.config.recorder, '-hide_banner', '-loglevel', 'error', '-stdin', '-f' }
  vim.list_extend(args, system == 'Darwin' and { 'avfoundation', '-i', ':default' } or { 'pulse', '-i', 'default' })
  vim.list_extend(args, { '-ar', '16000', '-ac', '1', '-c:a', 'pcm_s16le', '-t', tostring(M.config.max_seconds), '-y', job.audio })
  local ok, process = pcall(vim.system, args, { stdin = true, text = true, timeout = (M.config.max_seconds + 10) * 1000 }, function(result)
    vim.schedule(function()
      if current ~= job then
        cleanup(job)
        return
      end
      if result.code ~= 0 then
        fail(job, 'Recording failed. Check microphone access: ' .. detail(result))
        return
      end
      transcribe(job)
    end)
  end)
  if not ok then
    fail(job, 'Could not start the microphone: ' .. tostring(process))
    return
  end
  job.process = process
end

vim.api.nvim_create_autocmd('VimLeavePre', {
  group = vim.api.nvim_create_augroup('LocalDictation', { clear = true }),
  callback = M.cancel,
})

vim.api.nvim_create_user_command('Dictate', M.toggle, { desc = 'Start or finish local dictation' })
vim.api.nvim_create_user_command('DictationCancel', M.cancel, { desc = 'Cancel local dictation' })

return M
