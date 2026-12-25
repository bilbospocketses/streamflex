#include <limits.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include "mediakeys.h"
#include "inidoc.h"      // INIDOC_MAX_LINE and the placements only; nothing of inidoc.c is linked

// Each desktop's keys, next track first and previous track second: kglobalaccel's actions in Plasma's
// "mediacontrol" component, and the keys of GNOME's org.gnome.settings-daemon.plugins.media-keys, whose
// static keys hold the plain media keys apart from the user's own
static const char *const PLASMA_KEYS[] = { "nextmedia", "previousmedia" };
static const char *const PLASMA_CONFIG_KEYS[] = { "PlasmaNext", "PlasmaPrevious" };
static const char *const GNOME_KEYS[] = { "next", "previous", "next-static", "previous-static" };
static const char *const GNOME_CONFIG_KEYS[] = { "GnomeNext", "GnomePrevious", "GnomeNextStatic", "GnomePreviousStatic" };

#define PLASMA_KEY_COUNT 2
#define GNOME_KEY_COUNT 4

// A function to tell whether a byte is whitespace as config.ini reads it
static bool is_space(char c)
{
    return c == ' ' || c == '\t' || c == '\n' || c == '\v' || c == '\f' || c == '\r';
}

// A function to give a desktop's key count
int mediakeys_key_count(MediaKeysDesktop desktop)
{
    switch (desktop) {
    case MEDIAKEYS_PLASMA:
        return PLASMA_KEY_COUNT;
    case MEDIAKEYS_GNOME:
        return GNOME_KEY_COUNT;
    default:
        return 0;
    }
}

// A function to give a desktop's i-th key as the desktop names it; NULL out of range
const char *mediakeys_key_name(MediaKeysDesktop desktop, int i)
{
    if (i < 0 || i >= mediakeys_key_count(desktop))
        return NULL;
    return desktop == MEDIAKEYS_PLASMA ? PLASMA_KEYS[i] : GNOME_KEYS[i];
}

// A function to give a desktop's i-th key as [Desktop Keys] names it; NULL out of range
const char *mediakeys_config_key(MediaKeysDesktop desktop, int i)
{
    if (i < 0 || i >= mediakeys_key_count(desktop))
        return NULL;
    return desktop == MEDIAKEYS_PLASMA ? PLASMA_CONFIG_KEYS[i] : GNOME_CONFIG_KEYS[i];
}

// A function to give a desktop's name, as the prompt and the log say it
const char *mediakeys_desktop_name(MediaKeysDesktop desktop)
{
    return desktop == MEDIAKEYS_PLASMA ? "KDE Plasma" : desktop == MEDIAKEYS_GNOME ? "GNOME" : NULL;
}

// A function to give a desktop's short name, which the prompt makes possessive ("Plasma's")
const char *mediakeys_desktop_short_name(MediaKeysDesktop desktop)
{
    return desktop == MEDIAKEYS_PLASMA ? "Plasma" : desktop == MEDIAKEYS_GNOME ? "GNOME" : NULL;
}

// A function to give a desktop's name as [Desktop Keys] Desktop stores it
const char *mediakeys_desktop_config_name(MediaKeysDesktop desktop)
{
    return desktop == MEDIAKEYS_PLASMA ? "plasma" : desktop == MEDIAKEYS_GNOME ? "gnome" : NULL;
}

// A function to tell whether two texts are the same, ASCII capitals or not
static bool same_name(const char *a, const char *b)
{
    for (; *a != '\0' && *b != '\0'; a++, b++) {
        char x = (*a >= 'A' && *a <= 'Z') ? (char) (*a - 'A' + 'a') : *a;
        char y = (*b >= 'A' && *b <= 'Z') ? (char) (*b - 'A' + 'a') : *b;
        if (x != y)
            return false;
    }
    return *a == *b;
}

// A function to read [Desktop Keys] Desktop back, in any case a hand edit gave it
MediaKeysDesktop mediakeys_desktop_from_config(const char *name)
{
    if (name == NULL)
        return MEDIAKEYS_NONE;
    if (same_name(name, "plasma"))
        return MEDIAKEYS_PLASMA;
    if (same_name(name, "gnome"))
        return MEDIAKEYS_GNOME;
    return MEDIAKEYS_NONE;
}

// A function to read one int of Plasma's value text at *p: an optional '-' and decimal digits, in range,
// leaving *p past it; false for anything else (strtol would let spaces and a '+' through)
static bool parse_int(const char **p, int *out)
{
    const char *s = *p;
    bool negative = *s == '-';
    if (negative)
        s++;
    if (*s < '0' || *s > '9')
        return false;
    long long n = 0;
    for (; *s >= '0' && *s <= '9'; s++) {
        n = n * 10 + (*s - '0');
        if (n > (long long) INT_MAX + 1)
            return false;
    }
    if (negative)
        n = -n;
    if (n < INT_MIN || n > INT_MAX)
        return false;
    *out = (int) n;
    *p = s;
    return true;
}

// A function to read Plasma's value text into key sequences: each 4 ints joined by ',', the sequences
// joined by '|', "" for none. Gives how many, or -1 for text in any other form or with more than max
int mediakeys_plasma_parse(const char *text, int (*seqs)[4], int max)
{
    if (text == NULL)
        return -1;
    if (text[0] == '\0')
        return 0;
    int count = 0;
    const char *p = text;
    for (;;) {
        int seq[4];
        for (int k = 0; k < 4; k++) {
            if (k > 0 && *p++ != ',')
                return -1;
            if (!parse_int(&p, &seq[k]))
                return -1;
        }
        if (count >= max)
            return -1;
        memcpy(seqs[count++], seq, sizeof(seq));
        if (*p == '\0')
            return count;
        if (*p++ != '|')
            return -1;     // A fifth int, or anything but the next sequence; a trailing '|' fails on its empty sequence
    }
}

// A function to write key sequences as Plasma's value text; false, with "" written, when it does not fit.
// seqs is only read
bool mediakeys_plasma_format(int (*seqs)[4], int nseq, char *out, size_t cap)
{
    if (out == NULL || cap == 0)
        return false;
    out[0] = '\0';
    size_t used = 0;
    for (int i = 0; i < nseq; i++) {
        int n = snprintf(out + used, cap - used, "%s%d,%d,%d,%d", i > 0 ? "|" : "", seqs[i][0], seqs[i][1],
                         seqs[i][2], seqs[i][3]);
        if (n < 0 || (size_t) n >= cap - used) {
            out[0] = '\0';
            return false;
        }
        used += (size_t) n;
    }
    return true;
}

// A function to skip whitespace
static const char *skip_space(const char *p)
{
    while (is_space(*p))
        p++;
    return p;
}

// A function to tell whether GNOME's value text, a GVariant string array as `gsettings get` prints it,
// has a string that is not empty: "['XF86AudioNext', '']" does, "['']", "[]" and "@as []" do not. A
// string is quoted with ' (or ", when GLib printed one holding a ') and a backslash escapes the next
// character. Text in any other form holds nothing
static bool gnome_holds(const char *value)
{
    const char *p = skip_space(value);
    if (strncmp(p, "@as", 3) == 0 && is_space(p[3]))
        p = skip_space(p + 3);    // The type GLib names before an empty array
    if (*p++ != '[')
        return false;
    p = skip_space(p);
    if (*p == ']')
        return false;             // An empty array
    bool holds = false;
    for (;;) {
        char quote = *p++;
        if (quote != '\'' && quote != '"')
            return false;
        bool empty = true;
        while (*p != quote) {
            if (*p == '\0')
                return false;
            if (*p == '\\' && *++p == '\0')
                return false;
            empty = false;
            p++;
        }
        holds = holds || !empty;
        p = skip_space(p + 1);
        if (*p == ']')
            return *skip_space(p + 1) == '\0' && holds;
        if (*p++ != ',')
            return false;
        p = skip_space(p);
    }
}

// A function to tell whether one key's value binds a key: Plasma, a sequence whose first int is not 0;
// GNOME, a string in the array that is not empty. Text in neither form binds nothing
bool mediakeys_value_holds(MediaKeysDesktop desktop, const char *value)
{
    if (value == NULL)
        return false;
    if (desktop == MEDIAKEYS_PLASMA) {
        int seqs[MEDIAKEYS_VALUE_MAX][4];
        int count = mediakeys_plasma_parse(value, seqs, MEDIAKEYS_VALUE_MAX);
        for (int i = 0; i < count; i++) {
            if (seqs[i][0] != 0)
                return true;
        }
        return false;
    }
    return desktop == MEDIAKEYS_GNOME && gnome_holds(value);
}

// A function to tell whether either of two keys holds: the first, or (GNOME) its static twin two along
static bool holds_either(const MediaKeysState *state, int key)
{
    if (state == NULL)
        return false;
    if (mediakeys_value_holds(state->desktop, state->values[key]))
        return true;
    return state->desktop == MEDIAKEYS_GNOME && mediakeys_value_holds(state->desktop, state->values[key + 2]);
}

// A function to tell whether the desktop holds next track: Plasma's nextmedia, GNOME's next or next-static
bool mediakeys_holds_next(const MediaKeysState *state)
{
    return holds_either(state, 0);
}

// A function to tell whether the desktop holds previous track: Plasma's previousmedia, GNOME's previous or
// previous-static
bool mediakeys_holds_previous(const MediaKeysState *state)
{
    return holds_either(state, 1);
}

// A function to merge a desktop's saved shortcuts with what it holds now, key by key: the value now, or the
// saved one where the desktop holds none. So a shortcut the user has set since is kept, and so is one that
// only the saved copy still has. A saved value that binds no key either (GNOME's "['']") is copied as it was,
// but is nothing to give back, so it does not count as taken
bool mediakeys_merge(const MediaKeysState *saved, const MediaKeysState *now, MediaKeysState *out)
{
    *out = *now;
    if (saved->desktop != now->desktop)
        return false;
    bool taken = false;
    for (int i = 0; i < mediakeys_key_count(now->desktop); i++) {
        if (mediakeys_value_holds(now->desktop, now->values[i]))
            continue;
        memcpy(out->values[i], saved->values[i], sizeof(out->values[i]));
        taken = taken || mediakeys_value_holds(saved->desktop, saved->values[i]);
    }
    return taken;
}

// A function to give the longest [Desktop Keys] key a value is saved under
static size_t longest_config_key(void)
{
    size_t longest = 0;
    for (int i = 0; i < GNOME_KEY_COUNT; i++)
        longest = strlen(GNOME_CONFIG_KEYS[i]) > longest ? strlen(GNOME_CONFIG_KEYS[i]) : longest;
    for (int i = 0; i < PLASMA_KEY_COUNT; i++)
        longest = strlen(PLASMA_CONFIG_KEYS[i]) > longest ? strlen(PLASMA_CONFIG_KEYS[i]) : longest;
    return longest;
}

// A function to tell whether [Desktop Keys] can hold a value: not when it has a line break (it would
// split the line), starts or ends with whitespace (config.ini drops it), starts with a ';' or has one
// after whitespace (config.ini reads a comment), or has a '#' in those places (config.ini reads a '#'
// as a comment only at a line's start; one after whitespace is refused too, as a ';' is, so both comment
// marks follow one rule), nor when "<key>=<value>" under the longest key would pass inidoc's line cap
bool mediakeys_value_safe(const char *value)
{
    if (value == NULL)
        return false;
    size_t length = strlen(value);
    if (longest_config_key() + 1 + length > INIDOC_MAX_LINE)
        return false;
    if (strchr(value, '\n') != NULL || strchr(value, '\r') != NULL)
        return false;
    if (length > 0 && (is_space(value[0]) || is_space(value[length - 1])))
        return false;
    for (size_t i = 0; i < length; i++) {
        if ((value[i] == ';' || value[i] == '#') && (i == 0 || is_space(value[i - 1])))
            return false;
    }
    return true;
}

// A function to tell whether a saved value is one the desktop can be given back: Plasma's backend sets only
// key sequences it can read, and no more of them than it keeps; GNOME's text is gsettings' to judge
bool mediakeys_value_valid(MediaKeysDesktop desktop, const char *value)
{
    if (value == NULL)
        return false;
    if (desktop == MEDIAKEYS_PLASMA) {
        int seqs[MEDIAKEYS_PLASMA_SEQUENCES_MAX][4];
        return mediakeys_plasma_parse(value, seqs, MEDIAKEYS_PLASMA_SEQUENCES_MAX) >= 0;
    }
    return desktop == MEDIAKEYS_GNOME;
}

// A function to make one [Desktop Keys] edit: the key set to value, or removed when value is NULL
static ConfigEdit edit_of(const char *key, const char *value)
{
    ConfigEdit edit;
    edit.section = MEDIAKEYS_SECTION;
    edit.key = key;
    edit.alias = NULL;
    edit.value = value;
    edit.placement = INIDOC_AFTER_LAST_KEY;
    return edit;
}

// A function to make the edits that save a desktop's shortcuts: Desktop, then its value keys, then the
// other desktop's removed, so [Desktop Keys] never holds two desktops' values. The edits point into state
int mediakeys_save_edits(const MediaKeysState *state, ConfigEdit *out, int cap)
{
    if (state == NULL || out == NULL)
        return -1;
    MediaKeysDesktop other = state->desktop == MEDIAKEYS_PLASMA ? MEDIAKEYS_GNOME : MEDIAKEYS_PLASMA;
    int own = mediakeys_key_count(state->desktop);
    if (own == 0 || cap < 1 + own + mediakeys_key_count(other))
        return -1;
    for (int i = 0; i < own; i++) {
        if (!mediakeys_value_safe(state->values[i]))
            return -1;
    }
    int count = 0;
    out[count++] = edit_of(MEDIAKEYS_KEY_DESKTOP, mediakeys_desktop_config_name(state->desktop));
    for (int i = 0; i < own; i++)
        out[count++] = edit_of(mediakeys_config_key(state->desktop, i), state->values[i]);
    for (int i = 0; i < mediakeys_key_count(other); i++)
        out[count++] = edit_of(mediakeys_config_key(other, i), NULL);
    return count;
}

// A function to make the edits that forget the saved shortcuts: Desktop and both desktops' value keys
// removed. Ask is the user's own answer, so it stays
int mediakeys_forget_edits(ConfigEdit *out, int cap)
{
    if (out == NULL || cap < 1 + PLASMA_KEY_COUNT + GNOME_KEY_COUNT)
        return -1;
    int count = 0;
    out[count++] = edit_of(MEDIAKEYS_KEY_DESKTOP, NULL);
    for (int i = 0; i < PLASMA_KEY_COUNT; i++)
        out[count++] = edit_of(PLASMA_CONFIG_KEYS[i], NULL);
    for (int i = 0; i < GNOME_KEY_COUNT; i++)
        out[count++] = edit_of(GNOME_CONFIG_KEYS[i], NULL);
    return count;
}

// A function to make the edit that stops the prompt for good: Ask=no
int mediakeys_never_edits(ConfigEdit *out, int cap)
{
    if (out == NULL || cap < 1)
        return -1;
    out[0] = edit_of(MEDIAKEYS_KEY_ASK, "no");
    return 1;
}
