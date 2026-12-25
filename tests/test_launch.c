// launch_failed() (src/platform/unix.h), the rule start_process() judges a launch by, over statuses real
// children leave: a launch failed only when waitpid() gave the child back, ended with 127 or more. Linux only.
#include <signal.h>
#include <stdbool.h>
#include <unistd.h>
#include "check.h"
#include "platform/unix.h"

// A function to give the status waitpid() leaves for a child that exits with this code
static int exit_status(int code)
{
    int status = 0;
    pid_t child = fork();
    if (child == 0)
        _exit(code);
    CHECK(child > 0 && waitpid(child, &status, 0) == child);
    return status;
}

int main(void)
{
    pid_t child = 1234;
    CHECK(launch_failed(child, child, exit_status(127)));     // The shell found no such command
    CHECK(launch_failed(child, child, exit_status(128)));
    CHECK(!launch_failed(child, child, exit_status(126)));
    CHECK(!launch_failed(child, child, exit_status(0)));      // An app that ended at once, or went to the background

    // Not finished: waitpid() gives 0 and leaves the status as it was, here bytes that read as exit 127
    int stale = exit_status(127);
    int hold[2];
    CHECK(pipe(hold) == 0);
    child = fork();
    if (child == 0) {
        char byte;
        close(hold[1]);
        _exit(read(hold[0], &byte, 1) == 0 ? 0 : 1);          // Runs until the test closes its end
    }
    close(hold[0]);
    int status = stale;
    pid_t waited = waitpid(child, &status, WNOHANG);
    CHECK_INT(waited, 0);
    CHECK_INT(status, stale);
    CHECK(!launch_failed(waited, child, status));
    CHECK(!launch_failed(-1, child, stale));                  // waitpid() failed: nothing is known
    close(hold[1]);
    CHECK(waitpid(child, &status, 0) == child);

    // Ended by a signal: it had started
    child = fork();
    if (child == 0) {
        raise(SIGKILL);
        _exit(127);
    }
    CHECK(waitpid(child, &status, 0) == child);
    CHECK(!launch_failed(child, child, status));
    return check_report();
}
