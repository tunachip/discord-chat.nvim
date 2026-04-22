# discord-chat.nvim

Minimal Neovim plugin that shows live Discord channel messages in a togglable
floating buffer.

## What it does

- Opens a scratch floating window with `:DiscordChatToggle`
- Polls the Discord API on an interval while the window is open
- Renders the latest messages from one configured channel

## Requirements

- Neovim 0.10+
- `curl` available in `PATH`
- A Discord bot token with permission to read the target channel

## Installation

Using `lazy.nvim`:

```lua
{
  "tunachip/discord-chat.nvim",
  keys = {
    { "<leader>dc", "<cmd>DiscordChatToggle<cr>", desc = "Toggle Discord chat" },
    { "<leader>dr", "<cmd>DiscordChatRefresh<cr>", desc = "Refresh Discord chat" },
  },
  opts = {
    token = vim.env.DISCORD_BOT_TOKEN,
    channel_id = "123456789012345678",
    poll_interval = 5000,
    message_limit = 25,
    float = {
      width = 80,
      height = 20,
      border = "rounded",
    },
  },
}
```

If you prefer to let the plugin define the mappings during `setup()`:

```lua
{
  "tunachip/discord-chat.nvim",
  config = function()
    require("discord-chat").setup({
      token = vim.env.DISCORD_BOT_TOKEN,
      channel_id = "123456789012345678",
      poll_interval = 5000,
      message_limit = 25,
      mappings = {
        toggle = "<leader>dc",
        refresh = "<leader>dr",
      },
      float = {
        width = 80,
        height = 20,
        border = "rounded",
      },
    })
  end,
}
```

## Commands

- `:DiscordChatToggle`
- `:DiscordChatRefresh`

## Getting Discord Credentials

- Create a Discord application and bot in the Discord developer portal
- Invite the bot to your server with permission to read the target channel
- Enable Discord developer mode, then right-click the channel and copy its ID
- Export the token before launching Neovim: `export DISCORD_BOT_TOKEN='...'`

## Notes

- The current implementation polls recent messages over HTTP. It does not use
  Discord's gateway websocket yet.
- Avoid hardcoding your bot token in a committed config. Environment variables
  are the safer default.
