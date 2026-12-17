# Return early if not running interactively to prevent Ansible junk warnings
[[ $- != *i* ]] && return

# history
# Wo soll die History gespeichert werden?
HISTFILE=~/.zsh_history
HISTSIZE=10000
SAVEHIST=10000
setopt INC_APPEND_HISTORY
setopt HIST_IGNORE_DUPS
setopt HIST_IGNORE_SPACE
setopt correct
#
# plugins
source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
	ZSH_AUTOSUGGEST_STRATEGY=(history completion)
	ZSH_AUTOSUGGEST_HIGHLIGHT_STYLE='fg=8'
source /usr/share/fzf/key-bindings.zsh
source /usr/share/fzf/completion.zsh
eval "$(zoxide init zsh)"
source /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
#
# ############
# customization
# #############
#
# turn off auto-correct suggestions
# Source - https://superuser.com/a/1547557
# Posted by Abby Chau Yu Hoi, modified by community. See post 'Timeline' for change history
# Retrieved 2026-12-17, License - CC BY-SA 4.0

unsetopt correct_all
unsetopt correct

#
# Signal-Hooks für das Kitty Python-Interface
precmd() {
    # Sendet: "idle:::[Aktueller Pfad]"
    print -Pn "\e]2;idle:::%~\a"
}

preexec() {
    # $1 enthält den rohen Ausführungsbefehl (z.B. "sudo pacman -Syu")
    # Sendet: "[Befehl]:::[Aktueller Pfad]"
    print -Pn "\e]2;$1:::%~\a"
}
#
# Dein gewünschter minimaler Prompt
PROMPT='󰉋 %~ %% '
#
#
# ##########################################################
# Zsh Tastatur-Fix
bindkey  "^[[H"   beginning-of-line       # Pos1
bindkey  "^[[F"   end-of-line             # Ende
bindkey  "^[[3~"  delete-char             # Entf
bindkey  "^[[1;5C" forward-word           # Strg + Pfeil Rechts
bindkey  "^[[1;5D" backward-word          # Strg + Pfeil Links
#
# alias
[[ -f "$HOME/.alias" ]] && source "$HOME/.alias"
[[ -f "$HOME/.vaultwarden" ]] && source "$HOME/.vaultwarden"


# Added by Antigravity CLI installer
export PATH="/home/kevin/.local/bin:$PATH"
export PATH="/home/kevin/.local/bin:$PATH"
