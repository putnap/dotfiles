# The servers of this machine, a line for each port: port, program, the folder it works in, and the Rex terminal it was started
# in, if any; a last line of "." says that all were asked. servers.lua runs it: sh -c SCRIPT.
PATH=$PATH:/usr/sbin:/run/current-system/sw/bin

listening() {
  lsof -nP -iTCP -sTCP:LISTEN +c 0 -Fpcn | awk '
    /^p/ { pid = substr($0, 2) }
    /^c/ { program = substr($0, 2) }
    /^n/ { sub(/.*:/, ""); print pid "\t" $0 "\t" program }' | sort -u
}

# Every program started in a terminal of Rex has its id: Linux tells it in /proc, a Mac through ps.
terminal_of() {
  { tr '\0' '\n' < "/proc/$1/environ" || ps -Eww -o command= -p "$1" | tr ' ' '\n'; } | sed -n 's/^REX_BLOCK=//p' | head -n 1
}

listening | while IFS='	' read -r pid port program; do
  folder=$(lsof -a -d cwd -p "$pid" -Fn | sed -n 's/^n//p')
  printf '%s\t%s\t%s\t%s\n' "$port" "$program" "$folder" "$(terminal_of "$pid")"
done 2>/dev/null
echo .
