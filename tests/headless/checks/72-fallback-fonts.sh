# Fallback fonts (spec section 4): a character the title font lacks draws from a fallback font, found by
# fontconfig, with the bundled DejaVu Sans last. FONTCONFIG_FILE names one of run.sh's fixture files, so
# the candidates are known: fcbox's one font, sf-box.ttf, draws 中 as a filled square, and fcempty has
# none. The real-font run reads the image's own fonts instead.

# A function for a +key (run_keys), with the run's NAME and PID: once the menu is drawn, count the
# title color's exact pixels inside the box they span (Color=#FF00FF, which nothing else on the screen
# has) into NAME.box, trying (up to run.sh's guard_s) to see a filled glyph
f72_shot() {
    local name=$1 pid=$2
    command xdotool search --name '^StreamFlex$' windowmove %@ 0 0 windowsize %@ 1920 1080 > /dev/null 2>&1
    wait_line 'Begin program loop' "$pid" || return 0
    wait_for "a filled glyph on screen ($name)" "$pid" f72_read "$name"
}
# The same for a run whose glyph must stay hollow: once the title's box is on screen at all (up to
# guard_s), it is read for 10 s more, in which a filled glyph would show (the window f72_shot's old
# bound gave it). The 10 s ends the run's reading, not a wait: a hollow box at its end is the pass.
f72_shot_hollow() {
    local name=$1 pid=$2 i
    command xdotool search --name '^StreamFlex$' windowmove %@ 0 0 windowsize %@ 1920 1080 > /dev/null 2>&1
    wait_line 'Begin program loop' "$pid" || return 0
    wait_for "the title's box on screen ($name)" "$pid" f72_read_any "$name" || return 0
    for i in $(seq 25); do f72_read "$name" && return 0; done
}
f72_read_any() { f72_read "$1"; grep -q '^box ' "$out/$1.box"; }
# One screenshot for f72_shot (NAME), 0.4 s after the last, read into NAME.box; succeeds when the
# glyph is filled
f72_read() {
    sleep 0.4
    { xwd -root -silent -out /tmp/f72.xwd && python3 "$HERE/pixels.py" /tmp/f72.xwd count 255,0,255 inside 255,0,255; } \
        > "$out/$1.box" 2>&1
    f72_filled "$1"
}

# A function to tell whether NAME.box shows a filled glyph: at least 100 pixels, filling 90 % of their
# box. Open Sans's own box for a character it lacks is an outline 1.8 px thick at 36 pt, which leaves
# most of its box empty.
f72_filled() {
    local x0 y0 x1 y1 n
    read -r x0 y0 x1 y1 n < <(sed -n 's/^box \([0-9]*\),\([0-9]*\) to \([0-9]*\),\([0-9]*\): \([0-9]*\) pixels.*/\1 \2 \3 \4 \5/p' "$out/$1.box" 2> /dev/null)
    [ -n "${n:-}" ] && [ "$n" -ge 100 ] && [ $((n * 10)) -ge $(( (x1 - x0 + 1) * (y1 - y0 + 1) * 9 )) ]
}

# sf-box has 中: the title falls back to it, logs that once, draws it filled, and at quit the log says
# what the sets' module let go of
FONTCONFIG_FILE=$TESTER_HOME/fcbox/fonts.conf run_keys f72-box +f72_shot
log=$out/f72-box.log
ok=1
grep -qxF 'Fonts: 1 fallback candidates from fontconfig' "$log" \
    && [ "$(grep -cxF "Fonts: the 36 pt titles fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+4E2D" "$log")" = 1 ] \
    && ! grep -q 'Fonts: no installed font draws' "$log" && f72_filled f72-box \
    && sed -n '/Quitting program/,$p' "$log" | grep -qE '^Fonts: let go of 2 fallback candidates and [0-9]+ probe fonts at quit$' \
    && ran_clean f72-box && ok=0
result "fallback fonts: a title's 中 falls back to the fixture's box font and draws filled (exit $(cat "$out/f72-box.code"))" $ok
grep '^Fonts:' "$log" | sed 's/^/      /'
sed 's/^/      /' "$out/f72-box.box" 2> /dev/null

# No font has 中: the title keeps Open Sans's hollow box, and the log says so once (not a debug line)
FONTCONFIG_FILE=$TESTER_HOME/fcempty/fonts.conf CFG=$FX/f72-box.ini run_keys f72-empty +f72_shot_hollow
log=$out/f72-empty.log
ok=1
grep -qxF 'Fonts: 0 fallback candidates from fontconfig' "$log" \
    && [ "$(grep -cxF 'Fonts: no installed font draws U+4E2D; it shows as a box' "$log")" = 1 ] \
    && ! grep -q ' fall back to ' "$log" && ! f72_filled f72-empty && ran_clean f72-empty && ok=0
result "fallback fonts: a character no font has keeps the hollow box and is logged once (exit $(cat "$out/f72-empty.code"))" $ok
grep '^Fonts:' "$log" | sed 's/^/      /'
sed 's/^/      /' "$out/f72-empty.box" 2> /dev/null

# On the image's own fonts: which color emoji font it has is detected, not named by distribution.
# Debian's is a CBDT bitmap font, skipped as one that cannot be scaled; Fedora's is a COLRv1 font,
# skipped as drawing nothing at SDL_ttf 3.2.2. 😀 then falls back to DejaVu Sans, in monochrome, and 中
# to Noto Sans CJK at its Regular weight: Debian's Regular collection, and Fedora's variable one at its
# Regular named instance, 4. Which of the collection's faces comes first is fontconfig's to say: with no
# CJK language asked for, 2.17 ranks them level, so face 0 (JP) comes first, and 2.18 prefers Noto Sans
# CJK KR, face 1 (its 65-nonlatin.conf, 69- on Fedora). So the face is read from the image's own fc-match,
# in the untrimmed order fontcand.c walks, without the variable font's own pattern.
f72_face() {   # FILE; prints its first face, that face's named instance (0: none) and its style
    setpriv --reuid=tester --regid=tester --init-groups -- env HOME="$TESTER_HOME" \
        fc-match -a -f '%{file}|%{index}|%{variable}|%{style[0]}\n' 'sans-serif:style=Regular' \
        | awk -F'|' -v file="$1" '$1 == file && $3 != "True" && !n++ { print $2 % 65536, int($2 / 65536), $4 }'
}
run_quick f72-real
log=$out/f72-real.log
cbdt=/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf
colr=/usr/share/fonts/google-noto-color-emoji-fonts/Noto-COLRv1.ttf
cjk=/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc
cjkvf=/usr/share/fonts/google-noto-sans-cjk-vf-fonts/NotoSansCJK-VF.ttc
skip='' han='' noto='' regular='' face='' instance='' style=''
if [ -f "$cbdt" ]; then skip="Fonts: skipped $cbdt: a bitmap font cannot be scaled to the text"
elif [ -f "$colr" ]; then skip="Fonts: skipped $colr: it draws nothing for U+1F579"; fi
if [ -f "$cjk" ]; then noto=$cjk regular=0
elif [ -f "$cjkvf" ]; then noto=$cjkvf regular=4; fi
[ -z "$noto" ] || read -r face instance style <<< "$(f72_face "$noto")"
if [ "$style" = Regular ] && [ "$instance" = "$regular" ]; then
    [ "$instance" = 0 ] || face="$face, named instance $instance"
    han="Fonts: the 36 pt titles fall back to $noto (face $face), first for U+4E2D"
fi
emoji=$(grep -m1 -E '^Fonts: the 36 pt titles fall back to [^ ]*/DejaVuSans\.ttf \(face 0\), first for U\+1F600$' "$log")
ok=1
[ -n "$skip" ] && [ -n "$han" ] && [ -n "$emoji" ] && [ "$(grep -cxF "$skip" "$log")" = 1 ] \
    && precedes "$log" "$skip" "$emoji" && grep -qxF "$han" "$log" && ran_clean f72-real && ok=0
result "fallback fonts: on the image's fonts the color emoji font is skipped, 😀 falls back to DejaVu Sans and 中 to Noto Sans CJK (exit $(cat "$out/f72-real.code"))" $ok
echo "      expected: ${skip:-no color emoji font found}; ${han:-no Regular Noto Sans CJK face found}"
grep '^Fonts:' "$log" | sed 's/^/      /'

# Shrink mode over box glyphs: each title keeps one scratch set, opened at its smaller size with its
# fallbacks and resized step by step, so every size measured carries the fallback the drawn one does.
# The third title, 17 boxes, is 1054 px at 78 pt, so its first smaller size is 41 pt, where SDL_ttf
# rounds each box's advance up and it still measures 561 px in its 556 px button: it steps down once,
# to 40 pt (544 px). The other two fit at their first smaller size, 58 and 23 pt (measured in both
# images' SDL_ttf, t116a/light/shrink-probe.c). 90-titles-fit.sh then finds no title wider than its
# button in this run either.
FONTCONFIG_FILE=$TESTER_HOME/fcbox/fonts.conf run_quick f72-shrink
log=$out/f72-shrink.log
smaller=$(grep -E '^Fonts: the [0-9]+ pt titles fall back to .*/sf-box\.ttf \(face 0\), first for U\+' "$log" | grep -vc '^Fonts: the 78 pt ')
ok=1
grep -q "Menu 'Main': 3 x 1 grid, 556 px buttons, 78 pt titles" "$log" \
    && grep -q "Fonts: the 78 pt titles fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+4E2D" "$log" \
    && [ "${smaller:-0}" -ge 1 ] && ! grep -q 'px wide, over its' "$log" && ran_clean f72-shrink && ok=0
result "fallback fonts: Shrink measures CJK titles with their fallback at every size and fits them (exit $(cat "$out/f72-shrink.code"))" $ok
grep -E '^Fonts:|px wide, over its' "$log" | sed 's/^/      /'

# Shrink when every step down fails (the harness build's STREAMFLEX_TEST_FAIL_SHRINK_STEP): the third
# title's step down from 41 pt fails, so its scratch set is closed, its font before its fallback, and the
# title is cut at the menu's size. The set it closed carried the box font: its fallback line, at the size
# the failed step left, is in the log.
FONTCONFIG_FILE=$TESTER_HOME/fcbox/fonts.conf STREAMFLEX_TEST_FAIL_SHRINK_STEP=1 CFG=$FX/f72-shrink.ini run_quick f72-shrinkfail
log=$out/f72-shrinkfail.log
f72_step=$(sed -n 's/^Test hook: the step down to \([0-9]*\) pt fails$/\1/p' "$log" | head -1)
ok=1
[ -n "$f72_step" ] && grep -qxF "Fonts: the $((f72_step + 1)) pt titles fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+4E2D" "$log" \
    && ! grep -q 'px wide, over its' "$log" && ran_clean f72-shrinkfail && ok=0
result "fallback fonts: a failed step down closes the scratch set and still cuts the title to fit (exit $(cat "$out/f72-shrinkfail.code"))" $ok
grep -E '^Fonts:|Test hook|px wide, over its' "$log" | sed 's/^/      /'

# The settings screen: its fonts are sets too. The Menus list's widths are measured when settings
# open, so the CJK menu name gives the 30 pt row font (2.8 % of 1080) its fallback there
FONTCONFIG_FILE=$TESTER_HOME/fcbox/fonts.conf UNTIL='Settings opened over menu' run_keys f72-settings Menu
log=$out/f72-settings.log
ok=1
[ "$(grep -cxF "Fonts: the 30 pt settings rows fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+6E38" "$log")" = 1 ] \
    && ran_clean f72-settings && ok=0
result "fallback fonts: a CJK menu name falls back on the settings screen (exit $(cat "$out/f72-settings.code"))" $ok
grep '^Fonts:' "$log" | sed 's/^/      /'

# Settings opened over the CJK menu itself, closed, and opened again: the caption under the preview
# names the menu in the 21 pt note font (2 % of 1080), so that set falls back too. Each opening opens
# its sets afresh, their fallbacks attached again, and closing closes them: in the leak pass a set
# the first opening left open fails this run.
FONTCONFIG_FILE=$TESTER_HOME/fcbox/fonts.conf CFG=$FX/f72-settings.ini UNTIL="Settings opened over menu '游戏'" \
    run_keys f72-reopen Return Menu Menu Menu
log=$out/f72-reopen.log
ok=1
[ "$(grep -cxF "Settings opened over menu '游戏'" "$log")" = 2 ] \
    && [ "$(grep -cxF "Fonts: the 30 pt settings rows fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+6E38" "$log")" = 2 ] \
    && [ "$(grep -cxF "Fonts: the 21 pt settings notes fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+6E38" "$log")" = 2 ] \
    && in_range "$log" 'Settings closed' "Settings opened over menu '游戏'" 'Fonts: the 30 pt settings rows fall back to ' \
    && ran_clean f72-reopen && ok=0
result "fallback fonts: settings over a CJK menu fall back in the rows and the notes, again when opened again (exit $(cat "$out/f72-reopen.code"))" $ok
grep -E '^Fonts:|^Settings (opened|closed)' "$log" | sed 's/^/      /'

# A save that fails names a CJK folder: its message is the one wrapped paragraph on show (measured to
# fit, then drawn), and nothing else in the note font has a CJK character, so the note font's fallback
# comes from the paragraph alone. The keys go to All menus, step Columns up and back out, saving. The
# folder is as deep as 50-settings.sh's f50-longpath's, so the message is cut in the middle to fit, and
# the cut is logged after the paragraph's first measure and before it is drawn: its fallback must come
# first, from the measure itself, or the height reserved for it was measured on the font's boxes. The
# cut keeps the message's start, 游戏 with it, and the log's line buffer cuts the long failure line.
f72_w=$(printf '%230s' '' | tr ' ' W)
f72_dir=$TESTER_HOME/cfg/游戏/$f72_w/$f72_w/$f72_w/$f72_w
rm -rf "$TESTER_HOME/cfg/游戏"
mkdir -p "$f72_dir"
cp "$FX/f72-settings.ini" "$f72_dir/f72-settings.ini"
chown -R tester:tester "$TESTER_HOME/cfg"
chmod 444 "$f72_dir/f72-settings.ini"
FONTCONFIG_FILE=$TESTER_HOME/fcbox/fonts.conf CFG=$f72_dir/f72-settings.ini \
    run_keys f72-savefail Menu Down Down Return Return Down Right BackSpace BackSpace BackSpace Down Return
log=$out/f72-savefail.log
ok=1
cmp -s "$FX/f72-settings.ini" "$f72_dir/f72-settings.ini" \
    && grep -qF "Couldn't save to $TESTER_HOME/cfg/游戏/WWW" "$log" \
    && [ "$(grep -cxF "Fonts: the 21 pt settings notes fall back to $TESTER_HOME/fcbox/fonts/sf-box.ttf (face 0), first for U+6E38" "$log")" = 1 ] \
    && precedes "$log" 'Fonts: the 21 pt settings notes fall back to ' 'Settings: the note was cut in the middle to fit the column' \
    && grep -q 'Settings: leaving without saving' "$log" && ran_clean f72-savefail && ok=0
result "fallback fonts: a failed save's wrapped message falls back for its CJK folder name (exit $(cat "$out/f72-savefail.code"))" $ok
grep -E "^Fonts:|Couldn't save" "$log" | sed 's/^/      /'
