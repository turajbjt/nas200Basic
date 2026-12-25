/*
 * nas200-hwmond - Physical button monitor & hardware event daemon for NAS200.
 *
 * Watches Linux input events from gpio-keys-polled:
 *   KEY_POWER        (GPIO 3)  -> Graceful system shutdown
 *   KEY_RESTART      (GPIO 5)  -> Hold >= 5s for factory reset + reboot
 *   KEY_EJECTCD      (GPIO 14) -> Safely eject USB Port 1
 *   KEY_EJECTCLOSECD (GPIO 54) -> Safely eject USB Port 2
 *   KEY_COPY         (GPIO 56) -> Trigger One-Touch USB Backup
 */

#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <sys/wait.h>
#include <syslog.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t g_running = 1;

static void handle_sig(int sig) {
    (void)sig;
    g_running = 0;
}

static int run_argv(char *const argv[], int wait_child) {
    pid_t pid = fork();
    if (pid < 0) {
        syslog(LOG_WARNING, "fork() failed for %s: %s", argv[0], strerror(errno));
        return -1;
    }
    if (pid == 0) {
        execv(argv[0], argv);
        _exit(127);
    }
    if (!wait_child)
        return 0;

    int status = 0;
    while (waitpid(pid, &status, 0) < 0) {
        if (errno == EINTR)
            continue;
        return -1;
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        syslog(LOG_WARNING, "command '%s' exited abnormally (status=%d)", argv[0], status);
        return -1;
    }
    return 0;
}

static int open_button_device(void) {
    DIR *dir = opendir("/dev/input");
    if (!dir)
        return -1;

    struct dirent *ent;
    int fd = -1;
    while ((ent = readdir(dir)) != NULL) {
        if (strncmp(ent->d_name, "event", 5) != 0)
            continue;
        char path[64];
        int n = snprintf(path, sizeof(path), "/dev/input/%s", ent->d_name);
        if (n < 0 || (size_t)n >= sizeof(path))
            continue;
        int cfd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
        if (cfd < 0)
            continue;
        char name[128] = {0};
        if (ioctl(cfd, EVIOCGNAME(sizeof(name)), name) >= 0) {
            if (strstr(name, "nas200") || strstr(name, "gpio")) {
                fd = cfd;
                syslog(LOG_INFO, "Monitoring buttons on %s (%s)", path, name);
                break;
            }
        }
        close(cfd);
    }
    closedir(dir);
    return fd;
}

int main(void) {
    struct sigaction sa;
    memset(&sa, 0, sizeof(sa));
    sa.sa_handler = handle_sig;
    sigemptyset(&sa.sa_mask);
    sigaction(SIGTERM, &sa, NULL);
    sigaction(SIGINT, &sa, NULL);

    /* Auto-reap detached helper children (USB eject / one-touch backup) */
    struct sigaction sa_chld;
    memset(&sa_chld, 0, sizeof(sa_chld));
    sa_chld.sa_handler = SIG_IGN;
    sa_chld.sa_flags = SA_NOCLDWAIT;
    sigemptyset(&sa_chld.sa_mask);
    sigaction(SIGCHLD, &sa_chld, NULL);

    openlog("nas200-hwmond", LOG_PID, LOG_DAEMON);

    int fd = open_button_device();
    if (fd < 0) {
        syslog(LOG_INFO, "No NAS200 gpio-keys input device found; idling cleanly.");
        while (g_running)
            sleep(30);
        closelog();
        return 0;
    }

    time_t reset_down_at = 0;

    while (g_running) {
        struct pollfd pfd = { .fd = fd, .events = POLLIN };
        int ret = poll(&pfd, 1, 1000);
        if (ret < 0) {
            if (errno == EINTR)
                continue;
            break;
        }

        if (reset_down_at > 0 && (time(NULL) - reset_down_at) >= 5) {
            syslog(LOG_WARNING, "Reset button held >= 5s: restoring factory defaults");
            reset_down_at = 0;
            char *beep_cmd[] = { "/usr/bin/nas200-led", "beep3", NULL };
            char *reset_cmd[] = { "/usr/sbin/nas200-cfg", "reset", NULL };
            char *reboot_cmd[] = { "/sbin/reboot", NULL };
            run_argv(beep_cmd, 1);
            if (run_argv(reset_cmd, 1) == 0)
                run_argv(reboot_cmd, 1);
            continue;
        }

        if (ret == 0 || !(pfd.revents & POLLIN))
            continue;

        struct input_event ev;
        while (read(fd, &ev, sizeof(ev)) == (ssize_t)sizeof(ev)) {
            if (ev.type != EV_KEY)
                continue;

            if (ev.code == KEY_RESTART) {
                if (ev.value == 1) {
                    reset_down_at = time(NULL);
                } else if (ev.value == 0) {
                    reset_down_at = 0;
                }
            } else if (ev.value == 1) {
                switch (ev.code) {
                case KEY_POWER: {
                    syslog(LOG_NOTICE, "Power button pressed: initiating graceful poweroff");
                    char *beep_cmd[] = { "/usr/bin/nas200-led", "beep2", NULL };
                    char *led_cmd[] = { "/usr/bin/nas200-led", "shutdown", NULL };
                    char *pwr_cmd[] = { "/sbin/poweroff", NULL };
                    run_argv(beep_cmd, 1);
                    run_argv(led_cmd, 1);
                    run_argv(pwr_cmd, 1);
                    break;
                }
                case KEY_EJECTCD: {
                    syslog(LOG_INFO, "USB 1 eject button pressed");
                    char *ej1_cmd[] = { "/usr/sbin/nas200-usb", "eject", "1", NULL };
                    run_argv(ej1_cmd, 0);
                    break;
                }
                case KEY_EJECTCLOSECD: {
                    syslog(LOG_INFO, "USB 2 eject button pressed");
                    char *ej2_cmd[] = { "/usr/sbin/nas200-usb", "eject", "2", NULL };
                    run_argv(ej2_cmd, 0);
                    break;
                }
                case KEY_COPY: {
                    syslog(LOG_INFO, "One-Touch Backup button pressed");
                    char *bkp_cmd[] = { "/usr/sbin/nas200-backup", "onetouch", NULL };
                    run_argv(bkp_cmd, 0);
                    break;
                }
                default:
                    break;
                }
            }
        }
    }

    close(fd);
    closelog();
    return 0;
}
