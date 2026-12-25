#!/bin/bash
# StreamFlex headless checks. Builds the launcher with ASan and UBSan, starts a virtual X display,
# runs fixture configs (some with key presses) and reads the debug log, the files they write and
# the screen. Runs inside the image built from this folder's Dockerfile (Debian) or
# Dockerfile.fedora (Fedora 45), with the repo mounted read-only at
# /src and an output folder at /out. No step branches on the distribution: what differs between
# the images is detected, or declared by the image (LEAK_SUPPRESSIONS, the leak pass's suppressions).
#   run.sh <label>              every check in checks/, in name order
#   run.sh <label> scrollfail   item 11 only: the scroll arrow's texture is forced to fail,
#                               a path no config or input can reach
#   run.sh <label> leaks        every check again, with LeakSanitizer on: a run that leaks fails
#                               its check, and each leak is listed at the end as a failure too.
#                               A run whose leak check never ran, because LeakSanitizer's tracer
#                               could not attach, is run once more (with_tracer_retry)
#   run.sh <label> tsan         00-harness.sh, 30-backgrounds.sh and 60-timing.sh only, built
#                               with ThreadSanitizer instead of ASan and UBSan: the menu icons'
#                               decode threads (Task 1.13), the slideshow's loader thread and
#                               the image loaders they share. A data race fails the run that
#                               showed it; tsan.supp (beside this file) says what is suppressed
#   run.sh <label> [leaks] K/N  shard K of N of either pass, a run of its own in its own
#                               container: the build, Xvfb, the fixtures and each check file
#                               marked "Every shard runs this file" (00-harness.sh,
#                               90-titles-fit.sh, 95-every-run.sh) run in every shard, and each
#                               other check file in exactly one, planned from its measured time so
#                               the shards take about as long. Its console says which check file
#                               each result belongs to (SHARD lines). merge.py adds the N consoles
#                               up into the pass's one result, and fails when they are not one
#                               complete run; run-shards.ps1 (Windows) runs a set of passes in
#                               shards and merges each. A shard alone is not the pass: only the
#                               merge is.
#   run.sh <label> [leaks] [K/N] timing|rest
#                               only the check files with a line "# Timing-sensitive" (timing), or
#                               only those without one (rest), and in both the files every shard
#                               runs. A file is timing-sensitive when a loaded box could change its
#                               results: they read wall time, frame rates, frame gaps or durations,
#                               or a hold or a wait that scheduling latency can cut short or
#                               stretch. The timing set needs a quiet box; the rest can run beside
#                               other work. Run in shards, the two sets of one tree run every check
#                               file once between them, which merge.py --cover proves. The marked
#                               files are pinned in timing_pinned below, so a mark cannot be lost
#                               or added without a word.
# The build defines STREAMFLEX_TEST_HOOKS, which only this harness does: each hook it enables sits
# under #ifdef STREAMFLEX_TEST_HOOKS in src/, and a STREAMFLEX_TEST_* environment variable drives it.
# Prints PASS or FAIL per check and exits non-zero when any failed. Every run's output, log and
# exit code are kept in /out/<label>.
set -u
# The display's scale is pinned: no GDK or SDL scale reaches the launcher unless a check sets one
# (47-screen.sh's Scale leg), and Xvfb has no X resources, so no Xft.dpi
unset GDK_SCALE GDK_DPI_SCALE SDL_VIDEO_X11_SCALING_FACTOR
label=${1:-}
fault= shard= selection=
case $label in
    '' | . | .. | */*) echo "usage: run.sh <label> [scrollfail|leaks|tsan] [K/N] [timing|rest], where <label> names a folder in /out"; exit 2 ;;
esac
# The shard and the selection are arguments, never the environment: a variable left set could
# quietly turn a whole pass into part of one, which would still end "0 failed". Each comes once,
# in this order: the mode, the shard, the selection.
for arg in "${@:2}"; do
    case $arg in
        '') ;;
        scrollfail | leaks | tsan) [ -z "$fault$shard$selection" ] || { echo "the mode comes first, once"; exit 2; }
                                   fault=$arg ;;
        */*) [ -z "$shard$selection" ] || { echo "a shard comes after the mode and before the selection, once"; exit 2; }
             shard=$arg ;;
        timing | rest) [ -z "$selection" ] || { echo "a selection comes last, once"; exit 2; }
                       selection=$arg ;;
        *) echo "unknown mode '$arg'"; exit 2 ;;
    esac
done
[ "$fault" != scrollfail ] || [ -z "$selection" ] || { echo "scrollfail runs one check, so it has no selection"; exit 2; }
[ "$fault" != tsan ] || [ -z "$selection" ] || { echo "tsan runs three check files, so it has no selection"; exit 2; }
shard_k= shard_n=
if [ -n "$shard" ]; then
    [[ $shard =~ ^([1-9][0-9]{0,2})/([1-9][0-9]{0,2})$ ]] && [ "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ] \
        || { echo "unknown shard '$shard': give K/N, with 1 <= K <= N"; exit 2; }
    shard_k=${BASH_REMATCH[1]} shard_n=${BASH_REMATCH[2]}
    [ "$fault" != scrollfail ] || { echo "scrollfail runs one check, so it has no shards"; exit 2; }
    [ "$fault" != tsan ] || { echo "tsan runs three check files, so it has no shards"; exit 2; }
fi
HERE=/src/tests/headless
FX=$HERE/fixtures
out=/out/$label
rm -rf "$out"; mkdir -p "$out"

# Build a copy of the source, without the Windows build tree (vcpkg, several GB), .git, or the
# output of an earlier run that CONTRIBUTING's command keeps in the repo. Folders the build and
# the checks never read are left out too: .superpowers (notes that change while a set runs),
# design, branding and .github. A shard's digest is of this copy, so a change in them between
# two shards' starts does not part their trees.
rm -rf /work; mkdir -p /work
tar -C /src --exclude=./build --exclude=./.git --exclude=./headless-out --exclude=./.superpowers \
    --exclude=./design --exclude=./branding --exclude=./.github -cf - . | tar -C /work -xf -

# Seconds each check file took on 2026-10-07 (the mean of the Debian, Fedora and both leak
# passes at 8c37db5, after the build); 64-settings-restart.sh's is the same mean from 2026-10-08,
# at 9550682; 49-fade-wall-time.sh's is an estimate (its two runs wait about 9 s and 5 s, plus
# start-up). The *-timing.sh files but 60-timing.sh took their cases from the file of the same name
# without "-timing" (62's, two files: -timing and -pad-timing) on 2026-10-13: each part's time is that
# file's, times the share its runs took of the file in a full set at 7bcdbd7 (by the time each run's
# files were written). They only balance the shards: a check file missing here counts as 60 s, and a
# stale time makes the shards uneven, never a check lost or run twice. 48-pad-repeat.sh's is its
# 11 s in that full set, times check 62's ratio of its time here to its time there (1069 to 1282
# s), so that the timing set's two shards plan even. 47-screen.sh's and 47-screen-timing.sh's are
# estimates from their runs' waits (Task 1.6b), and 48-device-loss.sh's from its fifteen runs' and
# 48-device-loss-timing.sh's from its two runs' (Tasks 1.7a, 1.7b and 1.8b), until a set measures them;
# 60-settings-background.sh's and 70-chroma.sh's add Task 1.8b's two quick runs and its background count
# to their measured times, by estimate too, and 60-settings-background.sh's and
# 60-settings-background-timing.sh's add Task 1.9a's runs (f60-winrest, about 15 s; f60-moderest, about
# 10 s) the same way. 67-wayland.sh's and 67-wayland-timing.sh's are estimates from their runs (Task
# 1.10: on Weston 15 six runs and three Weston starts, on Weston 14 three runs; the launch case on
# Weston 15 only), until a set measures them. 66-pad-power.sh's is an estimate from its runs (Task
# 1.11b: four runs, about 3 s each to start and stop, and sixteen steps of about 1.5 s each, a 1 s
# floor and a screen read), until a set measures it. 60-timing.sh checks the Timing: lines and reads no
# duration, so it is in the rest set; its time is an estimate from its seven runs (Task 1.12: two menus
# of 48 icons decoded under ASan with a key between them, about 10 s, and a slideshow start that quits,
# about 3 s, with a little more for the leak pass; Task 1.13: two icons read on screen, about 5 s, the
# two menus again with no decode thread, about 10 s, and two menus of 48 XPM icons, about 4 s each;
# Task 1.17: a menu of one broken SVG icon, about 3 s), until a set measures it. 72-fallback-fonts.sh's
# is the mean of the four rest passes at bc8bd30, on 2026-10-14 (38 to 40 s each). The menu-editing
# checks' (80-menus-live.sh to 87-menus-log.sh) are the mean of the four passes in CI's build.yml run
# 39162761021 at 2acc058, on 2026-10-18 (each file's SHARD BEGIN to SHARD END, by the job log's times).
# 68-media-keys.sh's is an estimate from its runs (thirty-one runs, about 4 s each to start and stop,
# and about 310 keys, each waited on for its frame and a second more under ASan), until a set measures it.
# 27-commands.sh's (three runs), and what 15-home.sh's two runs with no log file add to its time, are estimates too.
declare -A shard_seconds=(
    [10-grid.sh]=10 [15-home.sh]=8 [20-refresh.sh]=1 [25-menus.sh]=2 [27-commands.sh]=11 [30-backgrounds.sh]=20
    [40-titles.sh]=11 [41-parse.sh]=18 [42-features.sh]=18 [45-shadows.sh]=3 [46-region.sh]=2
    [47-screen.sh]=100 [47-screen-timing.sh]=12
    [48-device-loss.sh]=150 [48-device-loss-timing.sh]=20 [48-pad-repeat.sh]=9 [49-fade-wall-time.sh]=25
    [50-settings.sh]=174 [50-settings-timing.sh]=29 [55-settings-pages.sh]=214 [55-settings-pages-timing.sh]=17
    [58-settings-pickers.sh]=483 [58-settings-pickers-timing.sh]=23
    [59-settings-fonts.sh]=390 [59-settings-fonts-timing.sh]=26
    [60-settings-background.sh]=145 [60-settings-background-timing.sh]=66 [60-timing.sh]=38
    [62-settings-bindings.sh]=658 [62-settings-bindings-timing.sh]=202 [62-settings-bindings-pad-timing.sh]=209
    [63-settings-mappings.sh]=70 [64-settings-restart.sh]=216 [65-settings-reasons.sh]=49
    [66-pad-power.sh]=45 [67-wayland.sh]=20 [67-wayland-timing.sh]=6 [68-media-keys.sh]=595
    [70-chroma.sh]=3 [72-fallback-fonts.sh]=40 [80-menus-live.sh]=47 [84-keyboard.sh]=543
    [82-tiles.sh]=463 [81-apps.sh]=103 [83-move.sh]=158 [85-icons.sh]=109 [86-hold-ok.sh]=14 [86-hold-ok-timing.sh]=87 [87-menus-log.sh]=25
)

# The check files with a line "# Timing-sensitive". A mark lost would move its file into the rest
# set, which may run beside other work, and no check would fail for it; so the marks must match
# this list, or nothing runs. A file added or renamed, or a mark changed, changes it.
timing_pinned=(42-features.sh 47-screen-timing.sh 48-device-loss-timing.sh 48-pad-repeat.sh 49-fade-wall-time.sh
               50-settings-timing.sh 55-settings-pages-timing.sh 58-settings-pickers-timing.sh
               59-settings-fonts-timing.sh 60-settings-background-timing.sh 62-settings-bindings-pad-timing.sh
               62-settings-bindings-timing.sh 67-wayland-timing.sh 86-hold-ok-timing.sh)

# A function to find the check files and choose the ones this run runs (checks, in name order):
# with no selection all of them; with timing those marked "# Timing-sensitive", with rest the
# others, and with either those marked "Every shard runs this file". The others are kept in
# left_out. Stops the run when the marks do not match timing_pinned, or a file has both marks.
select_checks() {
    local check base restore marked=() both=() every
    restore=$(shopt -p nullglob); shopt -s nullglob
    checks=("$HERE"/checks/*.sh)
    eval "$restore"
    [ "${#checks[@]}" -gt 0 ] || { echo "NO CHECKS FOUND in $HERE/checks"; exit 2; }
    local -a all=("${checks[@]}")
    checks=() left_out=()
    for check in "${all[@]}"; do
        base=${check##*/} every=
        grep -q '^# Every shard runs this file' "$check" && every=yes
        if grep -q '^# Timing-sensitive' "$check"; then
            marked+=("$base")
            [ -z "$every" ] || both+=("$base")
            [ "$selection" != rest ] || [ -n "$every" ] || { left_out+=("$base"); continue; }
        else
            [ "$selection" != timing ] || [ -n "$every" ] || { left_out+=("$base"); continue; }
        fi
        checks+=("$check")
    done
    [ "${#both[@]}" = 0 ] || { echo "MARKED BOTH TIMING-SENSITIVE AND EVERY SHARD: ${both[*]}"; exit 2; }
    # Compared as sets, in one order whatever the locale sorts the files by
    [ "$(printf '%s\n' "${marked[@]}" | LC_ALL=C sort)" = "$(printf '%s\n' "${timing_pinned[@]}" | LC_ALL=C sort)" ] \
        || { echo "THE TIMING-SENSITIVE MARKS DO NOT MATCH timing_pinned in run.sh"
             echo "  marked: ${marked[*]:-none}"
             echo "  pinned: ${timing_pinned[*]}"
             exit 2; }
}
[ "$fault" = scrollfail ] || select_checks
# The tsan mode runs the three check files whose runs start the threads that decode images: the
# harness's own (whose helpers the others rely on), the backgrounds' (the slideshow's loader) and
# the timing's (the menu icons' decode threads, two menus of 48 icons)
if [ "$fault" = tsan ]; then
    tsan_checks=()
    for check in "${checks[@]}"; do
        case ${check##*/} in
            00-harness.sh | 30-backgrounds.sh | 60-timing.sh) tsan_checks+=("$check") ;;
        esac
    done
    [ "${#tsan_checks[@]}" = 3 ] || { echo "THE TSAN MODE'S THREE CHECK FILES ARE NOT ALL IN $HERE/checks"; exit 2; }
    checks=("${tsan_checks[@]}")
fi
# An unsharded run with a selection says what it left out (a shard's plan does, in its own words)
[ -n "$shard_k" ] || [ -z "$selection" ] \
    || echo "Selection: $selection, ${#checks[@]} check files; left out: ${left_out[*]:-none}"

# A function to plan the shards and print the plan. A check file with a line "# Every shard runs
# this file" runs in every shard; each other one goes, longest first, to the shard with the least
# time so far (the lowest-numbered on a tie), so every shard works out the same plan. Prints the
# shard's header (with the selection, and a digest of the source it copied, so shards of different
# trees cannot be merged), then a DECLARED line for each check file the selection runs and the
# shard that runs it: (build) first, and (leaks) last in the leak pass, are the build's result and
# the LEAK lines. Each check file the selection leaves out has a LEFT OUT line of its own.
shard_plan() {
    local check base seconds k best tree
    local -a load
    declare -gA shard_of=()
    shard_checks=("${checks[@]}")
    for check in "${shard_checks[@]}"; do
        grep -q '^# Every shard runs this file' "$check" && shard_of[${check##*/}]=every
    done
    for ((k = 1; k <= shard_n; k++)); do load[k]=0; done
    while read -r seconds base; do
        best=1
        for ((k = 2; k <= shard_n; k++)); do [ "${load[k]}" -lt "${load[best]}" ] && best=$k; done
        shard_of[$base]=$best
        load[best]=$((load[best] + seconds))
    done < <(for check in "${shard_checks[@]}"; do
                 base=${check##*/}
                 [ "${shard_of[$base]:-}" = every ] || echo "${shard_seconds[$base]:-60} $base"
             done | LC_ALL=C sort -k1,1nr -k2,2)
    tree=$(find /work -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum | sha256sum | cut -c1-16)
    echo "SHARD $shard_k of $shard_n: label $label, mode ${fault:-plain}, selection ${selection:-all}, tree $tree, planned ${load[shard_k]} s"
    echo "SHARD DECLARED (build) every"
    for check in "${shard_checks[@]}"; do echo "SHARD DECLARED ${check##*/} ${shard_of[${check##*/}]}"; done
    [ "$fault" != leaks ] || echo "SHARD DECLARED (leaks) every"
    for base in "${left_out[@]}"; do echo "SHARD LEFT OUT $base"; done
}
[ -z "$shard_k" ] || shard_plan

# A function to open a shard's section NAME (a check file, (build) or (leaks)): the results
# between it and shard_end are NAME's. An unsharded run prints nothing.
shard_begin() {
    [ -n "$shard_k" ] || return 0
    echo "SHARD BEGIN $1"
    shard_mark=$results
}

# A function to close the section NAME with the number of results it gave, which merge.py
# matches against the lines it reads, so a console that lost or gained a line does not add up
shard_end() {
    [ -n "$shard_k" ] || return 0
    echo "SHARD END $1 $((results - shard_mark))"
}

if [ "$fault" = scrollfail ]; then
    sed -i 's|^    if (scroll->texture == NULL)|    SDL_DestroyTexture(scroll->texture); scroll->texture = NULL; /* FAULT */\n&|' /work/src/image.c
    grep -q 'FAULT' /work/src/image.c || { echo "FAULT NOT INJECTED"; exit 2; }
fi

flags="-fsanitize=address,undefined -fno-omit-frame-pointer -DSTREAMFLEX_TEST_HOOKS"
linker_flags="-fsanitize=address,undefined"
if [ "$fault" = tsan ]; then
    # ThreadSanitizer cannot share a build with ASan, so the tsan mode has neither ASan nor UBSan
    flags="-fsanitize=thread -fno-omit-frame-pointer -DSTREAMFLEX_TEST_HOOKS"
    linker_flags="-fsanitize=thread"
fi
cmake -S /work -B /work/build -DCMAKE_BUILD_TYPE=Debug -DCMAKE_C_FLAGS="$flags" \
      -DCMAKE_EXE_LINKER_FLAGS="$linker_flags" > "$out/configure.log" 2>&1 \
    || { echo "CONFIGURE FAILED"; tail -20 "$out/configure.log"; exit 2; }
cmake --build /work/build -j"$(nproc)" > "$out/build.log" 2>&1 \
    || { echo "BUILD FAILED"; tail -30 "$out/build.log"; exit 2; }

failures=0 results=0
result() {
    if [ "$2" = 0 ]; then echo "PASS  $1"; else echo "FAIL  $1"; failures=$((failures + 1)); fi
    results=$((results + 1))
}

# A compiler warning in our code fails the run; the bundled libraries in src/external are not
# ours. make's own warnings are left out: a busy host can step the container's clock, and make
# then warns of a clock skew, which says nothing about the code.
warnings=$(grep -iE 'warning:' "$out/build.log" | grep -vE '^g?make(\[[0-9]+\])?: ')
ours=$(printf '%s\n' "$warnings" | grep -v '^/work/src/external/' | sed '/^$/d')
printf '%s\n' "$warnings" | sed '/^$/d; s/^/BUILD WARNING: /'
ok=1; [ -z "$ours" ] && ok=0
shard_begin '(build)'
result "the build has no compiler warnings outside src/external" $ok
shard_end '(build)'

# The bound on every wait for something that may never happen: a log line, a key's frame, a screen
# showing what it should, a file, a quit by itself, an exit once told to. It is a hang guard, never a
# time limit on a launcher that is only slow: 130 s, ten times the longest CI has seen a healthy
# launcher do nothing (13 s, wait_frame says where), and at least 120 s. Healthy waits end on their
# event, most within a second or two, so the guard costs nothing unless something hangs; a wait that
# reaches it says HUNG on the console (stderr, so a wait inside a $(...) keeps its output clean),
# which also keeps a red run printing for CI's stall watch.
guard_s=130

# A function to wait, polling every 0.2 s, until the command after WHAT and PID succeeds. PID, when
# not empty, is the launcher's: once it has exited, the command is tried once more and the wait ends
# there, as nothing more comes from it. Fails when the command never succeeds; a wait that reached
# guard_s says "HUNG: waited 130 s for WHAT".
wait_for() {
    local what=$1 pid=$2 end=$((SECONDS + guard_s + 1))
    shift 2
    while [ "$SECONDS" -lt "$end" ]; do
        "$@" && return 0
        if [ -n "$pid" ] && ! running "$pid"; then "$@"; return; fi
        sleep 0.2
    done
    "$@" && return 0
    echo "HUNG: waited $guard_s s for $what" >&2
    return 1
}

# A function to tell whether the X display DISPLAY (:N) takes connections
display_up() { DISPLAY=$1 command xdotool getdisplaygeometry > /dev/null 2>&1; }

# Xvfb reports a refresh rate of 0, which the launcher must survive (item 22). -ac lets the
# unprivileged test user connect to it.
Xvfb :99 -screen 0 1920x1080x24 -ac > /dev/null 2>&1 &
export DISPLAY=:99
wait_for 'Xvfb :99 to take connections' '' display_up :99 || { echo "Xvfb DID NOT START"; exit 2; }

# A function standing in for xdotool. A function key pressed, let go or both (key, keydown or keyup
# with one F key) goes through key.py, by its keycode with no modifier held: Fedora's keymap makes
# xdotool hold Alt down for every F key, which a key capture would catch (key.py says why). Anything
# else goes to xdotool itself. While run_keys drives a launcher (frame_pid, its PID), a key pressed
# (key or keydown, from run_keys or from a +key's function) then waits for the frame drawn after it,
# as wait_frame does; a key whose frame never came is kept in frame_missed, which ends the run as a
# failure. A key let go (keyup) is not waited for: only a key pressed makes the launcher draw. A key
# pressed with frame_nowait set is not waited for either (the launcher is stopped or held up until
# later), but its frame is still owed: before the next key it waits for, the wrapper first waits
# for every frame owed (frame_settle), so that frame cannot stand in for the next key's own.
xdotool() {
    local drawn="" status owed
    if [ -n "${frame_pid:-}" ] && [[ ${1:-} =~ ^key(down)?$ ]]; then
        if [ -n "${frame_nowait:-}" ]; then
            frame_owed=$(frames_drawn) frame_owed_by="'xdotool $*', pressed with no wait,"
        elif frame_settle "$frame_pid"; then
            drawn=$(frames_drawn)
        else
            owed="${frame_owed_by:-a key already handled} before 'xdotool $*'"
            frame_missed=${frame_missed:-$owed}
            return 1
        fi
    fi
    if [ $# = 2 ] && [[ $1 =~ ^key(down|up)?$ ]] && [[ $2 =~ ^F[0-9]+$ ]]; then
        python3 "$HERE/key.py" "$1" "$2"
    else
        command xdotool "$@"
    fi
    status=$?
    if [ -n "$drawn" ] && ! wait_frame "$drawn" "$frame_pid"; then
        frame_missed=${frame_missed:-"'xdotool $*'"}
    fi
    return $status
}

# The launcher runs as `tester`: root ignores file permissions, and the settings checks need a
# config it cannot write. setpriv, env and setarch each exec the next, so the launcher keeps the
# PID the shell sees. setarch -R turns address randomization off, because GCC 12's ASan crashes
# at random when the kernel randomizes 32 bits of mmap (WSL2, and GitHub's ubuntu-24.04
# runners); it needs the container started with --security-opt seccomp=unconfined.
exe=/work/build/streamflex
# A launcher built without ThreadSanitizer would read clean in every tsan run, so the mode stops
# instead, as the leak pass does without its ASan runtime
[ "$fault" != tsan ] || ldd "$exe" | grep -q 'libtsan\.so' \
    || { echo "THE LAUNCHER IS NOT BUILT WITH THREADSANITIZER (no libtsan in ldd $exe)"; exit 2; }
TESTER_HOME=/home/tester
LOG=$TESTER_HOME/.local/share/streamflex/streamflex.log

# Pictures for the background checks: three in Pictures, one on its own, and an empty folder.
# Pictures also holds a file that is not a picture and a hidden real picture, which every scan
# must leave out, so its "3 images" proves the rule. ~/upper has only upper-case extensions (its
# .JPG holds a PNG: SDL_image goes by what a file holds, the scans by its name).
python3 "$HERE/make_images.py" "$TESTER_HOME/Pictures"
printf 'not a picture\n' > "$TESTER_HOME/Pictures/notes.txt"
cp "$TESTER_HOME/Pictures/red.png" "$TESTER_HOME/Pictures/.hidden.png"
mkdir -p "$TESTER_HOME/upper"
cp "$TESTER_HOME/Pictures/blue.png" "$TESTER_HOME/upper/BLUE.PNG"
cp "$TESTER_HOME/Pictures/green.png" "$TESTER_HOME/upper/GREEN.JPG"
mkdir -p "$TESTER_HOME/one" "$TESTER_HOME/empty"
cp "$TESTER_HOME/Pictures/red.png" "$TESTER_HOME/one/"
# Slideshow folders that fail: two files that only look like pictures, and one picture beside one
mkdir -p "$TESTER_HOME/broken" "$TESTER_HOME/mixed"
printf 'not a picture\n' > "$TESTER_HOME/broken/a.png"
printf 'not a picture\n' > "$TESTER_HOME/broken/b.png"
cp "$TESTER_HOME/Pictures/red.png" "$TESTER_HOME/mixed/"
printf 'not a picture\n' > "$TESTER_HOME/mixed/broken.png"
# Fallback fonts (72-fallback-fonts.sh): two fontconfig files a run names with FONTCONFIG_FILE, each
# reading one folder of its own and keeping its cache beside it. fcbox's folder holds sf-box.ttf, whose
# glyphs for 中, 游 and 戏 (U+4E2D, U+6E38, U+620F) are filled squares; fcempty's holds nothing.
for fc in fcbox fcempty; do
    mkdir -p "$TESTER_HOME/$fc/fonts" "$TESTER_HOME/$fc/cache"
    printf '<?xml version="1.0"?>\n<!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">\n<fontconfig>\n  <dir>%s</dir>\n  <cachedir>%s</cachedir>\n</fontconfig>\n' \
        "$TESTER_HOME/$fc/fonts" "$TESTER_HOME/$fc/cache" > "$TESTER_HOME/$fc/fonts.conf"
done
python3 "$HERE/make_fonts.py" box "$TESTER_HOME/fcbox/fonts/sf-box.ttf" "SF Box" "$(printf '\xe4\xb8\xad\xe6\xb8\xb8\xe6\x88\x8f')"
chown -R tester:tester "$TESTER_HOME"

# Mesa's software driver, found from Mesa's GL library for X, libGLX_mesa: before Mesa 24.2 it is
# dri/swrast_dri.so beside that library, which loads it at run time; from 24.2 every driver is
# in libgallium, which the library links (swrast_dri.so is then a stub). softpipe has no JIT, and
# llvmpipe's JIT made ASan runs crash at random, so softpipe is used when the driver has it. A
# Mesa built without it (Fedora's) gets llvmpipe, the only software driver it has.
mesa_glx=$(ldconfig -p | awk '$1 == "libGLX_mesa.so.0" { print $NF; exit }')
mesa_driver=$(ldd "$mesa_glx" 2> /dev/null | awk '$1 ~ /^libgallium/ { print $3; exit }')
[ -n "$mesa_driver" ] || mesa_driver=$(dirname "$mesa_glx")/dri/swrast_dri.so
mesa_driver=$(readlink -f "$mesa_driver")
[ -n "$mesa_glx" ] && [ -f "$mesa_driver" ] || { echo "NO MESA DRIVER FOUND (libGLX_mesa: '$mesa_glx')"; exit 2; }
gallium=llvmpipe
grep -qa softpipe "$mesa_driver" && gallium=softpipe
echo "Mesa: $gallium, from $mesa_driver"

# Mesa's Vulkan driver, lavapipe, which the launcher's Vulkan-first renderer list uses: found from its
# ICD file, which names the library. VK_DRIVER_FILES keeps the Vulkan loader to it alone, so no other
# ICD in the image is tried first. lavapipe always uses LLVM's JIT (llvmpipe's; softpipe has no Vulkan).
# Debian names the file lvp_icd.json, Fedora lvp_icd.<arch>.json
lvp_icd=$(ls /usr/share/vulkan/icd.d/lvp_icd.json "/usr/share/vulkan/icd.d/lvp_icd.$(uname -m).json" 2> /dev/null | head -1)
lvp_driver=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["ICD"]["library_path"])' "$lvp_icd" 2> /dev/null)
[ -f "$lvp_driver" ] || lvp_driver=$(ldconfig -p | awk -v name="$(basename "${lvp_driver:-none}")" '$1 == name { print $NF; exit }')
vulkan_loader=$(ldconfig -p | awk '$1 == "libvulkan.so.1" { print $NF; exit }')
[ -n "$lvp_icd" ] && [ -f "$lvp_driver" ] && [ -f "$vulkan_loader" ] \
    || { echo "NO LAVAPIPE FOUND (ICD: '$lvp_icd', driver: '$lvp_driver', loader: '$vulkan_loader')"; exit 2; }
echo "Vulkan: lavapipe, from $lvp_driver"
# Exported, never set in TESTER's env below: env would set it again for every run, over a check's own
# VK_DRIVER_FILES=... prefix (the OpenGL fallback runs hide Vulkan that way); setpriv, env and setarch
# pass an exported variable through
export VK_DRIVER_FILES="$lvp_icd"

# The leak pass preloads Mesa's driver into the launcher. The Vulkan loader and lavapipe are
# preloaded for the same reason: SDL unloads the loader when the renderer goes, and the loader
# unloads lavapipe. Unpreloaded, libGL unloads it at exit, before LeakSanitizer looks, so the few
# blocks the driver still holds (from context creation and its first flush) lose their only
# pointers and read as leaks, with stacks in an unknown module. A libgallium driver, which
# libGLX_mesa links, was clean without the preload (Fedora 44); it is preloaded all the same, so
# both kinds of Mesa take one path. libX11 is preloaded for the same reason again: an SDL that
# loads it at run time (Fedora's) unloads it at SDL_Quit, and the blocks its input method and
# resource database keep from SDL_Init read as leaks; with OpenGL, libGL linked it and kept it, and
# Vulkan does not. ASan must come first in the preload list. Only the launcher gets the preload
# (the env after setarch): an ASan runtime in setarch starts before randomization is off, and
# crashes. Whole stacks (fast_unwind_on_malloc=0) reach our code through libraries built without
# frame pointers; that is slower, so only this pass does it. It keeps setarch -R: the ASan build
# crashes at random without it whether or not leaks are looked for.
asan_options=detect_leaks=0
preload=()
if [ "$fault" = leaks ]; then
    asan_options=detect_leaks=1:fast_unwind_on_malloc=0
    # The runtime the launcher links: gcc's libasan.so can be a linker script, which ld.so
    # cannot preload
    libasan=$(ldd "$exe" | awk '$1 ~ /^libasan\.so/ { print $3; exit }')
    [ -f "$libasan" ] || { echo "NO ASAN RUNTIME TO PRELOAD"; exit 2; }
    # SDL3 dlopens libX11 and SDL_Quit dlcloses it (under SDL2, libGL kept it mapped): preloaded
    # when the image has it
    libx11=$(ldconfig -p | awk '$1 == "libX11.so.6" { print $NF; exit }')
    [ -f "$libx11" ] || libx11=
    preload=(env "LD_PRELOAD=$libasan $mesa_driver $vulkan_loader $lvp_driver${libx11:+ $libx11}")
    # The image names the suppressions its own libraries need, if any (LEAK_SUPPRESSIONS, a file
    # beside this one): each names one function in a library's code, and says why. Debian's image
    # names lsan-debian.supp, Fedora's lsan-fedora.supp.
    if [ -n "${LEAK_SUPPRESSIONS:-}" ]; then
        [ -f "$HERE/$LEAK_SUPPRESSIONS" ] || { echo "NO SUPPRESSIONS FILE $HERE/$LEAK_SUPPRESSIONS"; exit 2; }
        preload+=("LSAN_OPTIONS=suppressions=$HERE/$LEAK_SUPPRESSIONS")
        echo "Leak suppressions: $LEAK_SUPPRESSIONS ($(grep -c '^leak:' "$HERE/$LEAK_SUPPRESSIONS") entries)"
    fi
fi
# The tsan mode reports every race and goes on (halt_on_error=0), so one run shows them all, with the
# second stack of a lock-order report too; only what tsan.supp names is suppressed. It keeps setarch -R:
# ThreadSanitizer's fixed memory layout fails under a kernel that randomizes 32 bits of mmap, as ASan
# does, and nothing is preloaded.
sanitizer_options=ASAN_OPTIONS=$asan_options
[ "$fault" != tsan ] || sanitizer_options=TSAN_OPTIONS=halt_on_error=0:second_deadlock_stack=1:suppressions=$HERE/tsan.supp
TESTER=(setpriv --reuid=tester --regid=tester --init-groups --
        env HOME=$TESTER_HOME DISPLAY=:99 "$sanitizer_options" UBSAN_OPTIONS=print_stacktrace=1
            "GALLIUM_DRIVER=$gallium" setarch "$(uname -m)" -R "${preload[@]}")

# A function to give the launcher its config: the fixture NAME.ini, the file CFG names, or
# none at all with CFG=none (the launcher then searches for one)
config_args() {
    local cfg=${CFG:-$FX/$1.ini}
    [ "$cfg" = none ] || printf '%s\n' -c "$cfg"
}

# A function to give the test user a copy of a fixture it can write; prints its path
writable_config() {
    mkdir -p "$TESTER_HOME/cfg"
    rm -f "$TESTER_HOME/cfg/$1.ini" "$TESTER_HOME/cfg/$1.ini.bak" "$TESTER_HOME/cfg/$1.ini.tmp" "$TESTER_HOME/cfg/$1.ini.bak.tmp"
    cp "$FX/$1.ini" "$TESTER_HOME/cfg/$1.ini"
    chown -R tester:tester "$TESTER_HOME/cfg"
    chmod 644 "$TESTER_HOME/cfg/$1.ini"
    echo "$TESTER_HOME/cfg/$1.ini"
}

# A function to tell whether the process PID is still running (an exited child stays a zombie
# until it is waited for, and kill -0 still finds a zombie). The state comes after the process's
# name in brackets, which may hold spaces, so it is read after the last ") ".
running() {
    local stat
    read -r stat 2> /dev/null < "/proc/$1/stat" || return 1
    stat=${stat##*") "}
    [ "${stat%% *}" != Z ]
}

# A function to wait up to SECONDS (whole seconds, at least that many) for the process PID to exit;
# fails when it is still running then
exited_within() {
    local pid=$1 end=$((SECONDS + $2 + 1))
    while running "$pid"; do
        [ "$SECONDS" -lt "$end" ] || return 1
        sleep 0.05
    done
}

# A function to end the launcher PID's run, NAME, and return its exit code: TERM (SDL turns it into a
# quit event), then KILL for a launcher that has not exited guard_s later (STOP_LIMIT, which only
# the harness's own checks shorten), stuck in a loop that never reads TERM (exit 137). Every run
# ends through here, so every run has the same escalation. A launcher whose log already says
# "Quitting program" (a key, a TERM of the check's own, a fatal error) is given as long to exit by
# itself first: SDL_Quit() in its cleanup puts back TERM's default action, so a TERM between it and
# the exit (about 20 ms, longer for the leak pass's leak check) ends it with exit 143. A slow exit is
# waited for, never cut short: a TERM or KILL it did not need would fail its check. Each step the
# guard forces says HUNG on the console.
stop_run() {
    local pid=$1 name=$2 limit=${STOP_LIMIT:-$guard_s}
    if grep -q '^Quitting program' "$LOG" 2> /dev/null && ! exited_within "$pid" "$limit"; then
        echo "HUNG: the run $name (PID $pid) logged 'Quitting program' and had not exited $limit s later; sending it TERM" >&2
    fi
    if running "$pid"; then
        kill -TERM "$pid" 2> /dev/null
        if ! exited_within "$pid" "$limit"; then
            echo "HUNG: the run $name (PID $pid) had not exited $limit s after TERM; killing it (exit 137)" >&2
            kill -KILL "$pid" 2> /dev/null
        fi
    fi
    # A killed run's "Killed" notice goes nowhere: its exit code, 137, says so
    wait "$pid" 2> /dev/null
}

# The leak pass's one retry. LeakSanitizer sometimes cannot attach its tracer as a run exits: the
# run's stderr then says "ptrace appears to be blocked" and "Child exited with signal N", and lists
# no leak, because no leak check ran at all (CONTRIBUTING.md). A busy host brings it on. Such a run
# is run once more, from the state it started in; nothing else is ever retried. Where the state is
# kept (retry_save), and the folder whose top-level files it keeps:
retry_dir=/var/tmp/sf-retry retry_tmp=/tmp

# A function to tell whether the run NAME met that and nothing else: its stderr has the tracer's two
# lines and no sanitizer's report (so no leak was listed, and none could be), and the harness found
# the run whole (NAME.code is the exit code alone: no line missing, no frame missed, no hang)
tracer_flake() {
    local err=$out/$1.err
    grep -q 'WARNING: ptrace appears to be blocked' "$err" 2> /dev/null \
        && grep -q 'Child exited with signal' "$err" \
        && ! grep -qE 'ERROR: LeakSanitizer|AddressSanitizer|runtime error' "$err" \
        && [[ $(cat "$out/$1.code" 2> /dev/null) =~ ^[0-9]+$ ]]
}

# A function to keep, before the run NAME, what a run or its +keys can change: the test user's home
# (configs, fonts and folders), the files at the top of retry_tmp (the pads', the loader's) and
# NAME's own files in the output folder (a .display written before it, say). Fails when it could
# not keep them.
retry_save() {
    local name=$1
    rm -rf "$retry_dir"; mkdir -p "$retry_dir/out" || return 1
    tar -C "$TESTER_HOME" -cf "$retry_dir/home.tar" . || return 1
    find "$TESTER_HOME" -mindepth 1 -type d -printf '%P\n' > "$retry_dir/home.dirs" || return 1
    find "$retry_tmp" -mindepth 1 -maxdepth 1 ! -name '.*' ! -type d -printf '%P\0' \
        | tar -C "$retry_tmp" --null -T - -cf "$retry_dir/tmp.tar" || return 1
    cp -a "$out/$name".* "$retry_dir/out/" 2> /dev/null
    return 0
}

# A function to put back what retry_save kept, once the run NAME's first try is over. That try's
# files go to flake/NAME/, and its stderr also to NAME.flake.err, where list_leaks still finds any
# leak it lists. The home's folders are kept, not made anew, so a run started from inside one finds
# the same folder.
retry_restore() {
    local name=$1 dir
    rm -rf "$out/flake/$name"; mkdir -p "$out/flake/$name"
    mv "$out/$name".* "$out/flake/$name/"
    cp "$out/flake/$name/$name.err" "$out/$name.flake.err"
    cp -a "$retry_dir/out/." "$out/"
    find "$TESTER_HOME" -mindepth 1 ! -type d -delete
    find "$TESTER_HOME" -mindepth 1 -depth -type d -printf '%P\n' | while read -r dir; do
        grep -qxF -- "$dir" "$retry_dir/home.dirs" || rmdir -- "$TESTER_HOME/$dir"
    done
    tar -C "$TESTER_HOME" -xpf "$retry_dir/home.tar"
    find "$retry_tmp" -mindepth 1 -maxdepth 1 ! -name '.*' ! -type d -delete
    tar -C "$retry_tmp" -xpf "$retry_dir/tmp.tar"
}

# A function to run the launcher run NAME (the command after it, which writes NAME's files) and, in
# the leak pass, once more when tracer_flake says its leak check never ran. Each says so on the
# console. A retry that meets the flake again says so in NAME.code too, so its check fails, and
# list_leaks lists it. A run whose state could not be kept is not retried: its flake stands.
with_tracer_retry() {
    local name=$1 saved=yes; shift
    [ "$fault" = leaks ] || { "$@"; return 0; }
    retry_save "$name" || saved=
    "$@"
    tracer_flake "$name" || return 0
    [ -n "$saved" ] || { echo "LSan tracer flake in $name: not retried, as its state could not be kept"; return 0; }
    echo "LSan tracer flake in $name: retried"
    retry_restore "$name"
    "$@"
    tracer_flake "$name" || return 0
    echo "$(cat "$out/$name.code"), and LeakSanitizer's tracer could not attach on its first try or its retry" > "$out/$name.code"
    echo "LSan tracer flake in $name again on its retry: it fails (CONTRIBUTING.md)"
}

# A function to run a config whose StartupCmd quits by itself (run_quick_once), retried as above
run_quick() { with_tracer_retry "$1" run_quick_once "$@"; }

# A function to run a config whose StartupCmd quits by itself. One still running after guard_s
# (QUICK_LIMIT, which only the harness's own checks shorten, to prove this path) has hung: it is
# ended by stop_run, and "HUNG: did not quit by itself" goes into NAME.code beside the exit code, so
# its check fails even when TERM made it exit 0. A healthy quick run quits within a few seconds.
run_quick_once() {
    local name=$1 limit=${QUICK_LIMIT:-$guard_s} pid code hung=""
    local args; mapfile -t args < <(config_args "$name")
    rm -f "$LOG"
    "${TESTER[@]}" "$exe" "${args[@]}" -d > "$out/$name.out" 2> "$out/$name.err" &
    pid=$!
    exited_within "$pid" "$limit" || hung=yes
    stop_run "$pid" "$name"; code=$?
    [ -z "$hung" ] || code="$code, and HUNG: did not quit by itself within $limit s"
    echo "$code" > "$out/$name.code"
    cp "$LOG" "$out/$name.log" 2> /dev/null || : > "$out/$name.log"
}

# A function to wait for a line in the launcher's log, up to guard_s. It fails when the line never
# comes, or when the launcher (PID) exits without writing it. A wait that reached guard_s with the
# launcher still running has hung: it says HUNG on the console, naming the line, and sets
# line_hung (empty otherwise) for run_keys to say so in NAME.code.
wait_line() {
    local line=$1 pid=$2 end=$((SECONDS + guard_s + 1))
    line_hung=""
    while [ "$SECONDS" -lt "$end" ]; do
        grep -qF -- "$line" "$LOG" 2> /dev/null && return 0
        running "$pid" || break
        sleep 0.2
    done
    grep -qF -- "$line" "$LOG" 2> /dev/null && return 0
    if running "$pid"; then
        line_hung=yes
        echo "HUNG: waited $guard_s s for the log line '$line'; the launcher (PID $pid) is still running" >&2
    fi
    return 1
}

# A function to count the launcher log's lines holding LINE, or with -x first, the lines that are
# exactly LINE
log_count() {
    local how=-cF n
    [ "$1" != -x ] || { how=-cxF; shift; }
    n=$(grep "$how" -- "$1" "$LOG" 2> /dev/null)
    echo "${n:-0}"
}

# A function to tell whether the log holds at least N lines holding LINE ([-x] LINE N, as log_count)
log_has() {
    local x=()
    [ "$1" != -x ] || { x=(-x); shift; }
    [ "$(log_count "${x[@]}" "$1")" -ge "$2" ]
}

# A function to wait, as wait_line does, until the launcher's log holds at least N lines holding LINE,
# or with -x first, exactly LINE ([-x] LINE N PID); a count taken before an event, plus one, waits for
# its next line. It fails when they never come, or when the launcher (PID) exits first. The launcher's
# PID runs on through a restart, whose program takes its place.
wait_count() {
    local x=() how=holding
    [ "$1" != -x ] || { x=(-x) how=reading; shift; }
    wait_for "$2 log lines $how '$1'" "$3" log_has "${x[@]}" "$1" "$2"
}

# The lines that end a wait for a key's frame: the one the harness build logs once the first frame
# after a key is on screen, and those of a quit and of a restart, after which this program draws no
# frame for the key (a restart's fresh copy takes the PID, and never saw the key)
frame_lines='^(Test hook: a frame was drawn after a key|Quitting program|Restarting StreamFlex to apply )'

# A function to count the lines in the launcher's log that end a wait for a key's frame
frames_drawn() {
    local n
    n=$(grep -cE -- "$frame_lines" "$LOG" 2> /dev/null)
    echo "${n:-0}"
}

# A function to wait at least guard_s for the frame drawn after a key: for the count frames_drawn
# gives to pass BEFORE, the count when the key was sent. A launcher (PID) that has exited ends the
# wait too, as no frame comes after a key that ended it. Fails when nothing came, which run_keys
# reports as HUNG. CI has shown a launcher draw nothing for at least 13 s, how much longer is
# unknown, so the bound is ten times that, and it costs nothing unless the frame never comes.
# SECONDS counts whole seconds, hence the 1 more.
wait_frame() {
    local before=$1 pid=$2 end=$((SECONDS + guard_s + 1))
    while [ "$SECONDS" -lt "$end" ]; do
        [ "$(frames_drawn)" -gt "$before" ] && return 0
        running "$pid" || return 0
        sleep 0.05
    done
    [ "$(frames_drawn)" -gt "$before" ]
}

# A function to tell whether no key is owed its frame: the count frames_drawn gives has passed
# frame_owed (taken as a key was pressed with no wait), and no key the launcher handled ("Key ...
# detected") comes after the log's last frame line, as one from a batch or a held key's repeats
# can while its frame is still being drawn
frames_settled() {
    [ -z "${frame_owed:-}" ] || [ "$(frames_drawn)" -gt "$frame_owed" ] || return 1
    [ -f "$LOG" ] || return 0
    awk -v frame="$frame_lines" '/^Key .* detected$/ { key = NR } $0 ~ frame { drawn = NR } END { exit !(key <= drawn) }' "$LOG"
}

# A function to wait as wait_frame does (at least guard_s, or until the launcher PID has exited)
# until no key is owed its frame (frames_settled), then forget frame_owed; fails when one still is
frame_settle() {
    local pid=$1 end=$((SECONDS + guard_s + 1))
    while ! frames_settled; do
        running "$pid" || break
        [ "$SECONDS" -lt "$end" ] || return 1
        sleep 0.05
    done
    frame_owed="" frame_owed_by=""
}

# A function to run a config that keeps running, and drive it. It starts the launcher, waits for
# a line in its log (WAIT_FOR, by default the first "Loading menu"), sends the keys, waits for the
# line UNTIL when that is set, then ends it with stop_run (TERM, then KILL if it hangs). After each
# key it waits for the frame the launcher draws after it (xdotool and wait_frame), then a second
# more: a slow launcher would otherwise handle several keys with no frame between them, and a line
# that only a drawn frame logs would never come. A key written !KEY is pressed with no wait for its
# frame, for a key whose frame can come only once a later +key has let the launcher go; the next
# key waited for waits for that frame first. A key written +name calls the function `name` with
# the run's name and PID instead: that is how a check does something at a moment the log chooses.
# Every wait is bounded; a line that never came, or a key whose frame never did (the run then sends
# no more keys), is written into NAME.code beside the exit code, so the check's exit code test
# fails. run_after_line and run_slideshow use this too. The leak pass retries a run as
# with_tracer_retry says, its +keys and all, so a +key must do the same when called again from the
# same state.
run_keys() { with_tracer_retry "$1" run_keys_once "$@"; }
run_keys_once() {
    local name=$1; shift
    local args; mapfile -t args < <(config_args "$name")
    local start=${WAIT_FOR:-Loading menu} missing="" missing_hung="" pid code k frame_pid="" frame_missed="" frame_owed="" frame_owed_by=""
    rm -f "$LOG" "$out/$name.seen" "$out/$name.pixels"
    "${TESTER[@]}" "$exe" "${args[@]}" -d > "$out/$name.out" 2> "$out/$name.err" &
    pid=$!
    if wait_line "$start" "$pid"; then
        frame_pid=$pid
        for k in "$@"; do
            case $k in
                +*) "${k#+}" "$name" "$pid" ;;
                \!*) frame_nowait=yes xdotool key "${k#!}"; sleep 1 ;;
                *) xdotool key "$k"; [ -n "$frame_missed" ] || sleep 1 ;;
            esac
            [ -z "$frame_missed" ] || break
        done
        frame_pid=
        [ -n "$frame_missed" ] || [ -z "${UNTIL:-}" ] || wait_line "$UNTIL" "$pid" || missing=$UNTIL missing_hung=$line_hung
    else
        missing=$start missing_hung=$line_hung
    fi
    stop_run "$pid" "$name"; code=$?
    # A line the launcher exited without logging is a plain failure; one it never logged while it
    # ran on for guard_s is a hang
    if [ -n "$missing_hung" ]; then
        code="$code, and HUNG: never logged '$missing' within $guard_s s"
    elif [ -n "$missing" ]; then
        code="$code, and never logged '$missing'"
    fi
    [ -z "$frame_missed" ] || code="$code, and HUNG: drew no frame within $guard_s s of $frame_missed"
    echo "$code" > "$out/$name.code"
    cp "$LOG" "$out/$name.log" 2> /dev/null || : > "$out/$name.log"
}

# A function to run run_keys on a second X display of SIZE (WxH), for a check of how settings fit a
# screen the main display is not: SIZE, then the run's NAME and its keys as run_keys takes them
run_keys_at() {
    local size=$1 xvfb word at=()
    shift
    echo "$size" > "$out/$1.display"   # 95-every-run.sh reads the size of the display this run used
    Xvfb :97 -screen 0 "${size}x24" -ac > /dev/null 2>&1 &
    xvfb=$!
    wait_for "Xvfb :97 ($size) to take connections" "$xvfb" display_up :97
    for word in "${TESTER[@]}"; do
        case $word in
            DISPLAY=:99) at+=(DISPLAY=:97) ;;
            *) at+=("$word") ;;
        esac
    done
    ( export DISPLAY=:97; TESTER=("${at[@]}"); run_keys "$@" )
    kill "$xvfb" 2> /dev/null; wait "$xvfb" 2> /dev/null
}

# A function to run a config until its log shows LINE, then send the keys as run_keys does
run_after_line() {
    local name=$1 line=$2; shift 2
    WAIT_FOR=$line run_keys "$name" "$@"
}

# A function to run a slideshow fixture: once its first picture is up, run the rest of the
# arguments as a command (which may take the pictures away), then wait for the loader's verdict,
# the log line UNTIL (the fixtures change every 5 s, the shortest allowed), and quit
run_slideshow() {
    local name=$1 until=$2; shift 2
    slideshow_command=("$@")
    WAIT_FOR='Background set up: Slideshow' UNTIL=$until run_keys "$name" +run_slideshow_command
}
run_slideshow_command() { "${slideshow_command[@]}"; }

# A function to tell whether the sanitizers reported nothing for the run NAME
sanitizer_clean() { ! grep -qE 'AddressSanitizer|runtime error|LeakSanitizer|ThreadSanitizer' "$out/$1.err"; }

# A function to tell whether the run NAME exited as expected (0 unless CODE is given) with its
# sanitizers quiet. A launcher that had to be killed exits 137, so it fails here on its own.
ran_clean() { [ "$(cat "$out/$1.code")" = "${2:-0}" ] && sanitizer_clean "$1"; }

# A function to tell whether a log has the line START, a line END after it, and a line holding
# NEEDLE between the two (all fixed strings). A range whose END never comes does not count, so
# a launcher that stopped logging halfway cannot pass by running to the end of the file. The
# strings reach awk through its environment: awk -v would read a backslash in them as an escape.
in_range() {
    s=$2 e=$3 n=$4 awk '
        !open && index($0, ENVIRON["s"]) { open = 1; next }
        open && index($0, ENVIRON["n"]) { found = 1 }
        open && index($0, ENVIRON["e"]) { closed = 1; exit }
        END { exit !(closed && found) }
    ' "$1"
}

# A function to tell whether a log has a line holding FIRST before its first line holding
# SECOND (fixed strings, passed to awk as in_range passes them)
precedes() {
    a=$2 b=$3 awk '
        index($0, ENVIRON["b"]) { ok = seen; done = 1; exit }
        index($0, ENVIRON["a"]) { seen = 1 }
        END { exit !(done && ok) }
    ' "$1"
}

# A function to count the lines that differ between two files (a changed line counts twice)
changed_lines() { diff "$1" "$2" | grep -c '^[<>]'; }

# A function to map a point of the launcher's scene (the full 1920 x 1080 screen it would draw)
# to the screen, inside the settings preview, whose place the live log gives. It fails when the
# log has not said where the preview is.
preview_point() {
    local rect px py pw ph
    rect=$(grep -o 'Settings: the preview is at [0-9]*,[0-9]*, [0-9]* x [0-9]*' "$LOG" | tail -1)
    read -r px py pw ph <<< "$(sed 's/.* at \([0-9]*\),\([0-9]*\), \([0-9]*\) x \([0-9]*\)/\1 \2 \3 \4/' <<< "$rect")"
    [ -n "${ph:-}" ] || return 1
    echo "$((px + $1 * pw / 1920)),$((py + $2 * ph / 1080))"
}

# A function to wait (up to guard_s) for the screen to show the colors asked for, each x,y=r,g,b:
# it takes a screenshot, reads the points and tries again until they match. Every reading, and
# any error taking the screenshot, is kept in NAME.pixels under TAG, and the last screenshot in
# NAME-TAG.xwd when they never match.
screen_shows() {
    local name=$1 tag=$2; shift 2
    wait_for "the screen to show $* ($name, $tag)" '' screen_reads "$name" "$tag" "$@" && return 0
    cp /tmp/screen.xwd "$out/$name-$tag.xwd" 2> /dev/null
    return 1
}
# One screenshot and reading for screen_shows (NAME TAG POINTS...), kept in NAME.pixels
screen_reads() {
    local name=$1 tag=$2; shift 2
    { echo "$tag:"; xwd -root -silent -out /tmp/screen.xwd && python3 "$HERE/pixels.py" /tmp/screen.xwd "$@"; } \
        >> "$out/$name.pixels" 2>&1
}

# A function for a +key (see run_keys), called with the run's NAME and PID: wait for the log line
# LINE, then for the settings preview to show each color asked for, written sx,sy=r,g,b with the
# point in the launcher's scene (or @x,y=r,g,b, a point of the screen). Writes "TAG yes" or
# "TAG no" to NAME.seen for the check to read. A preview whose place was never logged is "no",
# and so is a probe with no points, which any screen would pass.
look() {
    local name=$1 pid=$2 tag=$3 line=$4; shift 4
    local asked=() p rest point placed=yes seen=no
    if [ $# = 0 ]; then
        echo "$tag: no points to read" >> "$out/$name.pixels"
        echo "$tag no" >> "$out/$name.seen"
        return
    fi
    if wait_line "$line" "$pid"; then
        for p in "$@"; do
            rest=${p#*,}
            case $p in
                @*) asked+=("${p#@}") ;;
                *) point=$(preview_point "${p%%,*}" "${rest%%=*}") || placed=no
                   asked+=("$point=${p#*=}") ;;
            esac
        done
        [ "$placed" = yes ] && screen_shows "$name" "$tag" "${asked[@]}" && seen=yes
        [ "$placed" = yes ] || echo "$tag: the log never said where the preview is" >> "$out/$name.pixels"
    fi
    echo "$tag $seen" >> "$out/$name.seen"
}

# A function to list each run in the output folder whose LeakSanitizer found a leak, its first
# try's stderr (NAME.flake.err) included, and each run whose tracer could not attach, on its first
# try and its retry or on a run that was not retried, so that no leak check ran; it says which. Each
# one counts as a failure, so the list cannot disagree with the verdict, even for a run whose check
# never looked at its sanitizers. nullglob is on only while the .err files are collected.
list_leaks() {
    local err errs restore
    restore=$(shopt -p nullglob); shopt -s nullglob
    errs=("$out"/*.err)
    eval "$restore"
    for err in "${errs[@]}"; do
        if grep -q 'ERROR: LeakSanitizer' "$err"; then
            echo "LEAK  $(basename "$err" .err): $(grep -m1 '^SUMMARY' "$err")"
        elif [[ $err != *.flake.err ]] && grep -q 'WARNING: ptrace appears to be blocked' "$err"; then
            # A run retried kept its first try's stderr beside it (with_tracer_retry)
            if [ -e "${err%.err}.flake.err" ]; then
                echo "LEAK  $(basename "$err" .err): LeakSanitizer's tracer could not attach on its first try or its retry, so no leak check ran"
            else
                echo "LEAK  $(basename "$err" .err): LeakSanitizer's tracer could not attach, and the run was not retried, so no leak check ran"
            fi
        else
            continue
        fi
        failures=$((failures + 1))
    done
}

# A function for the tsan mode: list each run in the output folder whose stderr holds a
# ThreadSanitizer report, by its first SUMMARY line, as a RACE line that counts as a failure, so a
# race in a run whose check never looked at its sanitizers still fails the run
list_races() {
    local err errs restore
    restore=$(shopt -p nullglob); shopt -s nullglob
    errs=("$out"/*.err)
    eval "$restore"
    for err in "${errs[@]}"; do
        grep -q 'ThreadSanitizer' "$err" || continue
        echo "RACE  $(basename "$err" .err): $(grep -m1 '^SUMMARY: ThreadSanitizer' "$err" || grep -m1 'ThreadSanitizer' "$err")"
        failures=$((failures + 1))
    done
}

if [ "$fault" = scrollfail ]; then
    run_quick f11-scroll
    ok=1
    ran_clean f11-scroll \
        && grep -q 'Could not render scroll indicator, so the scroll indicators were not started' "$out/f11-scroll.log" \
        && ! grep -q 'Scroll indicators started' "$out/f11-scroll.log" && ok=0
    result "item 11: a failed scroll arrow leaves the arrows not started, and exits cleanly (exit $(cat "$out/f11-scroll.code"))" $ok
    grep -m3 -E 'AddressSanitizer|double-free|runtime error' "$out/f11-scroll.err" | sed 's/^/      /'
else
    # A check file that does not parse would stop part-way through when sourced, and the checks
    # after the error would be missing without a word, so each is parsed first. The checks run
    # from the list select_checks made, which a shard's plan printed and merge.py holds it to.
    for check in "${checks[@]}"; do
        # A shard runs its own check files and those every shard runs, and skips the others
        shard_file=${check##*/}
        [ -z "$shard_k" ] || [ "${shard_of[$shard_file]:-}" = every ] \
            || [ "${shard_of[$shard_file]:-}" = "$shard_k" ] || continue
        shard_begin "$shard_file"
        if bash -n "$check" 2> "$out/parse.err"; then
            . "$check"
        else
            result "$(basename "$check") parses" 1
            sed 's/^/      /' "$out/parse.err"
        fi
        shard_end "$shard_file"
    done
    if [ "$fault" = leaks ]; then
        # Each LEAK line is one of this section's results, as each is one failure
        shard_begin '(leaks)'
        shard_leaks=$failures
        list_leaks
        results=$((results + failures - shard_leaks))
        shard_end '(leaks)'
    fi
    [ "$fault" != tsan ] || list_races
fi
# The total counts a leaking run twice on purpose: once as its check's FAIL and once as its LEAK
# line (22 leaking runs read "44 failed"). The LEAK count is what makes a leak in a run whose
# check never looked at its sanitizers fail the pass; do not bring the total down to the FAILs.
echo "$failures failed"
[ -z "$shard_k" ] || echo "SHARD DONE $shard_k of $shard_n: $failures failed"
[ "$failures" = 0 ]
