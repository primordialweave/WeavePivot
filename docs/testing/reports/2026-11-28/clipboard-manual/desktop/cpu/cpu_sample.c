#include <libproc.h>
#include <sys/proc_info.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <time.h>
#include <unistd.h>
#include <mach/mach_time.h>

static double seconds(struct timespec t) { return t.tv_sec + t.tv_nsec / 1e9; }
static double self_cpu(void) {
    struct timespec t;
    if(clock_gettime(CLOCK_PROCESS_CPUTIME_ID, &t) != 0) exit(5);
    return seconds(t);
}

static int query(pid_t pid, struct proc_taskinfo *t) {
    if(proc_pidinfo(pid, PROC_PIDTASKINFO, 0, t, sizeof(*t)) != sizeof(*t)) return -1;
    return 0;
}
int main(int argc, char **argv) {
    struct proc_taskinfo a = {0};
    if(argc == 1) {
        struct proc_taskinfo b = {0};
        mach_timebase_info_data_t tb;
        mach_timebase_info(&tb);
        if(query(getpid(),&a)) return 3;
        const double start=self_cpu();
        while(self_cpu()-start<.35) {}
        double delta=self_cpu()-start;
        if(query(getpid(),&b)) return 3;
        const double raw=((b.pti_total_system-a.pti_total_system)+(b.pti_total_user-a.pti_total_user));
        printf("{\"self_process_clock_seconds\":%.9f,\"proc_raw_units\":%.0f,\"raw_times_1e_minus_9_seconds\":%.9f,\"raw_times_timebase_seconds\":%.9f,\"tb_numerator\":%u,\"tb_denominator\":%u}\n",delta,raw,raw/1e9,raw/1e9*tb.numer/tb.denom,tb.numer,tb.denom);
        return 0;
    }
    if(query((pid_t)atoi(argv[1]),&a)) return 3;
    printf("{\"user_raw\":%llu,\"system_raw\":%llu,\"threads\":%d}\n",a.pti_total_user,a.pti_total_system,a.pti_threadnum);
    return 0;
}
