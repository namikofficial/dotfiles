return {
  {
    "nvim-lualine/lualine.nvim",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    opts = {
      options = {
        -- Live theme function: re-read on ColorScheme/SIGUSR1 reload.
        theme = function()
          return require("noxflow.theme").lualine()
        end,
        globalstatus = true,
        component_separators = "",
        section_separators = "",
      },
      sections = {
        lualine_a = { "mode" },
        lualine_b = { "branch", "diff", "diagnostics" },
        lualine_c = { { "filename", path = 1 } },
        -- lsp_status: which language servers are attached to this buffer.
        lualine_x = { "lsp_status", "filetype" },
        lualine_y = { "progress" },
        lualine_z = { "location" },
      },
    },
  },
  {
    -- Editor tabs, like VS Code. Shift-h / Shift-l move between them,
    -- <leader>bd closes one, <leader>bp pins it.
    "akinsho/bufferline.nvim",
    version = "*",
    event = "VeryLazy",
    dependencies = { "nvim-tree/nvim-web-devicons" },
    keys = {
      { "<S-h>", "<cmd>BufferLineCyclePrev<cr>", desc = "Previous tab" },
      { "<S-l>", "<cmd>BufferLineCycleNext<cr>", desc = "Next tab" },
      { "<leader>bp", "<cmd>BufferLineTogglePin<cr>", desc = "Pin tab" },
      { "<leader>bP", "<cmd>BufferLineGroupClose ungrouped<cr>", desc = "Close unpinned tabs" },
      { "<leader>bl", "<cmd>BufferLineCloseLeft<cr>", desc = "Close tabs to the left" },
      { "<leader>br", "<cmd>BufferLineCloseRight<cr>", desc = "Close tabs to the right" },
    },
    opts = {
      options = {
        close_command = function(n) Snacks.bufdelete(n) end,
        right_mouse_command = function(n) Snacks.bufdelete(n) end,
        diagnostics = "nvim_lsp",
        always_show_bufferline = false,
        separator_style = "thin",
        show_buffer_close_icons = false,
        -- Leave room for the explorer so tabs line up with the editor.
        offsets = { { filetype = "snacks_layout_box", text = "Explorer", highlight = "Directory", separator = true } },
      },
    },
  },
  {
    "sphamba/smear-cursor.nvim",
    event = "VeryLazy",
    opts = {
      smear_between_buffers = true,
      smear_between_neighbor_lines = true,
      scroll_buffer_space = true,
      smear_insert_mode = true,
      cursor_color = "none",
      stiffness = 0.8,
      trailing_stiffness = 0.6,
      damping = 0.95,
      distance_stop_animating = 0.5,
    },
  },
  {
    -- Glass command line, popupmenu and messages.
    "folke/noice.nvim",
    event = "VeryLazy",
    dependencies = {
      "MunifTanjim/nui.nvim",
      "rcarriga/nvim-notify",
    },
    opts = {
      cmdline = {
        enabled = true,
        view = "cmdline_popup",
        format = {
          cmdline = { pattern = "^:", icon = "", lang = "vim" },
          search_down = { kind = "search", pattern = "^/", icon = "󰍉", lang = "regex" },
          search_up = { kind = "search", pattern = "^%?", icon = "󰍉", lang = "regex" },
          filter = { pattern = "^:%s*!", icon = "$", lang = "bash" },
          lua = { pattern = "^:%s*lua%s+", icon = "", lang = "lua" },
          help = { pattern = "^:%s*h%s+", icon = "", lang = "markdown" },
        },
      },
      messages = {
        enabled = true,
        view = "notify",
        view_error = "notify",
        view_warn = "notify",
        view_history = "messages",
        view_search = "virtualtext",
      },
      popupmenu = { enabled = true, backend = "nui" },
      notify = { enabled = true, view = "notify" },
      lsp = {
        signature = { enabled = true },
        hover = { enabled = false },
        message = { enabled = true },
      },
      presets = {
        bottom_search = false,
        command_palette = false,
        long_message_to_split = true,
        inc_rename = false,
        lsp_doc_border = true,
      },
      routes = {
        { filter = { event = "msg_show", kind = { "" }, find = "%d+L, %d+B" }, opts = { skip = true } },
        { filter = { event = "msg_show", kind = "search_count" }, opts = { skip = true } },
      },
      views = {
        cmdline_popup = {
          position = { row = "40%", col = "50%" },
          size = { width = 60, height = "auto" },
          border = { style = "rounded" },
          win_options = { winblend = 8 },
        },
        popupmenu = { win_options = { winblend = 5 } },
        notify = { win_options = { winblend = 8 } },
        hover = { border = { style = "rounded" }, win_options = { winblend = 5 } },
        signature = { border = { style = "rounded" }, win_options = { winblend = 5 } },
      },
    },
  },
}
