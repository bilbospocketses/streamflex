# What the launcher does with a command once it is run: one it launched and that has finished is reaped, one that is a
# .desktop file runs its Exec line without the field codes, and a QuitCmd that itself quits ends the launcher once,
# with the exit code of what ended it.

# A function to list the children of the process PID that have finished and that nothing has waited for (zombies).
# A process's state and its parent come after its name in brackets, which may hold spaces
f27_zombies() {
    local file stat state parent
    for file in /proc/[0-9]*/stat; do
        read -r stat 2> /dev/null < "$file" || continue
        stat=${stat##*") "}
        read -r state parent _ <<< "$stat"
        [ "$state" = Z ] && [ "$parent" = "$1" ] && basename "$(dirname "$file")"
    done
    return 0
}
f27_has_zombie() { [ -n "$(f27_zombies "$1")" ]; }

# A function to tell whether the entry's command has run at least N times: each run adds a line
f27_ran() { [ "$(wc -l < "$TESTER_HOME/f27-ran" 2> /dev/null || echo 0)" -ge "$1" ]; }

# Functions for +keys (see run_keys), called with the run's NAME and PID: once the first command has finished,
# note its zombie; once the second has run, note the zombies there are then
f27_first() { wait_for 'the first command to finish' "$2" f27_has_zombie "$2"; f27_zombies "$2" > "$out/$1.first"; }
f27_second() { wait_for 'the second command to run' "$2" f27_ran 2; f27_zombies "$2" > "$out/$1.second"; }

# Two short commands launched: the first is a zombie once it has finished, as nothing waits for it, and is reaped as
# the second is launched (before its fork, so once the second has run there is no race). Without that, each app
# launched stays a zombie until the launcher ends
rm -f "$TESTER_HOME/f27-ran" "$out/f27-fork.first" "$out/f27-fork.second"
run_keys f27-fork Return +f27_first Return +f27_second
ok=1
f27_pid=$(cat "$out/f27-fork.first" 2> /dev/null)
f27_ran 2 && [ "$(wc -w <<< "$f27_pid")" = 1 ] && [ -f "$out/f27-fork.second" ] \
    && ! grep -qx "$f27_pid" "$out/f27-fork.second" && ran_clean f27-fork && ok=0
result "commands: one that has finished is reaped as the next is launched (exit $(cat "$out/f27-fork.code"))" $ok
echo "      zombies after the first: $(tr '\n' ' ' < "$out/f27-fork.first"); after the second: $(tr '\n' ' ' < "$out/f27-fork.second")"
rm -f "$TESTER_HOME/f27-ran"

# A tile whose command is a .desktop file runs its Exec line, here a script that writes the arguments it was given to
# ~/f27-args, one a line: the field codes %U and %f are not among them, and "50 %%" is the one argument "50 %"
f27_app() { wait_for 'the app to write its arguments' "$2" [ -e "$TESTER_HOME/f27-args" ]; }
rm -f "$TESTER_HOME/f27-args" "$TESTER_HOME/f27-args.part"
run_keys f27-desktop Return +f27_app
ok=1
printf '%s\n' --fullscreen '50 %' last > "$out/f27-want"
cmp -s "$out/f27-want" "$TESTER_HOME/f27-args" && ran_clean f27-desktop && ok=0
result "commands: a .desktop file's app is launched without the field codes (exit $(cat "$out/f27-desktop.code"))" $ok
echo "      its arguments: $(paste -sd'|' "$TESTER_HOME/f27-args" 2> /dev/null)"
rm -f "$TESTER_HOME/f27-args"

# QuitCmd=:quit, which the settings' command list offers, quits: the command is run once, and the launcher ends
# with exit code 0, where each quit used to run it again until the stack was full
run_quick f27-quitcmd
ok=1
[ "$(grep -cx 'Quitting program' "$out/f27-quitcmd.log")" = 2 ] && ran_clean f27-quitcmd && ok=0
result "commands: QuitCmd=:quit quits, once (exit $(cat "$out/f27-quitcmd.code"))" $ok
grep -m3 -E 'AddressSanitizer|runtime error' "$out/f27-quitcmd.err" | sed 's/^/      /'

# A fatal error with the same QuitCmd still ends with exit code 1, not with the :quit's 0. The error is check 05's: with
# no base path from SDL, the clock's bundled font is not found
STREAMFLEX_TEST_NO_BASE_PATH=1 STREAMFLEX_TEST_NO_MESSAGE_BOX=1 run_quick f27-fatal
ok=1
grep -qx 'Could not load default font' "$out/f27-fatal.log" \
    && [ "$(grep -cx 'Quitting program' "$out/f27-fatal.log")" = 2 ] && ran_clean f27-fatal 1 && ok=0
result "commands: a fatal error with QuitCmd=:quit ends with exit code 1 (exit $(cat "$out/f27-fatal.code"))" $ok
grep -m3 -E 'AddressSanitizer|runtime error' "$out/f27-fatal.err" | sed 's/^/      /'
