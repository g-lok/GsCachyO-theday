-- Managed by Ansible (sudo-user-env role).
-- Shares user's Neovim config/plugins/LSPs with root, but prevents root (uid == 0)
-- from auto-installing or updating anything into /home/<user>'s shared trees.
if (vim.uv or vim.loop).getuid() ~= 0 then
  return {}
end

-- Never write root-owned .pyc bytecode into shared mason/python trees.
vim.env.PYTHONDONTWRITEBYTECODE = "1"

local function clear_ensure_installed(_, opts)
  opts = opts or {}
  opts.ensure_installed = {}
  return opts
end

return {
  -- Covers mason tools plus every LazyVim ensure_installed list merged into mason.nvim
  -- (lsp, formatting, linting). Only already-installed shared tools are used.
  {
    "mason-org/mason.nvim",
    optional = true,
    opts = clear_ensure_installed,
  },
  {
    "jay-babu/mason-nvim-dap.nvim",
    optional = true,
    opts = clear_ensure_installed,
  },
  {
    "WhoIsSethDaniel/mason-tool-installer.nvim",
    optional = true,
    opts = function(_, opts)
      opts = opts or {}
      opts.ensure_installed = {}
      opts.auto_update = false
      opts.run_on_start = false
      return opts
    end,
  },
  {
    "nvim-treesitter/nvim-treesitter",
    optional = true,
    opts = clear_ensure_installed,
  },
  {
    "neovim/nvim-lspconfig",
    optional = true,
    init = function()
      -- LazyVim calls require("mason-lspconfig").setup({ ensure_installed = ... }) inside its own
      -- config callback, merging configured `servers` regardless of ensure_installed opts.
      -- Clear ensure_installed at the setup boundary while leaving automatic_enable intact so
      -- already-installed shared LSP servers still start for root.
      local mlsp = require("mason-lspconfig")
      if not mlsp.__sudo_user_env_wrapped then
        local orig_setup = mlsp.setup
        mlsp.setup = function(opts)
          opts = vim.tbl_extend("force", opts or {}, { ensure_installed = {} })
          return orig_setup(opts)
        end
        mlsp.__sudo_user_env_wrapped = true
      end
    end,
  },
}
