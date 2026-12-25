/*
 * nas200-led - LED, Fan, and Buzzer control utility for Linksys NAS200.
 * Operates via standard Linux /sys/class/leds/nas200:* sysfs nodes and
 * degrades cleanly to no-op when running under QEMU or non-NAS200 hardware.
 */

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void led_write(const char *led, const char *attr, const char *val) {
    char path[128];
    int fd;

    snprintf(path, sizeof(path), "/sys/class/leds/nas200:%s/%s", led, attr);
    fd = open(path, O_WRONLY);
    if (fd < 0)
        return;
    if (write(fd, val, strlen(val)) < 0) {
        /* ignore hardware absence */
    }
    close(fd);
}

static void led_set(const char *led, int on) {
    led_write(led, "trigger", "none");
    led_write(led, "brightness", on ? "1" : "0");
}

static void led_blink(const char *led, const char *on_ms, const char *off_ms) {
    led_write(led, "trigger", "timer");
    led_write(led, "delay_on", on_ms);
    led_write(led, "delay_off", off_ms);
}

static void beep(int count, int ms) {
    int i;
    for (i = 0; i < count; i++) {
        led_set("buzzer", 1);
        usleep((useconds_t)ms * 1000U);
        led_set("buzzer", 0);
        if (i + 1 < count)
            usleep(120000U);
    }
}

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr,
                "Usage: nas200-led <booting|ready|error|upgrading|shutdown|"
                "fan_on|fan_off|beep1|beep2|beep3|usb1_on|usb1_off|"
                "usb2_on|usb2_off|backup_blink|backup_on|backup_off|"
                "disk1_err|disk1_ok|disk2_err|disk2_ok|diskfull_on|diskfull_off>\n");
        return 1;
    }

    const char *cmd = argv[1];
    if (strcmp(cmd, "booting") == 0) {
        led_set("red:status", 0);
        led_blink("blue:power", "300", "300");
    } else if (strcmp(cmd, "ready") == 0) {
        led_set("red:status", 0);
        led_set("blue:power", 1);
    } else if (strcmp(cmd, "error") == 0) {
        led_set("blue:power", 0);
        led_set("red:status", 1);
    } else if (strcmp(cmd, "upgrading") == 0) {
        led_blink("red:status", "200", "200");
        led_blink("blue:power", "200", "200");
    } else if (strcmp(cmd, "shutdown") == 0) {
        led_set("blue:power", 0);
        led_blink("red:status", "250", "250");
    } else if (strcmp(cmd, "fan_on") == 0) {
        led_set("fan", 1);
    } else if (strcmp(cmd, "fan_off") == 0) {
        led_set("fan", 0);
    } else if (strcmp(cmd, "beep1") == 0) {
        beep(1, 140);
    } else if (strcmp(cmd, "beep2") == 0) {
        beep(2, 140);
    } else if (strcmp(cmd, "beep3") == 0) {
        beep(3, 180);
    } else if (strcmp(cmd, "usb1_on") == 0) {
        led_set("blue:usb1", 1);
    } else if (strcmp(cmd, "usb1_off") == 0) {
        led_set("blue:usb1", 0);
    } else if (strcmp(cmd, "usb2_on") == 0) {
        led_set("blue:usb2", 1);
    } else if (strcmp(cmd, "usb2_off") == 0) {
        led_set("blue:usb2", 0);
    } else if (strcmp(cmd, "backup_blink") == 0) {
        led_blink("blue:backup", "250", "250");
    } else if (strcmp(cmd, "backup_on") == 0) {
        led_set("blue:backup", 1);
    } else if (strcmp(cmd, "backup_off") == 0) {
        led_set("blue:backup", 0);
    } else if (strcmp(cmd, "disk1_err") == 0) {
        led_set("red:disk1", 1);
    } else if (strcmp(cmd, "disk1_ok") == 0) {
        led_set("red:disk1", 0);
    } else if (strcmp(cmd, "disk2_err") == 0) {
        led_set("red:disk2", 1);
    } else if (strcmp(cmd, "disk2_ok") == 0) {
        led_set("red:disk2", 0);
    } else if (strcmp(cmd, "diskfull_on") == 0) {
        led_set("red:diskfull", 1);
    } else if (strcmp(cmd, "diskfull_off") == 0) {
        led_set("red:diskfull", 0);
    } else {
        fprintf(stderr, "Unknown LED command: %s\n", cmd);
        return 1;
    }
    return 0;
}
