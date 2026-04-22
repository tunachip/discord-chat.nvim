if vim.g.loaded_discord_chat_nvim == 1 then
  return
end

vim.g.loaded_discord_chat_nvim = 1

vim.api.nvim_create_user_command("DiscordChatToggle", function()
  require("discord-chat").toggle()
end, {})

vim.api.nvim_create_user_command("DiscordChatRefresh", function()
  require("discord-chat").refresh()
end, {})
