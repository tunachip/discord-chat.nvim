local uv = vim.uv or vim.loop

local M = {}

local defaults = {
  token = nil,
  channel_id = nil,
  poll_interval = 5000,
  message_limit = 25,
  mappings = {
    toggle = nil,
    refresh = nil,
  },
  float = {
    width = 80,
    height = 20,
    border = "rounded",
    row = 1,
    col = 0,
    relative = "editor",
    title = " Discord Chat ",
    title_pos = "center",
  },
}

local state = {
  config = vim.deepcopy(defaults),
  timer = nil,
  buf = nil,
  win = nil,
  last_rendered = nil,
  request_in_flight = false,
}

local function notify(msg, level)
  vim.notify("[discord-chat.nvim] " .. msg, level or vim.log.levels.INFO)
end

local function merge_config(opts)
  return vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
end

local function set_keymaps()
  local mappings = state.config.mappings or {}

  if mappings.toggle and mappings.toggle ~= "" then
    vim.keymap.set("n", mappings.toggle, function()
      require("discord-chat").toggle()
    end, { desc = "Toggle Discord chat" })
  end

  if mappings.refresh and mappings.refresh ~= "" then
    vim.keymap.set("n", mappings.refresh, function()
      require("discord-chat").refresh()
    end, { desc = "Refresh Discord chat" })
  end
end

local function is_config_valid()
  if not state.config.token or state.config.token == "" then
    notify("missing `token` in setup()", vim.log.levels.ERROR)
    return false
  end

  if not state.config.channel_id or state.config.channel_id == "" then
    notify("missing `channel_id` in setup()", vim.log.levels.ERROR)
    return false
  end

  return true
end

local function format_timestamp(iso8601)
  if not iso8601 then
    return ""
  end

  local year, month, day, hour, min, sec = iso8601:match("^(%d+)%-(%d+)%-(%d+)T(%d+):(%d+):(%d+)")
  if not year then
    return iso8601
  end

  return string.format("%s-%s-%s %s:%s:%s", year, month, day, hour, min, sec)
end

local function normalize_messages(messages)
  table.sort(messages, function(a, b)
    return (a.timestamp or "") < (b.timestamp or "")
  end)

  local lines = {}
  for _, message in ipairs(messages) do
    local author = message.author and message.author.username or "unknown"
    local content = message.content

    if content == nil or content == "" then
      if message.attachments and #message.attachments > 0 then
        local names = {}
        for _, attachment in ipairs(message.attachments) do
          table.insert(names, attachment.filename or attachment.url or "attachment")
        end
        content = "[attachment] " .. table.concat(names, ", ")
      else
        content = "[no content]"
      end
    end

    local timestamp = format_timestamp(message.timestamp)
    local prefix = string.format("[%s] %s: ", timestamp, author)
    local wrapped = vim.split(content, "\n", { plain = true })

    for index, segment in ipairs(wrapped) do
      if index == 1 then
        table.insert(lines, prefix .. segment)
      else
        table.insert(lines, string.rep(" ", #prefix) .. segment)
      end
    end
  end

  if #lines == 0 then
    lines = { "No messages found." }
  end

  return lines
end

local function ensure_buf()
  if state.buf and vim.api.nvim_buf_is_valid(state.buf) then
    return state.buf
  end

  state.buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_buf_set_name(state.buf, "discord-chat://live")
  vim.bo[state.buf].buftype = "nofile"
  vim.bo[state.buf].bufhidden = "hide"
  vim.bo[state.buf].swapfile = false
  vim.bo[state.buf].filetype = "discordchat"
  vim.bo[state.buf].modifiable = false
  return state.buf
end

local function render(lines)
  local buf = ensure_buf()
  local joined = table.concat(lines, "\n")
  if state.last_rendered == joined then
    return
  end

  local was_modifiable = vim.bo[buf].modifiable
  vim.bo[buf].modifiable = true
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].modifiable = was_modifiable
  state.last_rendered = joined

  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_set_cursor(state.win, { math.max(#lines, 1), 0 })
  end
end

local function float_config()
  local cfg = vim.deepcopy(state.config.float)
  if cfg.col == 0 then
    cfg.col = vim.o.columns - cfg.width - 2
  end
  return cfg
end

local function close_window()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win = nil
end

local function build_curl_args()
  local url = string.format(
    "https://discord.com/api/v10/channels/%s/messages?limit=%d",
    state.config.channel_id,
    state.config.message_limit
  )

  return {
    "curl",
    "--silent",
    "--show-error",
    "--fail",
    "-H",
    "Authorization: Bot " .. state.config.token,
    "-H",
    "Content-Type: application/json",
    url,
  }
end

local function handle_fetch_result(result)
  state.request_in_flight = false

  if result.code ~= 0 then
    notify("discord request failed: " .. table.concat(result.stderr or {}, "\n"), vim.log.levels.ERROR)
    return
  end

  local ok, decoded = pcall(vim.json.decode, table.concat(result.stdout or {}, "\n"))
  if not ok then
    notify("failed to decode discord response", vim.log.levels.ERROR)
    return
  end

  if type(decoded) ~= "table" then
    notify("unexpected discord response", vim.log.levels.ERROR)
    return
  end

  render(normalize_messages(decoded))
end

function M.refresh()
  if not is_config_valid() then
    return
  end

  if state.request_in_flight then
    return
  end

  state.request_in_flight = true
  vim.system(build_curl_args(), { text = true }, vim.schedule_wrap(function(result)
    result.stdout = vim.split(result.stdout or "", "\n", { plain = true, trimempty = true })
    result.stderr = vim.split(result.stderr or "", "\n", { plain = true, trimempty = true })
    handle_fetch_result(result)
  end))
end

function M.open()
  if not is_config_valid() then
    return
  end

  local buf = ensure_buf()

  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_set_current_win(state.win)
    return
  end

  state.win = vim.api.nvim_open_win(buf, false, float_config())
  vim.wo[state.win].wrap = true
  vim.wo[state.win].number = false
  vim.wo[state.win].relativenumber = false
  vim.wo[state.win].signcolumn = "no"
  vim.wo[state.win].cursorline = false

  M.refresh()
  M.start()
end

function M.close()
  close_window()
  M.stop()
end

function M.toggle()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    M.close()
  else
    M.open()
  end
end

function M.start()
  if state.timer then
    return
  end

  state.timer = uv.new_timer()
  state.timer:start(
    state.config.poll_interval,
    state.config.poll_interval,
    vim.schedule_wrap(function()
      if state.win and vim.api.nvim_win_is_valid(state.win) then
        M.refresh()
      end
    end)
  )
end

function M.stop()
  if not state.timer then
    return
  end

  state.timer:stop()
  state.timer:close()
  state.timer = nil
end

function M.setup(opts)
  state.config = merge_config(opts)
  set_keymaps()

  local group = vim.api.nvim_create_augroup("DiscordChatLifecycle", { clear = true })
  vim.api.nvim_create_autocmd("VimLeavePre", {
    group = group,
    callback = function()
      M.stop()
    end,
  })
end

return M
