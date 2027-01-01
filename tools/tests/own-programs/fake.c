/* caelestia4: stands in for mpvpaper, gpu-screen-recorder and an unrelated program (tools/tests/own-programs, -ui). Built
 * under their names, so it has their command line exactly, which a script can't (its interpreter comes first there).
 * Makes the file after "-o" when that is an .mp4, as a recorder does, and waits. $FAKE_LOG gets "<signal> <$FAKE_ID>" for
 * SIGINT (then it ends) and SIGUSR2 (then it goes on). With $FAKE_FAILS it ends at once. */
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static volatile sig_atomic_t stop, paused;
static void on_int(int s) { (void)s; stop = 1; }
static void on_usr2(int s) { (void)s; paused++; }

static void note(const char *what) {
    const char *log = getenv("FAKE_LOG"), *id = getenv("FAKE_ID");
    char line[256];
    int n = snprintf(line, sizeof line, "%s %s\n", what, id ? id : "shell"), fd;
    if (!log || (fd = open(log, O_WRONLY | O_CREAT | O_APPEND, 0600)) < 0)
        return;
    if (write(fd, line, (size_t)n) < 0)
        _exit(3);
    close(fd);
}

int main(int argc, char **argv) {
    sigset_t held, none;
    int seen = 0;
    if (getenv("FAKE_FAILS"))
        return 1;
    for (int i = 1; i + 1 < argc; i++) {
        size_t n = strlen(argv[i + 1]);
        if (!strcmp(argv[i], "-o") && n > 4 && !strcmp(argv[i + 1] + n - 4, ".mp4"))
            close(open(argv[i + 1], O_WRONLY | O_CREAT, 0600));
    }
    sigemptyset(&none);
    sigemptyset(&held);
    sigaddset(&held, SIGINT);
    sigaddset(&held, SIGUSR2);
    sigprocmask(SIG_BLOCK, &held, NULL); /* so none comes between the look and the wait */
    signal(SIGINT, on_int);
    signal(SIGUSR2, on_usr2);
    note("START");
    while (!stop) {
        sigsuspend(&none);
        for (; seen < paused; seen++)
            note("USR2");
    }
    note("INT");
    return 0;
}
