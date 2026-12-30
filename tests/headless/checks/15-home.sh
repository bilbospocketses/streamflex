# HOME unset, as for a systemd system service with no User= or a launch through `env -i`. The
# launcher used to pass getenv("HOME")'s NULL into its log and config paths and crash before it
# logged anything. Without HOME it asks the user database for the home folder, as a login shell
# does; with no entry there either, it logs to stderr. Both premises are asserted first: tester has
# a home in the user database, and uid 4321 has no entry at all.
tester_home_in_db=$(getent passwd tester | cut -d: -f6)
unknown_in_db=$(getent passwd 4321)

# The launcher's command line with HOME taken out of its environment and, when given, run as that
# user id (with no groups) instead of tester
without_home() {
    local word
    no_home=()
    for word in "${TESTER[@]}"; do
        case $word in
            "HOME=$TESTER_HOME") no_home+=(-u HOME) ;;
            --reuid=tester) no_home+=("--reuid=${1:-tester}") ;;
            --regid=tester) no_home+=("--regid=${1:-tester}") ;;
            --init-groups) [ -n "${1:-}" ] && no_home+=(--clear-groups) || no_home+=(--init-groups) ;;
            *) no_home+=("$word") ;;
        esac
    done
}

# HOME unset: the log goes to the user database's home, and the config search finds the user's
# ~/.config/streamflex/config.ini there. The launcher is a copy with no config beside it, so the
# search reaches that folder.
rm -rf /opt/sf-home "$TESTER_HOME/.config/streamflex"
mkdir -p /opt/sf-home "$TESTER_HOME/.config/streamflex"
cp /work/build/streamflex /opt/sf-home/ && cp -r /work/build/assets /opt/sf-home/
cp "$FX/f15-home.ini" "$TESTER_HOME/.config/streamflex/config.ini"
chown -R tester:tester "$TESTER_HOME/.config"
without_home
( TESTER=("${no_home[@]}"); exe=/opt/sf-home/streamflex CFG=none run_quick f15-nohome )
ok=1
[ "$tester_home_in_db" = "$TESTER_HOME" ] && ran_clean f15-nohome \
    && grep -qx "Config file found: $TESTER_HOME/.config/streamflex/config.ini" "$out/f15-nohome.log" && ok=0
result "HOME unset: the log and the config are found in the user database's home (exit $(cat "$out/f15-nohome.code"))" $ok
[ "$tester_home_in_db" = "$TESTER_HOME" ] || echo "      tester's home in the user database is '$tester_home_in_db', not $TESTER_HOME: fix the premise"
grep -m3 -E 'AddressSanitizer|runtime error' "$out/f15-nohome.err" | sed 's/^/      /'
rm -rf /opt/sf-home "$TESTER_HOME/.config/streamflex"

# HOME unset and a user id the user database does not know: there is no home to keep a log in, so
# it goes to stderr, and the launcher runs as usual
without_home 4321
( TESTER=("${no_home[@]}"); CFG=$FX/f15-home.ini run_quick f15-nouser )
ok=1
[ -z "$unknown_in_db" ] && ran_clean f15-nouser \
    && grep -q '^No home folder: HOME is not set and the user database gives no usable home for this user, so the log goes to stderr$' "$out/f15-nouser.err" \
    && grep -q "^Loading menu 'Main'" "$out/f15-nouser.err" && ok=0
result "HOME unset and no user database entry: the log goes to stderr (exit $(cat "$out/f15-nouser.code"))" $ok
[ -z "$unknown_in_db" ] || echo "      uid 4321 has an entry in the user database: fix the premise"
grep -m3 -E 'AddressSanitizer|runtime error' "$out/f15-nouser.err" | sed 's/^/      /'

# A log file that cannot be opened (a folder has its name here; on Windows, a program folder the user may not
# write to) sends the log to stderr with a line saying so, and never stops the launcher: with -d, where opening
# it used to fail again for each line logged until the stack was full, and without -d, where the first error
# logged, a library icon that does not exist, used to end the launcher. STREAMFLEX_TEST_NO_MESSAGE_BOX leaves
# out the box such an end shows and waits on.
f15_no_log="Could not open the log file $LOG, so the log goes to stderr"
rm -f "$LOG"
mkdir -p "$LOG" && chown -R tester:tester "$TESTER_HOME/.local"
STREAMFLEX_TEST_NO_MESSAGE_BOX=1 CFG=$FX/f15-home.ini run_quick f15-nolog
ok=1
[ -d "$LOG" ] && [ "$(grep -cxF "$f15_no_log" "$out/f15-nolog.err")" = 1 ] && grep -qx 'Log is outputted to stderr' "$out/f15-nolog.out" \
    && grep -q "^Loading menu 'Main'" "$out/f15-nolog.err" && ran_clean f15-nolog && ok=0
result "a log file that cannot be opened: with -d the log goes to stderr, and the launcher runs on (exit $(cat "$out/f15-nolog.code"))" $ok
grep -m3 -E 'AddressSanitizer|runtime error' "$out/f15-nolog.err" | sed 's/^/      /'

# A function to run the launcher without -d until the screen shows the menu's own background, then end it. It
# keeps the run's files as run_keys does, and is retried in the leak pass as that is
f15_plain() { with_tracer_retry "$1" f15_plain_once "$1"; }
f15_plain_once() {
    local name=$1 pid
    rm -f "$out/$name.seen" "$out/$name.pixels"
    STREAMFLEX_TEST_NO_MESSAGE_BOX=1 "${TESTER[@]}" "$exe" -c "$FX/$name.ini" > "$out/$name.out" 2> "$out/$name.err" &
    pid=$!
    wait_for "the screen to show the menu ($name)" "$pid" screen_reads "$name" menu 5,5=30,45,60 && echo 'menu yes' > "$out/$name.seen"
    stop_run "$pid" "$name"
    echo "$?" > "$out/$name.code"
}
f15_plain f15-nolog-icon
ok=1
[ -d "$LOG" ] && [ "$(grep -cxF "$f15_no_log" "$out/f15-nolog-icon.err")" = 1 ] \
    && grep -qF "Entry 'One' in menu 'Main': no library icon named 'nosuchicon'" "$out/f15-nolog-icon.err" \
    && grep -qx 'menu yes' "$out/f15-nolog-icon.seen" 2> /dev/null && ran_clean f15-nolog-icon && ok=0
result "a log file that cannot be opened: without -d a missing icon is told on stderr, and the menu shows (exit $(cat "$out/f15-nolog-icon.code"))" $ok
grep -m3 -E 'AddressSanitizer|runtime error' "$out/f15-nolog-icon.err" | sed 's/^/      /'
rmdir "$LOG"
