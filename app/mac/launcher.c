// Finder and other GUI launchers can supply just the system PATH even when
// LSEnvironment is present. Set it before Blood or any worker reads it.
#include <err.h>
#include <mach-o/dyld.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

int main(int argc, char **argv) {

    const char *path = getenv("PATH");
    if (!path || !*path) path = "/usr/bin:/bin:/usr/sbin:/sbin";
    char *expanded;
    // Preserve explicit tool choices from a terminal launch.
    if (asprintf(&expanded, "%s:/usr/local/opt/ffmpeg-full/bin:/opt/homebrew/opt/ffmpeg-full/bin:/usr/local/bin:/opt/homebrew/bin", path) < 0 ||
        setenv("PATH", expanded, 1) != 0)
        err(1, "Red could not set PATH");
    free(expanded);

    // Claude Code's own installer puts it here.
    const char *home = getenv("HOME");
    if (home && *home) {
        if (asprintf(&expanded, "%s:%s/.local/bin", getenv("PATH"), home) < 0 ||
            setenv("PATH", expanded, 1) != 0) err(1, "Red could not set PATH");
        free(expanded);
    }

    uint32_t size = 0;
    _NSGetExecutablePath(NULL, &size);
    char *self = malloc(size);
    if (!self || _NSGetExecutablePath(self, &size) != 0)
        errx(1, "Red could not locate its app bundle");
    char *slash = strrchr(self, '/');
    if (!slash) errx(1, "Invalid Red executable path");
    *slash = '\0';
    char *local;
    if (asprintf(&local, "%s/../Helpers/ffmpeg", self) < 0) err(1, "Local FFmpeg path");
    if (access(local, X_OK) == 0) {
        *strrchr(local, '/') = '\0';
        if (asprintf(&expanded, "%s:%s", local, getenv("PATH")) < 0 ||
            setenv("PATH", expanded, 1) != 0) err(1, "Local FFmpeg PATH");
        free(expanded);
    }
    free(local);
    char *engine;
    if (asprintf(&engine, "%s/red-cuts", self) < 0) err(1, "Cuts path");
    if (access(engine, X_OK) == 0 && (argc == 1 || strcmp(argv[1], "cuts") == 0)) {
        if (argc > 1) argv++;
        argv[0] = engine;
        execv(engine, argv);
        err(1, "Cannot start %s", engine);
    }
    free(engine);
    if (asprintf(&engine, "%s/red-engine", self) < 0) err(1, "Red engine path");
    argv[0] = engine;
    execv(engine, argv);
    err(1, "Cannot start %s", engine);
}
