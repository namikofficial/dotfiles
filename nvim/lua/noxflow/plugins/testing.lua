-- Testing and debugging.
--
-- Tests (neotest): adapters for the runners these projects actually use,
-- vitest and Playwright (noxorigin, trackMe) and cargo via rustaceanvim.
-- Keys live under <leader>T; results show inline next to each test.
--
-- Debugging (nvim-dap + dap-ui): VS Code's F-keys. Rust and C/C++ use the
-- installed lldb-dap (rustaceanvim wires Rust automatically). JavaScript and
-- TypeScript use js-debug-adapter (vscode-js-debug's dapDebugServer) when it is
-- installed on PATH, in ~/.local/share/nvim/js-debug, or via
-- NOX_JS_DEBUG_ADAPTER.
return {
  {
    "nvim-neotest/neotest",
    dependencies = {
      "nvim-neotest/nvim-nio",
      "nvim-lua/plenary.nvim",
      "marilari88/neotest-vitest",
      "thenbe/neotest-playwright",
      "mrcjkb/rustaceanvim",
    },
    keys = {
      { "<leader>Tt", function() require("neotest").run.run() end, desc = "Run nearest test" },
      { "<leader>Tf", function() require("neotest").run.run(vim.fn.expand("%")) end, desc = "Run tests in file" },
      { "<leader>Ta", function() require("neotest").run.run(vim.uv.cwd()) end, desc = "Run all tests (project)" },
      { "<leader>Tl", function() require("neotest").run.run_last() end, desc = "Re-run last test" },
      { "<leader>Td", function() require("neotest").run.run({ strategy = "dap" }) end, desc = "Debug nearest test" },
      { "<leader>Ts", function() require("neotest").summary.toggle() end, desc = "Test tree" },
      { "<leader>To", function() require("neotest").output.open({ enter = true, auto_close = true }) end, desc = "Test output" },
      { "<leader>TO", function() require("neotest").output_panel.toggle() end, desc = "Output panel" },
      { "<leader>Tx", function() require("neotest").run.stop() end, desc = "Stop tests" },
      { "<leader>Tw", function() require("neotest").watch.toggle(vim.fn.expand("%")) end, desc = "Watch file" },
      { "]t", function() require("neotest").jump.next({ status = "failed" }) end, desc = "Next failed test" },
      { "[t", function() require("neotest").jump.prev({ status = "failed" }) end, desc = "Previous failed test" },
    },
    config = function()
      require("neotest").setup({
        adapters = {
          require("neotest-vitest"),
          require("neotest-playwright").adapter({
            options = { persist_project_selection = true, enable_dynamic_test_discovery = true },
          }),
          require("rustaceanvim.neotest"),
        },
        status = { virtual_text = true },
        output = { open_on_run = false },
        quickfix = { open = false },
      })
    end,
  },
  {
    "mfussenegger/nvim-dap",
    dependencies = {
      { "rcarriga/nvim-dap-ui", dependencies = { "nvim-neotest/nvim-nio" } },
      "theHamsta/nvim-dap-virtual-text",
    },
    keys = {
      { "<F5>", function() require("dap").continue() end, desc = "Debug: start / continue" },
      { "<S-F5>", function() require("dap").terminate() end, desc = "Debug: stop" },
      { "<F9>", function() require("dap").toggle_breakpoint() end, desc = "Debug: toggle breakpoint" },
      { "<F10>", function() require("dap").step_over() end, desc = "Debug: step over" },
      { "<F11>", function() require("dap").step_into() end, desc = "Debug: step into" },
      { "<S-F11>", function() require("dap").step_out() end, desc = "Debug: step out" },
      { "<leader>db", function() require("dap").toggle_breakpoint() end, desc = "Toggle breakpoint" },
      { "<leader>dB", function() require("dap").set_breakpoint(vim.fn.input("Condition: ")) end, desc = "Conditional breakpoint" },
      { "<leader>dc", function() require("dap").continue() end, desc = "Start / continue" },
      { "<leader>dr", function() require("dap").repl.toggle() end, desc = "Debug console" },
      { "<leader>du", function() require("dapui").toggle() end, desc = "Debug panels" },
      { "<leader>dt", function() require("dap").terminate() end, desc = "Stop debugging" },
      { "<leader>de", function() require("dapui").eval() end, mode = { "n", "v" }, desc = "Evaluate expression" },
    },
    config = function()
      local dap, dapui = require("dap"), require("dapui")
      dapui.setup()
      require("nvim-dap-virtual-text").setup({})
      -- Open the panels when a session starts and close them when it ends,
      -- like VS Code's debug view.
      dap.listeners.after.event_initialized["noxflow_dapui"] = function() dapui.open() end
      dap.listeners.before.event_terminated["noxflow_dapui"] = function() dapui.close() end
      dap.listeners.before.event_exited["noxflow_dapui"] = function() dapui.close() end

      vim.fn.sign_define("DapBreakpoint", { text = "●", texthl = "DiagnosticError" })
      vim.fn.sign_define("DapBreakpointCondition", { text = "◆", texthl = "DiagnosticWarn" })
      vim.fn.sign_define("DapStopped", { text = "▶", texthl = "DiagnosticOk", linehl = "Visual" })

      local function find_js_debug()
        local candidates = {
          vim.env.NOX_JS_DEBUG_ADAPTER,
          vim.fn.exepath("dapDebugServer"),
          vim.fn.exepath("js-debug-adapter"),
          vim.fn.stdpath("data") .. "/js-debug/dapDebugServer.js",
          vim.fn.stdpath("data") .. "/js-debug/src/dapDebugServer.js",
        }
        for _, candidate in ipairs(candidates) do
          if candidate and candidate ~= "" then
            if vim.fn.executable(candidate) == 1 or vim.fn.filereadable(candidate) == 1 then
              return candidate
            end
          end
        end
        return nil
      end

      local js_debug = find_js_debug()
      if js_debug then
        local command = js_debug
        local args = { "${port}" }
        if vim.fn.executable(js_debug) ~= 1 then
          command = "node"
          args = { js_debug, "${port}" }
        end
        dap.adapters["pwa-node"] = {
          type = "server",
          host = "127.0.0.1",
          port = "${port}",
          executable = { command = command, args = args },
        }
        dap.adapters["pwa-chrome"] = dap.adapters["pwa-node"]
        local launch = {
          type = "pwa-node",
          request = "launch",
          name = "Launch file",
          program = "${file}",
          cwd = "${workspaceFolder}",
          sourceMaps = true,
          skipFiles = { "<node_internals>/**" },
        }
        local attach = {
          type = "pwa-node",
          request = "attach",
          name = "Attach to process",
          processId = require("dap.utils").pick_process,
          cwd = "${workspaceFolder}",
          sourceMaps = true,
        }
        dap.configurations.javascript = { launch, attach }
        dap.configurations.javascriptreact = { launch, attach }
        dap.configurations.typescript = { launch, attach }
        dap.configurations.typescriptreact = { launch, attach }
      end

      -- C / C++ through lldb-dap (Rust is configured by rustaceanvim).
      if vim.fn.executable("lldb-dap") == 1 then
        dap.adapters.lldb = { type = "executable", command = "lldb-dap", name = "lldb" }
        local launch = {
          name = "Launch executable",
          type = "lldb",
          request = "launch",
          program = function() return vim.fn.input("Executable: ", vim.fn.getcwd() .. "/", "file") end,
          cwd = "${workspaceFolder}",
          stopOnEntry = false,
        }
        dap.configurations.c = { launch }
        dap.configurations.cpp = { launch }
      end
    end,
  },
}
