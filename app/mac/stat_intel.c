/* Works around a bug in Blood 0.0.22 on Intel Macs.
 *
 * Blood's standard library calls the plain names (`lstat`, `stat`, ...). On x86_64 macOS those
 * return the old 32-bit-inode `struct stat`, but Blood reads the newer 64-bit-inode layout, so an
 * existing folder does not look like one and Red fails with "File exists". These definitions take
 * the plain names inside the `red` binary and forward to the `$INODE64` versions.
 *
 * Apple Silicon is not affected: the plain names already use the newer layout there.
 * Delete this file once Blood binds the `$INODE64` names itself.
 *
 * `fstat` is shared with Blood's terminal cleanup code, which expects the old layout. Red is a
 * window app that does not put the terminal in raw mode, so that path is not used here.
 */
#if defined(__APPLE__) && defined(__x86_64__)

/* <sys/stat.h> is left out on purpose: it would rename these functions itself. */
struct stat;

extern int stat_64(const char *, struct stat *) __asm("_stat$INODE64");
extern int lstat_64(const char *, struct stat *) __asm("_lstat$INODE64");
extern int fstat_64(int, struct stat *) __asm("_fstat$INODE64");
extern int fstatat_64(int, const char *, struct stat *, int) __asm("_fstatat$INODE64");

int stat_plain(const char *, struct stat *) __asm("_stat");
int lstat_plain(const char *, struct stat *) __asm("_lstat");
int fstat_plain(int, struct stat *) __asm("_fstat");
int fstatat_plain(int, const char *, struct stat *, int) __asm("_fstatat");

__attribute__((used)) int stat_plain(const char *path, struct stat *out) {
    return stat_64(path, out);
}

__attribute__((used)) int lstat_plain(const char *path, struct stat *out) {
    return lstat_64(path, out);
}

__attribute__((used)) int fstat_plain(int fd, struct stat *out) {
    return fstat_64(fd, out);
}

__attribute__((used)) int fstatat_plain(int dir, const char *path, struct stat *out, int flags) {
    return fstatat_64(dir, path, out, flags);
}

#endif
