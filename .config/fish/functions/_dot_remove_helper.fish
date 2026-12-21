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
    end

    # Remove from git index (--cached keeps the actual file on disk)
    if git --git-dir=$DOTFILES_DIR --work-tree=$HOME Ls-files --error-unmatch "$ target_file" > /dev/null 2>&1
        git --git-dir=$DOTFILES_DIR --work-tree=$HOME rm --cached "$target_file"
        echo "Removed $target_file from dotfiles index"
    end

    # Remove the whitelist entry from .gitignore
    if test -f $gitignore_file
        if grep -Fq "!$anchored_path" $gitignore_file
            #Use sed to delete the exact line
            sed -i "\|^!$anchored_path\$|d" $gitignore_file
            echo "Removed whitelist entry for $anchored_path"
        end
    end

    #Stage.gitignore changes
    if test -f $gitignore_file
        git --git-dir=$DOTFILES_DIR --work-tree=$HOME add $gitignore_file
    end
end
