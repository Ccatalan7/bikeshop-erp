/*
 * Test clock for the transient PostgreSQL container in shape_clock.py.
 * PG 17 reads gettimeofday() for GetCurrentTimestamp(), including inside
 * functions, defaults, triggers and SQL keywords. Each forked connection
 * starts at the same instant and keeps ticking, so a long suite still tests
 * 21:30 and pg_sleep() and timeouts still work. Leave system timers alone.
 */
#include <stdlib.h>
#include <sys/time.h>
#include <time.h>
#include <unistd.h>

int gettimeofday(struct timeval *tv, void *zone)
{
    static pid_t owner;
    static time_t offset;
    struct timespec now;
    pid_t pid = getpid();
    (void)zone;
    if (clock_gettime(CLOCK_REALTIME, &now) < 0)
        return -1;
    if (pid != owner) {
        const char *start = getenv("SHAPE_TEST_EPOCH");
        if (!start || !*start)
            abort();
        offset = (time_t)strtoll(start, NULL, 10) - now.tv_sec;
        owner = pid;
    }
    tv->tv_sec = now.tv_sec + offset;
    tv->tv_usec = now.tv_nsec / 1000;
    return 0;
}

/* pg_ctl compares time(NULL) with the server's wall-clock start stamp. */
time_t time(time_t *out)
{
    struct timeval tv;
    if (gettimeofday(&tv, NULL) < 0)
        return (time_t)-1;
    if (out)
        *out = tv.tv_sec;
    return tv.tv_sec;
}
