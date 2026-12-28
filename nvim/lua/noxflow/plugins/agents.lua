-- Agents: the snacks.nvim terminal/keys live on the single snacks spec in
-- editor.lua; this file only adds the opencode.nvim bridge.
return {
  {
    "nickjvandyke/opencode.nvim",
    version = "*",
    keys = {
      {
        "<leader>ax",
        function()
          require("opencode").ask("@this: ")
        end,
        mode = { "n", "x" },
        desc = "Ask OpenCode about context",
      },
      {
        "<leader>as",
        function()
          require("opencode").select()
        end,
        mode = { "n", "x" },
        desc = "Select OpenCode action",
      },
    },
    init = function()
      vim.g.opencode_opts = vim.g.opencode_opts or {}
    end,
  },
}
