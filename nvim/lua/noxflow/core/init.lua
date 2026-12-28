require("noxflow.core.options")
require("noxflow.core.keymaps")
require("noxflow.core.autocmds")
require("noxflow.core.sops")

-- Colorscheme, runtime Matugen palette refresh and SIGUSR1 live reload.
require("noxflow.theme").setup()
require("noxflow.health")
