-- Clear highlights on search when pressing <Esc> in normal mode
--  See `:help hlsearch`
vim.keymap.set('n', '<Esc>', '<cmd>nohlsearch<CR>')

-- remap escape
vim.keymap.set('i', 'jk', '<ESC>', { noremap = true, silent = true })

-- quit trying to record macros when i sloppy-type

vim.keymap.set('n', 'q', '<Nop>', { noremap = true, silent = true })
vim.keymap.set('v', 'q', '<Nop>', { noremap = true, silent = true })

-- vim.keymap.set('i', 'jj', '<ESC>', { noremap = true, silent = true })
-- Diagnostic keymaps
vim.keymap.set('n', '<leader>q', vim.diagnostic.setloclist, { desc = 'Open diagnostic [Q]uickfix list' })
vim.keymap.set('n', 'gl', vim.diagnostic.open_float)

-- Exit terminal mode in the builtin terminal with a shortcut that is a bit easier
-- for people to discover. Otherwise, you normally need to press <C-\><C-n>, which
-- is not what someone will guess without a bit more experience.
--
-- NOTE: This won't work in all terminal emulators/tmux/etc. Try your own mapping
-- or just use <C-\><C-n> to exit terminal mode
vim.keymap.set('t', '<Esc><Esc>', '<C-\\><C-n>', { desc = 'Exit terminal mode' })
vim.keymap.set('t', 'jk', '<C-\\><C-n>', { desc = 'Exit terminal mode' })

-- TIP: Disable arrow keys in normal mode
-- vim.keymap.set('n', '<left>', '<cmd>echo "Use h to move!!"<CR>')
-- vim.keymap.set('n', '<right>', '<cmd>echo "Use l to move!!"<CR>')
-- vim.keymap.set('n', '<up>', '<cmd>echo "Use k to move!!"<CR>')
-- vim.keymap.set('n', '<down>', '<cmd>echo "Use j to move!!"<CR>')

-- Keybinds to make split navigation easier.
--  Use CTRL+<hjkl> to switch between windows
--
--  See `:help wincmd` for a list of all window commands
vim.keymap.set('n', '<C-h>', '<C-w><C-h>', { desc = 'Move focus to the left window' })
vim.keymap.set('n', '<C-l>', '<C-w><C-l>', { desc = 'Move focus to the right window' })
vim.keymap.set('n', '<C-j>', '<C-w><C-j>', { desc = 'Move focus to the lower window' })
vim.keymap.set('n', '<C-k>', '<C-w><C-k>', { desc = 'Move focus to the upper window' })
vim.keymap.set('n', '<C-h>', '<C-w>h', { remap = true })
vim.keymap.set('n', '<C-j>', '<C-w>j', { remap = true })
vim.keymap.set('n', '<C-k>', '<C-w>k', { remap = true })
vim.keymap.set('n', '<C-l>', '<C-w>l', { remap = true })

-- Close all floating windows
vim.keymap.set('n', '<C-w>f', function()
  for _, win in ipairs(vim.api.nvim_list_wins()) do
    local config = vim.api.nvim_win_get_config(win)
    -- floating windows have a non-empty 'relative' field
    if config.relative ~= '' then
      vim.api.nvim_win_close(win, false)
    end
  end
end, { desc = 'Close all floating windows' })

-- Window Resizing
vim.keymap.set('n', '<C-A-k>', ':res +5<CR>', { desc = 'Increase Window Height' })
vim.keymap.set('n', '<C-A-j>', ':res -5<CR>', { desc = 'Decrease Window Height' })
vim.keymap.set('n', '<C-A-l>', ':vert res +5<CR>', { desc = 'Increase Window Width' })
vim.keymap.set('n', '<C-A-h>', ':vert res -5<CR>', { desc = 'Decrease Window Width' })

-- NOTE: Some terminals have colliding keymaps or are not able to send distinct keycodes
vim.keymap.set('n', '<C-S-h>', '<C-w>H', { desc = 'Move window to the left' })
vim.keymap.set('n', '<C-S-l>', '<C-w>L', { desc = 'Move window to the right' })
vim.keymap.set('n', '<C-S-j>', '<C-w>J', { desc = 'Move window to the lower' })
vim.keymap.set('n', '<C-S-k>', '<C-w>K', { desc = 'Move window to the upper' })

vim.keymap.set('n', '<leader>bd', ':bd<CR>', { desc = '[D]elete Current Buffer' })
vim.keymap.set('n', '<leader>bo', ':%bd|edit#|bd#<CR>', { desc = '[D]elete All Other Buffers' })

vim.keymap.set('n', ']q', '<cmd>cnext<CR>', { desc = 'Next quickfix' })
vim.keymap.set('n', '[q', '<cmd>cprev<CR>', { desc = 'Prev quickfix' })

vim.keymap.set('n', '<leader>md', ':delmarks a-z<CR>', { desc = '[m]arks [d]elete local' })
vim.keymap.set('n', '<leader>mD', ':delmarks A-Z0-9<CR>', { desc = '[m]arks [D]elete global' })

vim.keymap.set('n', '<leader>cd', function()
  local buf_dir = vim.fn.expand '%:p:h'
  vim.fn.setreg('+', buf_dir)
  print('Buffer directory copied to clipboard: ' .. buf_dir)
end, { desc = '[C]opy buffer [D]irectory to clipboard' })

-- Copy the current buffer's path to the system clipboard.
-- `relative` clips it to the enclosing git root, which is what a prompt or a
-- shell command in a repo usually wants.
local function copy_buffer_path(relative)
  local path = vim.api.nvim_buf_get_name(0)
  if path == '' then
    vim.notify('Buffer has no file path', vim.log.levels.WARN)
    return
  end

  path = vim.fn.fnamemodify(path, ':p')
  if relative then
    local root = vim.fs.root(path, { '.git' })
    if root then
      path = vim.fs.relpath(root, path) or path
    end
  end

  vim.fn.setreg('+', path)
  print('Buffer path copied to clipboard: ' .. path)
end

vim.keymap.set('n', '<leader>cp', function()
  copy_buffer_path(false)
end, { desc = '[C]opy buffer [P]ath to clipboard' })

vim.keymap.set('n', '<leader>cr', function()
  copy_buffer_path(true)
end, { desc = '[C]opy buffer path [R]elative to git root' })

local cmdheight_state = 1

vim.keymap.set('n', '<leader>tt', function()
  if cmdheight_state == 1 then
    vim.o.cmdheight = 15
    cmdheight_state = 15
    vim.notify('Command height: 15', vim.log.levels.INFO)
  else
    vim.o.cmdheight = 1
    cmdheight_state = 1
    vim.notify('Command height: 1', vim.log.levels.INFO)
  end
end, { desc = '[T]oggle [T]erminal height (cmdheight)' })

vim.keymap.set('n', '<leader>hm', function()
  require('config.helpme').show()
end, {})

vim.keymap.set('n', '<leader>hh', function()
  require('config.helpme').show_history()
end, {})

vim.keymap.set('n', '<leader>ha', function()
  require('config.decoherence').ask()
end, { desc = 'Ask Decoherence about the cursor' })

vim.keymap.set('x', '<leader>ha', function()
  require('config.decoherence').ask_visual()
end, { desc = 'Ask Decoherence about the selection' })

vim.keymap.set('n', '<leader>hc', function()
  require('config.decoherence').chat()
end, { desc = 'Open the Decoherence discussion' })

vim.keymap.set('n', '<leader>hp', function()
  require('config.decoherence').pick_thread()
end, { desc = 'Pick the Decoherence discussion thread' })

local dictation = require 'config.dictation'
vim.keymap.set({ 'n', 'i', 'c' }, '<F8>', dictation.toggle, { desc = 'Start or finish local dictation' })

vim.keymap.set({ 'n', 'i', 'c' }, '<F9>', dictation.cancel, { desc = 'Cancel local dictation' })

vim.keymap.set('n', '<leader>hd', dictation.toggle, { desc = 'Start or finish local dictation' })

vim.keymap.set('v', ':s', ':s/\\%V', { desc = 'Substitute strictly inside visual selection' })

-- Open the current HTML buffer in the system default app (i.e. the browser).
vim.keymap.set('n', '<leader>lo', function()
  if vim.bo.filetype ~= 'html' then
    vim.notify('Not an HTML buffer (filetype: ' .. vim.bo.filetype .. ')', vim.log.levels.WARN)
    return
  end

  local path = vim.fn.expand '%:p'
  if path == '' or vim.fn.filereadable(path) == 0 then
    vim.notify('Save the file before opening it in the browser', vim.log.levels.WARN)
    return
  end

  vim.ui.open(path)
end, { desc = '[L]ive: [o]pen current HTML file in browser' })
