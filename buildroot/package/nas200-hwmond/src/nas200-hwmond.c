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
#include <syslog.h>
#include <time.h>
#include <unistd.h>

static volatile sig_atomic_t g_running = 1;

static void handle_sig(int sig) {
    (void)sig;
    g_running = 0;
}

static void run_helper(const char *cmd) {
    int rc = system(cmd);
    if (rc != 0)
        syslog(LOG_WARNING, "command '%s' exited with status %d", cmd, rc);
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
        snprintf(path, sizeof(path), "/dev/input/%s", ent->d_name);
        int cfd = open(path, O_RDONLY | O_NONBLOCK);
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
    signal(SIGTERM, handle_sig);
    signal(SIGINT, handle_sig);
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
            run_helper("/usr/bin/nas200-led beep3");
            run_helper("/usr/sbin/nas200-cfg reset && /sbin/reboot");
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
                case KEY_POWER:
                    syslog(LOG_NOTICE, "Power button pressed: initiating graceful poweroff");
                    run_helper("/usr/bin/nas200-led beep2");
                    run_helper("/usr/bin/nas200-led shutdown");
                    run_helper("/sbin/poweroff");
                    break;
                case KEY_EJECTCD:
                    syslog(LOG_INFO, "USB 1 eject button pressed");
                    run_helper("/usr/sbin/nas200-usb eject 1 &");
                    break;
                case KEY_EJECTCLOSECD:
                    syslog(LOG_INFO, "USB 2 eject button pressed");
                    run_helper("/usr/sbin/nas200-usb eject 2 &");
                    break;
                case KEY_COPY:
                    syslog(LOG_INFO, "One-Touch Backup button pressed");
                    run_helper("/usr/sbin/nas200-backup onetouch &");
                    break;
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
