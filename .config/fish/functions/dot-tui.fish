function dot-tui --description 'TUI to manage dotfiles status (xplr-based)'
    # skip auto ls
    set -q autols_cmd; and set -g _autols_nowrap 1
    function _cleanup_dot_tui --on-event fish_postexec
        set -e _autols_nowrap
        functions -e _cleanup_dot_tui
    end

    set -q DOTFILES_DIR; or set -Ux DOTFILES_DIR $HOME/.dotfiles.git

    #--- Dependency check ---
    for cmd in xplr git
        if not command -sq $cmd
            echo "Error: $cmd is not installed."
            return 1
        end
    end

    #--- Locate this script's directory to find dot-tui config
    set -l script_dir (dirname (status filename))
    set -l xplr_config "$script_dir/../dot-tui/init.lua"

    if not test -f $xplr_config
        echo "Error: xplr config not found at $xplr_config"
        return 1
    end

    # Build tracked file list (relative paths from HOME)
    set -l tracked_file (mktemp)
    git --git-dir=$DOTFILES_DIR --work-tree=$HOME ls-files > $tracked_file 2>/dev/null

    #--- Setup action pipe (for Space toggle operations)
    set -l action_pipe (mktemp -u)
    mkfifo $action_pipe

    # Launch background listener to process toggle actions
    # Reads "add\nrelpath\n" or "remove\nrelpath\n" pairs from the pipe
    fish -c "
        while true
            set -l line1 (head -n1 $action_pipe 2>/dev/null)
            set -l line2 (head -n1 $action_pipe 2>/dev/null)
            if test -z \"\$line1\" -o -z \"\$line2\"
                break
            end
            if test \"\$line1\" = add
                _dot_add_helper \"\$line2\"
            else if test \"\$line1\" = remove
                _dot_remove_helper \"\$line2\"
            end
        end
    " &
    set -l listener_pid $last_pid

    #--- Launch xplr with isolated config
    set -x DOT_TRACKED_FILE $tracked_file
    set -x DOT_GITIGNORE_FILE "$HOME/.gitignore"
    set -x DOT_ACTION_PIPE $action_pipe

    xplr --config $xplr_config -- $HOME

    #--- Cleanup ---
    kill $listener_pid 2>/dev/null
    rm -f $tracked_file $action_pipe
end
