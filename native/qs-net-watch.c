#define _POSIX_C_SOURCE 200809L

#include <errno.h>
#include <linux/netlink.h>
#include <linux/rtnetlink.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

/*
 * Tiny zero-allocation Linux netlink watcher replacing `nmcli monitor`
 * (~10.7 MiB RSS / ~3.8 MiB PSS / 4 threads -> ~1.5 MiB RSS / <0.2 MiB PSS / 1 thread).
 * Coalesces bursts over 250 ms and emits "change\n" on stdout.
 * Exits cleanly when stdout closes (SIGPIPE/EPIPE).
 */
int main(void) {
    signal(SIGPIPE, SIG_IGN);

    int fd = socket(AF_NETLINK, SOCK_RAW | SOCK_CLOEXEC | SOCK_NONBLOCK, NETLINK_ROUTE);
    if (fd < 0)
        return 1;

    struct sockaddr_nl sa;
    memset(&sa, 0, sizeof(sa));
    sa.nl_family = AF_NETLINK;
    sa.nl_groups = RTMGRP_LINK | RTMGRP_IPV4_IFADDR | RTMGRP_IPV6_IFADDR |
                   RTMGRP_IPV4_ROUTE | RTMGRP_IPV6_ROUTE;

    if (bind(fd, (struct sockaddr *)&sa, sizeof(sa)) < 0) {
        close(fd);
        return 1;
    }

    uint8_t buf[4096];
    int dirty = 0;

    for (;;) {
        /* Also detect closed stdout pipe promptly via POLLHUP/POLLERR. */
        struct pollfd pfds[2] = {
            { .fd = fd, .events = POLLIN, .revents = 0 },
            { .fd = STDOUT_FILENO, .events = 0, .revents = 0 }
        };

        int timeout_ms = dirty ? 250 : -1;
        int rc = poll(pfds, 2, timeout_ms);
        if (rc < 0) {
            if (errno == EINTR)
                continue;
            break;
        }

        if (pfds[1].revents & (POLLERR | POLLHUP | POLLNVAL))
            break;

        if (rc == 0 && dirty) {
            const char msg[] = "change\n";
            if (write(STDOUT_FILENO, msg, sizeof(msg) - 1) != (ssize_t)(sizeof(msg) - 1))
                break;
            dirty = 0;
            continue;
        }

        if (pfds[0].revents & (POLLIN | POLLERR)) {
            for (;;) {
                ssize_t n = recv(fd, buf, sizeof(buf), 0);
                if (n < 0) {
                    if (errno == EAGAIN || errno == EWOULDBLOCK)
                        break;
                    if (errno == EINTR)
                        continue;
                    if (errno == ENOBUFS) {
                        dirty = 1;
                        break;
                    }
                    close(fd);
                    return 1;
                }
                if (n == 0)
                    break;

                for (struct nlmsghdr *nh = (struct nlmsghdr *)buf;
                     NLMSG_OK(nh, (size_t)n);
                     nh = NLMSG_NEXT(nh, n)) {
                    if (nh->nlmsg_type == RTM_NEWLINK || nh->nlmsg_type == RTM_DELLINK ||
                        nh->nlmsg_type == RTM_NEWADDR || nh->nlmsg_type == RTM_DELADDR ||
                        nh->nlmsg_type == RTM_NEWROUTE || nh->nlmsg_type == RTM_DELROUTE) {
                        dirty = 1;
                    }
                }
            }
        }
    }

    close(fd);
    return 0;
}
