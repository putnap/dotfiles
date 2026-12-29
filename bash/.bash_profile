# The dev box: a login continues in zsh. This file existing turns off /etc/profile.d/zz-devbox-zsh.sh, which does
# the same but too early for Rex: after a restart Rex starts a chat from bash, once bash has read these files.
. ~/.profile

# Rex has unset the variable by now, so this reads what bash was started with.
rex_resumes_a_program() { grep -qz '^ENV=.*/resume-jobs/' "/proc/$$/environ"; }

# The program starts after the first prompt; the second one means it has ended.
zsh_at_second_prompt() { PROMPT_COMMAND='PROMPT_COMMAND="exec zsh -l"'; }

if [[ $- == *i* && $- != *c* ]]; then
  if rex_resumes_a_program; then zsh_at_second_prompt; else exec zsh -l; fi
fi
