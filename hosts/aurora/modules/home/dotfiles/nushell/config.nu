# Nushell configuration

$env.config = {
    show_banner: false
    edit_mode: emacs
    cursor_shape: {
        emacs: line
        vi_insert: line
        vi_normal: block
    }
    history: {
        max_size: 100_000
        sync_on_enter: true
        file_format: "sqlite"
        isolation: false
    }
    completions: {
        case_sensitive: false
        quick: true
        partial: true
        algorithm: "fuzzy"
        use_ls_colors: true
    }
    shell_integration: {
        osc2: true
        osc7: true
        osc8: true
        osc9_9: false
        osc133: true
        osc633: true
        reset_application_mode: true
    }
}

# Aliases (keep Nushell's structured `ls` and `open` intact)
alias ll = eza -l --git
alias la = eza -la --git
alias lt = eza --tree
alias tree = eza --tree --git-ignore --group-directories-first
alias cat = bat
alias lg = lazygit
alias gs = git status
alias gp = git push
alias gl = git pull
