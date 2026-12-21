function _dot_remove_helper --description 'Helper to remove files from dotfiles management'
    if test (count $argv) -eq 0
        echo "No file specified"
        return 1
    end
    set -q DOTFILES_DIR; or set -Ux DOTFILES_DIR $HOME/.dotfiles.git
    set -l gitignore_file "$HOME/.gitignore"

    for target_file in $argv
        # Ensure path starts with / for gitignore specificity
        set -l anchored_path "$target_file"
        if not string match -q "/*" "$target_file"
            set anchored_path "/$target_file"
        end

        # Remove from git index (--cached keeps the actual file on disk)
        if git --git-dir=$DOTFILES_DIR --work-tree=$HOME ls-files --error-unmatch -- "$target_file" > /dev/null 2>&1
            git --git-dir=$DOTFILES_DIR --work-tree=$HOME rm --cached -- "$target_file"
            echo "Removed $target_file from dotfiles index"
        end

        # Remove the exact whitelist entry from .gitignore (literal match, no regex escaping issues)
        if test -f $gitignore_file
            if grep -Fxq -- "!$anchored_path" $gitignore_file
                set -l tmp (mktemp)
                grep -Fxv -- "!$anchored_path" $gitignore_file > $tmp
                cat $tmp > $gitignore_file
                rm -f $tmp
                echo "Removed whitelist entry for $anchored_path"
            end
        end
    end

    # Stage .gitignore changes
    if test -f $gitignore_file
        git --git-dir=$DOTFILES_DIR --work-tree=$HOME add $gitignore_file
    end
end
