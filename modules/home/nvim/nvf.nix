{ pkgs, lib, ... }:

{
  vim = {
    enableLuaLoader = true;

    # Prepend our runtime dir so chadrc.lua, themes/steinsgate.lua,
    # nvchad_bootstrap.lua, and theme_sync.lua resolve first.
    additionalRuntimePaths = [
      {
        path = ./runtime;
        position = "prepend";
      }
    ];

    # Real NvChad v3 UI stack (statusline, tabufline, nvdash, term, colorify,
    # cheatsheet, theme picker) + base46 theme engine.
    startPlugins = with pkgs.vimPlugins; [
      base46
      nvchad-ui
      nvzone-volt
      nvzone-menu
    ];

    # Load devicons eagerly so NvChad statusline & tabufline have icons on frame 1.
    visuals.nvim-web-devicons.enable = true;
    lazy.plugins.nvim-web-devicons.lazy = false;

    # Bootstrap base46 + NvChad UI right after lz.n loads eager plugins (devicons)
    # and before plugin configs run. Passing ./runtime's store path stamps the
    # base46 cache so Nix rebuilds recompile highlights automatically.
    luaConfigRC.nvchad = lib.nvim.dag.entryBetween [ "pluginConfigs" ] [ "lazyConfigs" ] ''
      require("nvchad_bootstrap").setup("${./runtime}")
    '';

    luaConfigPost = ''
      vim.opt.shortmess:append("sI")
      vim.opt.whichwrap:append("<>[]hl")
      vim.api.nvim_create_autocmd("VimEnter", {
        once = true,
        callback = function()
          require("theme_sync").setup()
        end,
      })
    '';

    viAlias = true;
    vimAlias = true;

    # base46 & NvChad UI own theme, statusline, tabline, and terminals.
    theme.enable = false;
    statusline.lualine.enable = false;
    tabline.nvimBufferline.enable = false;
    terminal.toggleterm.enable = false;

    lineNumberMode = "number";
    searchCase = "smart";
    undoFile.enable = true;

    globals = {
      mapleader = " ";
      loaded_node_provider = 0;
      loaded_python3_provider = 0;
      loaded_perl_provider = 0;
      loaded_ruby_provider = 0;
    };

    options = {
      laststatus = 3;
      showmode = false;
      splitkeep = "screen";

      number = true;
      numberwidth = 2;
      ruler = false;

      expandtab = true;
      shiftwidth = 2;
      tabstop = 2;
      softtabstop = 2;
      smartindent = true;

      cursorline = true;
      cursorlineopt = "both";
      signcolumn = "yes";
      splitright = true;
      splitbelow = true;
      mouse = "a";
      termguicolors = true;
      timeoutlen = 400;
      updatetime = 250;
      clipboard = "unnamedplus";
      fillchars = { eob = " "; };
    };

    lsp = {
      enable = true;
      formatOnSave = false;
      mappings = {
        goToDefinition = "gd";
        goToDeclaration = "gD";
        goToType = "<leader>D";
        listImplementations = "gi";
        listReferences = "gr";
        hover = "K";
        signatureHelp = null;
        renameSymbol = null; # handled by nvchad.lsp.renamer on <leader>ra
        codeAction = "<leader>ca";
        format = "<leader>fm";
        toggleFormatOnSave = "<leader>uf";
        nextDiagnostic = "]d";
        previousDiagnostic = "[d";
        openDiagnosticFloat = "<leader>df";
        documentHighlight = null;
        listDocumentSymbols = "<leader>ls";
        listWorkspaceSymbols = "<leader>lS";
        addWorkspaceFolder = "<leader>wa";
        removeWorkspaceFolder = "<leader>wr";
        listWorkspaceFolders = "<leader>wl";
      };
    };

    languages = {
      enableTreesitter = true;
      enableFormat = true;

      rust = {
        enable = true;
        lsp.enable = false;
        dap.enable = false;
        format.enable = true;
        extensions.crates-nvim.enable = true;
        extensions.rustaceanvim.enable = true;
      };

      go = {
        enable = true;
        lsp.enable = true;
        dap.enable = true;
        format = {
          enable = true;
          type = [ "goimports" "gofumpt" ];
        };
      };

      haskell = {
        enable = true;
        lsp.enable = true;
        format = {
          enable = true;
          type = [ "fourmolu" ];
        };
      };

      lua = {
        enable = true;
        format.enable = true;
      };

      nix.enable = true;
      html.enable = true;
      css.enable = true;
    };

    snippets.luasnip.enable = true;

    autocomplete = {
      nvim-cmp.enable = false;
      blink-cmp = {
        enable = true;
        friendly-snippets.enable = true;
        setupOpts = {
          appearance.nerd_font_variant = "normal";
          cmdline.enabled = true;
          completion = {
            documentation = {
              auto_show = true;
              auto_show_delay_ms = 200;
              window.border = "single";
            };
            menu = {
              auto_show = true;
              scrollbar = false;
              border = "single";
              draw = lib.generators.mkLuaInline ''require("nvchad.blink").menu.draw'';
            };
          };
        };
      };
    };

    telescope = {
      enable = true;
      extensions = [
        {
          name = "fzf";
          packages = [ pkgs.vimPlugins.telescope-fzf-native-nvim ];
        }
        {
          name = "terms";
          packages = [ ];
        }
      ];
      mappings = {
        findFiles = "<leader>ff";
        liveGrep = "<leader>fw";
        buffers = "<leader>fb";
        helpTags = "<leader>fh";
        gitCommits = "<leader>cm";
        gitStatus = "<leader>gt";
        open = "<leader>ft";
        resume = "<leader>fr";
      };
      setupOpts.defaults = {
        color_devicons = true;
        path_display = [ "truncate" ];
        prompt_prefix = "   ";
        selection_caret = " ";
        entry_prefix = " ";
        sorting_strategy = "ascending";
        layout_config = {
          width = 0.87;
          height = 0.80;
          horizontal = {
            prompt_position = "top";
            preview_width = 0.55;
          };
        };
        vimgrep_arguments = [
          (lib.getExe pkgs.ripgrep)
          "--color=never"
          "--no-heading"
          "--with-filename"
          "--line-number"
          "--column"
          "--smart-case"
        ];
        mappings.n.q = lib.generators.mkLuaInline "require('telescope.actions').close";
      };
    };

    filetree.nvimTree = {
      enable = true;
      openOnSetup = false;
      # Free <leader>t so <leader>th (NvChad themes) fires immediately.
      # NvimTree uses NvChad's <C-n> and <leader>e below.
      mappings = {
        toggle = null;
        refresh = null;
        findFile = null;
        focus = null;
      };
      setupOpts = {
        disable_netrw = true;
        hijack_netrw = true;
        hijack_cursor = true;
        sync_root_with_cwd = true;
        update_focused_file = {
          enable = true;
          update_root = false;
        };
        view = {
          width = 30;
          side = "left";
          preserve_window_proportions = true;
        };
        actions.open_file.resize_window = true;
        filters.dotfiles = false;
        git = {
          enable = true;
          show_on_dirs = true;
          show_on_open_dirs = true;
        };
        renderer = {
          root_folder_label = false;
          highlight_git = true;
          indent_markers.enable = true;
          icons = {
            show = {
              file = true;
              folder = true;
              folder_arrow = true;
              git = false;
            };
            glyphs = {
              default = "󰈚";
              symlink = "";
              folder = {
                default = "";
                empty = "";
                empty_open = "";
                open = "";
                arrow_open = "";
                arrow_closed = "";
                symlink = "";
                symlink_open = "";
              };
              git.unmerged = "";
            };
          };
        };
      };
    };

    binds.whichKey = {
      enable = true;
      register = {
        "<leader>d" = "+Debug";
        "<leader>f" = "+Find";
        "<leader>g" = "+Git";
        "<leader>w" = "+Workspace";
        "<leader>fm" = null;
        "<leader>h" = null;
        "<leader>t" = null;
      };
    };

    # Move gitsigns off <leader>h* and <leader>t* so NvChad's <leader>h
    # (horizontal term) and <leader>th (themes) never pause for timeoutlen.
    git.gitsigns = {
      enable = true;
      mappings = {
        nextHunk = "]c";
        previousHunk = "[c";
        stageHunk = "<leader>gs";
        resetHunk = "<leader>gr";
        undoStageHunk = "<leader>gu";
        stageBuffer = "<leader>gS";
        resetBuffer = "<leader>gR";
        previewHunk = "<leader>gp";
        blameLine = "<leader>gb";
        toggleBlame = "<leader>gB";
        diffThis = "<leader>gd";
        diffProject = "<leader>gD";
        toggleDeleted = "<leader>gx";
      };
      setupOpts.signs = {
        delete.text = "󰍵";
        changedelete.text = "󱕖";
      };
    };

    treesitter.enable = true;
    autopairs.nvim-autopairs.enable = true;
    comments.comment-nvim.enable = true;
    visuals.indent-blankline = {
      enable = true;
      setupOpts = {
        indent.char = "│";
        scope = {
          enabled = true;
          char = "│";
          show_start = false;
          show_end = false;
        };
      };
    };

    debugger.nvim-dap = {
      enable = true;
      ui.enable = true;
      mappings = {
        continue = "<leader>dc";
        stepInto = "<leader>dl";
        stepOver = "<leader>dj";
        stepOut = "<leader>dk";
        toggleBreakpoint = "<leader>db";
        terminate = "<leader>de";
        runLast = "<leader>dr";
        toggleDapUI = "<leader>du";
        hover = "<leader>dh";
        restart = "<leader>dR";
        toggleRepl = null;
        runToCursor = null;
        stepBack = null;
        goUp = null;
        goDown = null;
      };
    };

    presence.neocord.enable = true;
    utility.vim-wakatime.enable = true;

    extraPlugins.claude-code = {
      package = pkgs.vimPlugins.claude-code-nvim;
      setup = "require('claude-code').setup()";
    };

    keymaps = [
      # General & NvChad defaults
      {
        mode = "n";
        key = ";";
        action = ":";
        desc = "CMD enter command mode";
      }
      {
        mode = "i";
        key = "jk";
        action = "<ESC>";
        desc = "Exit insert mode";
      }
      {
        mode = "n";
        key = "<Esc>";
        action = "<cmd>noh<CR>";
        desc = "General clear highlights";
      }
      {
        mode = "n";
        key = "<C-s>";
        action = "<cmd>w<CR>";
        desc = "General save file";
      }
      {
        mode = "n";
        key = "<C-c>";
        action = "<cmd>%y+<CR>";
        desc = "General copy whole file";
      }
      {
        mode = "n";
        key = "<leader>n";
        action = "<cmd>set nu!<CR>";
        desc = "Toggle line number";
      }
      {
        mode = "n";
        key = "<leader>rn";
        action = "<cmd>set rnu!<CR>";
        desc = "Toggle relative number";
      }
      {
        mode = "n";
        key = "<leader>ch";
        action = "<cmd>NvCheatsheet<CR>";
        desc = "Toggle NvCheatsheet";
      }
      {
        mode = "n";
        key = "<leader>ds";
        action = "vim.diagnostic.setloclist";
        lua = true;
        desc = "LSP diagnostic loclist";
      }

      # Insert-mode cursor movement (NvChad)
      {
        mode = "i";
        key = "<C-b>";
        action = "<ESC>^i";
        desc = "Move beginning of line";
      }
      {
        mode = "i";
        key = "<C-e>";
        action = "<End>";
        desc = "Move end of line";
      }
      {
        mode = "i";
        key = "<C-h>";
        action = "<Left>";
        desc = "Move left";
      }
      {
        mode = "i";
        key = "<C-l>";
        action = "<Right>";
        desc = "Move right";
      }
      {
        mode = "i";
        key = "<C-j>";
        action = "<Down>";
        desc = "Move down";
      }
      {
        mode = "i";
        key = "<C-k>";
        action = "<Up>";
        desc = "Move up";
      }

      # Window navigation
      {
        mode = "n";
        key = "<C-h>";
        action = "<C-w>h";
        desc = "Switch window left";
      }
      {
        mode = "n";
        key = "<C-l>";
        action = "<C-w>l";
        desc = "Switch window right";
      }
      {
        mode = "n";
        key = "<C-j>";
        action = "<C-w>j";
        desc = "Switch window down";
      }
      {
        mode = "n";
        key = "<C-k>";
        action = "<C-w>k";
        desc = "Switch window up";
      }

      # NvChad tabufline
      {
        mode = "n";
        key = "<leader>b";
        action = "<cmd>enew<CR>";
        desc = "Buffer new";
      }
      {
        mode = "n";
        key = "<Tab>";
        action = "function() require('nvchad.tabufline').next() end";
        lua = true;
        desc = "Buffer goto next";
      }
      {
        mode = "n";
        key = "<S-Tab>";
        action = "function() require('nvchad.tabufline').prev() end";
        lua = true;
        desc = "Buffer goto prev";
      }
      {
        mode = "n";
        key = "<leader>x";
        action = "function() require('nvchad.tabufline').close_buffer() end";
        lua = true;
        desc = "Buffer close";
      }
      {
        mode = "n";
        key = "<leader>X";
        action = "function() require('nvchad.tabufline').closeAllBufs() end";
        lua = true;
        desc = "Buffer close all";
      }

      # Comments (NvChad <leader>/)
      {
        mode = "n";
        key = "<leader>/";
        action = "gcc";
        noremap = false;
        desc = "Toggle comment";
      }
      {
        mode = "v";
        key = "<leader>/";
        action = "gc";
        noremap = false;
        desc = "Toggle comment";
      }

      # File tree
      {
        mode = "n";
        key = "<C-n>";
        action = "<cmd>NvimTreeToggle<CR>";
        desc = "NvimTree toggle window";
      }
      {
        mode = "n";
        key = "<leader>e";
        action = "<cmd>NvimTreeFocus<CR>";
        desc = "NvimTree focus window";
      }

      # Telescope + NvChad themes
      {
        mode = "n";
        key = "<leader>fa";
        action = "<cmd>Telescope find_files follow=true no_ignore=true hidden=true<CR>";
        desc = "Telescope find all files";
      }
      {
        mode = "n";
        key = "<leader>fo";
        action = "<cmd>Telescope oldfiles<CR>";
        desc = "Telescope find oldfiles";
      }
      {
        mode = "n";
        key = "<leader>fz";
        action = "<cmd>Telescope current_buffer_fuzzy_find<CR>";
        desc = "Telescope find in current buffer";
      }
      {
        mode = "n";
        key = "<leader>ma";
        action = "<cmd>Telescope marks<CR>";
        desc = "Telescope find marks";
      }
      {
        mode = "n";
        key = "<leader>pt";
        action = "<cmd>Telescope terms<CR>";
        desc = "Telescope pick hidden term";
      }
      {
        mode = "n";
        key = "<leader>th";
        action = "function() require('nvchad.themes').open() end";
        lua = true;
        desc = "NvChad theme picker";
      }

      # NvChad LSP extras
      {
        mode = "n";
        key = "<leader>ra";
        action = "function() require('nvchad.lsp.renamer')() end";
        lua = true;
        desc = "LSP NvRenamer";
      }
      {
        mode = "x";
        key = "<leader>fm";
        action = "function() require('conform').format({ lsp_format = 'fallback' }) end";
        lua = true;
        desc = "Format selection";
      }

      # NvChad native terminals
      {
        mode = "n";
        key = "<leader>h";
        action = "function() require('nvchad.term').new({ pos = 'sp' }) end";
        lua = true;
        desc = "Terminal new horizontal";
      }
      {
        mode = "n";
        key = "<leader>v";
        action = "function() require('nvchad.term').new({ pos = 'vsp' }) end";
        lua = true;
        desc = "Terminal new vertical";
      }
      {
        mode = [ "n" "t" ];
        key = "<A-h>";
        action = "function() require('nvchad.term').toggle({ pos = 'sp', id = 'htoggleTerm' }) end";
        lua = true;
        desc = "Terminal toggle horizontal";
      }
      {
        mode = [ "n" "t" ];
        key = "<A-v>";
        action = "function() require('nvchad.term').toggle({ pos = 'vsp', id = 'vtoggleTerm' }) end";
        lua = true;
        desc = "Terminal toggle vertical";
      }
      {
        mode = [ "n" "t" ];
        key = "<A-i>";
        action = "function() require('nvchad.term').toggle({ pos = 'float', id = 'floatTerm' }) end";
        lua = true;
        desc = "Terminal toggle floating";
      }
      {
        mode = "t";
        key = "<Esc>";
        action = "<C-\\><C-n>";
        desc = "Terminal normal mode";
      }
      {
        mode = "t";
        key = "<C-x>";
        action = "<C-\\><C-n>";
        desc = "Terminal escape terminal mode";
      }

      # Async floating cargo runner via nvchad.term.runner
      {
        mode = "n";
        key = "<C-t>";
        action = "function() require('nvchad.term').runner({ id = 'cargo', pos = 'float', cmd = 'cargo check' }) end";
        lua = true;
        desc = "Cargo check (float)";
      }
      {
        mode = "n";
        key = "<C-b>";
        action = "function() require('nvchad.term').runner({ id = 'cargo', pos = 'float', cmd = 'cargo build' }) end";
        lua = true;
        desc = "Cargo build (float)";
      }

      # Context menu (nvzone/menu) on right click
      {
        mode = [ "n" "v" ];
        key = "<RightMouse>";
        action = ''
          function()
            vim.cmd.exec('"normal! \\<RightMouse>"')
            local options = vim.bo.ft == "NvimTree" and "nvimtree" or "default"
            require("menu").open(options, { mouse = true })
          end
        '';
        lua = true;
        desc = "Open context menu";
      }

      # Extra DAP bindings
      {
        mode = "n";
        key = "<leader>dd";
        action = "function() require('dap').set_breakpoint(vim.fn.input('Breakpoint condition: ')) end";
        lua = true;
        desc = "Debugger conditional breakpoint";
      }
      {
        mode = "n";
        key = "<leader>dt";
        action = "<cmd>RustLsp testables<CR>";
        desc = "Debugger Rust testables";
      }
      {
        mode = "n";
        key = "<leader>dgt";
        action = "function() require('dap-go').debug_test() end";
        lua = true;
        desc = "Debugger Go test";
      }
      {
        mode = "n";
        key = "<leader>dgl";
        action = "function() require('dap-go').debug_last_test() end";
        lua = true;
        desc = "Debugger Go last test";
      }
    ];
  };
}
