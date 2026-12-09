/* runner.c — measures one child program: wall time, peak RSS, CPU time, status.
 *
 * The harness could fork the child itself, but then every peak-RSS number
 * would be wrong: a child inherits its parent's resident set until it execs,
 * so measured from Python every row would report the size of the harness.
 * `time -v` avoids this by being a 50 KB C program; /usr/bin/time does not
 * exist in this environment, so this launcher is the same trick in 80 lines.
 *
 * stdin is inherited (a pipe the harness fills), stdout and stderr go to files
 * given on the command line, the measurement goes to a report file as
 * key=value lines. Nothing is printed on success: the program under
 * measurement owns the terminal.
 *
 * usage: runner <limit-seconds> <report> <stdout> <stderr> -- program args...
 */
#include <fcntl.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <sys/resource.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/wait.h>

static pid_t victim;
static volatile sig_atomic_t expired;

static void on_alarm(int sig) {
  (void)sig;
  expired = 1;
  if (victim > 0) kill(victim, SIGKILL);
}

int main(int argc, char **argv) {
  if (argc < 7 || strcmp(argv[5], "--") != 0) {
    fprintf(stderr, "usage: runner <limit-s> <report> <stdout> <stderr> -- "
                    "program [args...]\n");
    return 2;
  }
  double limit = strtod(argv[1], NULL);
  if (limit <= 0) limit = 1;
  const char *report_path = argv[2];
  const char *out_path = argv[3];
  const char *err_path = argv[4];
  char **program = argv + 6;

  int out_fd = open(out_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
  int err_fd = open(err_path, O_WRONLY | O_CREAT | O_TRUNC, 0644);
  if (out_fd < 0 || err_fd < 0) {
    fprintf(stderr, "runner: cannot open output files\n");
    return 2;
  }

  struct timespec start, end;
  struct rusage usage;
  memset(&usage, 0, sizeof usage);
  victim = fork();
  if (victim == 0) {
    dup2(out_fd, STDOUT_FILENO);
    dup2(err_fd, STDERR_FILENO);
    close(out_fd);
    close(err_fd);
    execvp(program[0], program);
    _exit(127);
  }
  if (victim < 0) {
    fprintf(stderr, "runner: fork failed\n");
    return 2;
  }

  struct sigaction sa, old;
  memset(&sa, 0, sizeof sa);
  sa.sa_handler = on_alarm;
  sigaction(SIGALRM, &sa, &old);
  struct itimerval timer;
  timer.it_interval.tv_sec = 0;
  timer.it_interval.tv_usec = 0;
  timer.it_value.tv_sec = (time_t)limit;
  timer.it_value.tv_usec = (long)((limit - (double)(time_t)limit) * 1e6);
  setitimer(ITIMER_REAL, &timer, NULL);

  int status = 0;
  clock_gettime(CLOCK_MONOTONIC, &start);
  pid_t waited = wait4(victim, &status, 0, &usage);
  clock_gettime(CLOCK_MONOTONIC, &end);
  long wall_ns = (end.tv_sec - start.tv_sec) * 1000000000L +
                 (end.tv_nsec - start.tv_nsec);
  timer.it_value.tv_sec = 0;
  timer.it_value.tv_usec = 0;
  setitimer(ITIMER_REAL, &timer, NULL);
  sigaction(SIGALRM, &old, NULL);

  FILE *report = fopen(report_path, "w");
  if (report == NULL) {
    fprintf(stderr, "runner: cannot write report\n");
    return 2;
  }
  int code = waited == victim ? (WIFEXITED(status) ? WEXITSTATUS(status) : -1)
                              : 127;
  fprintf(report, "exit=%d\n", expired ? 124 : code);
  fprintf(report, "signalled=%d\n", WIFSIGNALED(status) ? WTERMSIG(status) : 0);
  fprintf(report, "timeout=%d\n", expired ? 1 : 0);
  fprintf(report, "wall_ns=%ld\n", waited == victim ? wall_ns : 0L);
  fprintf(report, "rss_kb=%ld\n", (long)usage.ru_maxrss);
  fprintf(report, "utime_ns=%ld\n",
          (long)(usage.ru_utime.tv_sec * 1e9 + usage.ru_utime.tv_usec * 1e3));
  fprintf(report, "stime_ns=%ld\n",
          (long)(usage.ru_stime.tv_sec * 1e9 + usage.ru_stime.tv_usec * 1e3));
  fclose(report);
  return 0;
}
