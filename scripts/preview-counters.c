// Called by profile-runtime.py only for its own synthetic Chrona child.
#include <inttypes.h>
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    char *end = NULL;
    long pid = strtol(argv[1], &end, 10);
    if (*end || pid <= 0 || pid > INT32_MAX) return 2;
    struct rusage_info_v6 usage = {0};
    if (proc_pid_rusage((int)pid, RUSAGE_INFO_V6, (rusage_info_t *)&usage) != 0) return 1;
    printf("%" PRIu64 " %" PRIu64 " %" PRIu64 " %" PRIu64 "\n",
           usage.ri_proc_start_abstime, usage.ri_energy_nj,
           usage.ri_pkg_idle_wkups, usage.ri_interrupt_wkups);
    return 0;
}
