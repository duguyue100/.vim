return {
    {
        'neovim/nvim-lspconfig',
        lazy = false,
        dependencies = {
            'hrsh7th/cmp-nvim-lsp',
            'hrsh7th/cmp-buffer',
            'hrsh7th/cmp-path',
            'hrsh7th/cmp-cmdline',
            'hrsh7th/nvim-cmp',
        },
        config = function()
            local capabilities = require('cmp_nvim_lsp').default_capabilities(
                vim.lsp.protocol.make_client_capabilities()
            )
            vim.diagnostic.config({
                virtual_text = true,
                signs = true,
                underline = true,
                severity_sort = true,
            })
            local function pyrefly_venv(root_dir)
                if not root_dir then return nil end
                local venv = vim.fs.find('.venv', {
                    upward = true,
                    path = root_dir,
                    type = 'directory',
                })[1]
                if not venv then return nil end
                local bin = vim.fs.joinpath(venv, 'bin', 'pyrefly')
                if vim.fn.filereadable(bin) == 0 or vim.fn.executable(bin) == 0 then
                    return nil
                end
                return venv, bin
            end

            vim.lsp.config(
                'pyrefly',
                {
                    capabilities = capabilities,
                    cmd = function(dispatchers, config)
                        local cmd = {'pyrefly', 'lsp'}
                        local env = nil
                        local venv, bin = pyrefly_venv(config.root_dir)
                        if venv then
                            cmd[1] = bin
                            env = {
                                VIRTUAL_ENV = venv,
                                PATH = vim.fs.joinpath(venv, 'bin') .. ':' .. (vim.env.PATH or ''),
                            }
                        end
                        return vim.lsp.rpc.start(cmd, dispatchers, {
                            cwd = config.root_dir,
                            env = env,
                        })
                    end,
                }
            )
            vim.lsp.enable('pyrefly')

            vim.lsp.config('ts_ls', {capabilities = capabilities})
            vim.lsp.enable('ts_ls')

            vim.lsp.config('gopls', {})

            vim.lsp.config('rust_analyzer', {})

            vim.lsp.config(
                'lua_ls',
                {
                    capabilities = capabilities,
                    settings = {
                        Lua = {
                            runtime = {
                                -- Tell the language server which version of Lua you're using (most likely LuaJIT in the case of Neovim)
                                version = 'LuaJIT',
                            },
                            diagnostics = {
                                -- Get the language server to recognize the `vim` global
                                globals = {'vim'},
                            },
                            workspace = {
                                -- Make the server aware of Neovim runtime files
                                library = vim.api.nvim_get_runtime_file("", true),
                            },
                            -- Do not send telemetry data containing a randomized but unique identifier
                            telemetry = {
                                enable = false,
                            },
                        },
                    },
                }
            )
        end
    },
}
