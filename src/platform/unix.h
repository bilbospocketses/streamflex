#include <dirent.h>
#include <stdbool.h>
#include <sys/types.h>
#include <sys/wait.h>

#define CMD_SHUTDOWN "systemctl poweroff"
#define CMD_RESTART "systemctl reboot"
#define CMD_SLEEP "systemctl suspend"
#define EXT_DESKTOP ".desktop"
#define DELIMITER_ACTION ";"
#define DESKTOP_SECTION_HEADER "Desktop Entry"
#define DESKTOP_SECTION_HEADER_ACTION "Desktop Action %s"
#define KEY_EXEC "Exec"
#define MAX_INI_SECTION 100

typedef struct {
    char section[MAX_INI_SECTION + 1];
    char *exec;
} Desktop;

// A function to judge a launch from what waitpid(child, &status, WNOHANG) gave a moment after it: it failed
// when the shell has ended with 127 (no such command) or more. While the shell still runs, waitpid() gives 0
// and leaves status as it was, so status says nothing then
static inline bool launch_failed(pid_t waited, pid_t child, int status)
{
    return waited == child && WIFEXITED(status) && WEXITSTATUS(status) > 126;
}
