return {
  {
    "nvim-treesitter/nvim-treesitter",
    lazy = false,
    build = ":TSUpdate",
    config = function()
      local treesitter = require("nvim-treesitter")
      local languages = {
        "bash",
        "css",
        "diff",
        "dockerfile",
        "gitcommit",
        "html",
        "javascript",
        "json",
        "lua",
        "markdown",
        "markdown_inline",
        "qmljs",
        "regex",
        "rust",
        "toml",
        "tsx",
        "typescript",
        "yaml",
      }

      treesitter.setup({ install_dir = vim.fn.stdpath("data") .. "/site" })
      if vim.fn.executable("tree-sitter") == 1 then
        vim.defer_fn(function()
          treesitter.install(languages)
        end, 1000)
      end

      -- Neovim maps *.qml to the `qml` filetype while the parser is named
      -- `qmljs`; register the alias so FileType callbacks find the parser.
      pcall(vim.treesitter.language.register, "qmljs", "qml")

      local filetypes = {
        "bash",
        "sh",
        "css",
        "diff",
        "dockerfile",
        "gitcommit",
        "html",
        "javascript",
        "json",
        "jsonc",
        "lua",
        "markdown",
        "markdown.mdx",
        "qml",
        "qmljs",
        "regex",
        "rust",
        "toml",
        "tsx",
        "typescript",
        "typescriptreact",
        "yaml",
        "yaml.docker-compose",
        "yaml.gitlab",
        "yaml.helm-values",
      }

      vim.api.nvim_create_autocmd("FileType", {
        group = vim.api.nvim_create_augroup("noxflow_treesitter", { clear = true }),
        pattern = filetypes,
        callback = function(args)
          local ft = vim.bo[args.buf].filetype
          local language = vim.treesitter.language.get_lang(ft) or ft
          if ft == "qml" then
            language = "qmljs"
          end
          local ok, added = pcall(vim.treesitter.language.add, language)
          if ok and added then
            pcall(vim.treesitter.start, args.buf, language)
          end
        end,
      })
    end,
  },
}
