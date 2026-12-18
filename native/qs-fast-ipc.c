#define _POSIX_C_SOURCE 200809L

#include <dirent.h>
#include <errno.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/time.h>
#include <sys/un.h>
#include <unistd.h>

/* Optional compile-time fast-path shell ID hint (override with QS_SHELL_ID or --shell-id). */
#define DEFAULT_CONFIG_NAME "caelestia"
#ifndef DEFAULT_SHELL_ID
#define DEFAULT_SHELL_ID    ""
#endif

/* Quickshell 0.3.2 QDataStream IPC wire format constants */
enum {
    CMD_STRING_CALL = 3,
    RESP_NO_CURRENT_GEN = 1,
    RESP_TARGET_NOT_FOUND = 2,
    RESP_ENTRY_NOT_FOUND = 3,
    RESP_ARG_PARSE_FAILED = 4,
    RESP_COMPLETED = 5
};

struct buf {
    uint8_t *data;
    size_t len;
    size_t cap;
};

static int buf_reserve(struct buf *b, size_t extra) {
    if (b->len + extra <= b->cap)
        return 0;
    size_t ncap = b->cap ? b->cap * 2 : 256;
    while (ncap < b->len + extra)
        ncap *= 2;
    uint8_t *nd = realloc(b->data, ncap);
    if (!nd)
        return -1;
    b->data = nd;
    b->cap = ncap;
    return 0;
}

static int buf_put_u8(struct buf *b, uint8_t v) {
    if (buf_reserve(b, 1) < 0)
        return -1;
    b->data[b->len++] = v;
    return 0;
}

static int buf_put_be32(struct buf *b, uint32_t v) {
    if (buf_reserve(b, 4) < 0)
        return -1;
    b->data[b->len++] = (uint8_t)(v >> 24);
    b->data[b->len++] = (uint8_t)(v >> 16);
    b->data[b->len++] = (uint8_t)(v >> 8);
    b->data[b->len++] = (uint8_t)(v);
    return 0;
}

static int buf_put_be16(struct buf *b, uint16_t v) {
    if (buf_reserve(b, 2) < 0)
        return -1;
    b->data[b->len++] = (uint8_t)(v >> 8);
    b->data[b->len++] = (uint8_t)(v);
    return 0;
}

/* Encode UTF-8 string as QDataStream QString (be32 byte_len + UTF-16BE units). */
static int buf_put_qstring_utf8(struct buf *b, const char *s) {
    size_t len_pos = b->len;
    if (buf_put_be32(b, 0) < 0)
        return -1;

    const uint8_t *p = (const uint8_t *)s;
    size_t start = b->len;
    while (*p) {
        uint32_t cp;
        if (*p < 0x80) {
            cp = *p++;
        } else if ((*p & 0xE0) == 0xC0 && (p[1] & 0xC0) == 0x80) {
            cp = ((uint32_t)(p[0] & 0x1F) << 6) | (uint32_t)(p[1] & 0x3F);
            p += 2;
        } else if ((*p & 0xF0) == 0xE0 && (p[1] & 0xC0) == 0x80 && (p[2] & 0xC0) == 0x80) {
            cp = ((uint32_t)(p[0] & 0x0F) << 12) | ((uint32_t)(p[1] & 0x3F) << 6) |
                 (uint32_t)(p[2] & 0x3F);
            p += 3;
        } else if ((*p & 0xF8) == 0xF0 && (p[1] & 0xC0) == 0x80 && (p[2] & 0xC0) == 0x80 &&
                   (p[3] & 0xC0) == 0x80) {
            cp = ((uint32_t)(p[0] & 0x07) << 18) | ((uint32_t)(p[1] & 0x3F) << 12) |
                 ((uint32_t)(p[2] & 0x3F) << 6) | (uint32_t)(p[3] & 0x3F);
            p += 4;
        } else {
            cp = 0xFFFD;
            p++;
        }

        if (cp <= 0xFFFF) {
            if (buf_put_be16(b, (uint16_t)cp) < 0)
                return -1;
        } else {
            cp -= 0x10000;
            uint16_t hi = (uint16_t)(0xD800 | (cp >> 10));
            uint16_t lo = (uint16_t)(0xDC00 | (cp & 0x3FF));
            if (buf_put_be16(b, hi) < 0 || buf_put_be16(b, lo) < 0)
                return -1;
        }
    }

    uint32_t byte_len = (uint32_t)(b->len - start);
    b->data[len_pos + 0] = (uint8_t)(byte_len >> 24);
    b->data[len_pos + 1] = (uint8_t)(byte_len >> 16);
    b->data[len_pos + 2] = (uint8_t)(byte_len >> 8);
    b->data[len_pos + 3] = (uint8_t)(byte_len);
    return 0;
}

static int write_all(int fd, const uint8_t *data, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = write(fd, data + off, len - off);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return -1;
        }
        off += (size_t)n;
    }
    return 0;
}

static int read_exact(int fd, uint8_t *data, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = read(fd, data + off, len - off);
        if (n < 0) {
            if (errno == EINTR)
                continue;
            return -1;
        }
        if (n == 0)
            return -1;
        off += (size_t)n;
    }
    return 0;
}

static uint32_t get_be32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) |
           ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static uint16_t get_be16(const uint8_t *p) {
    return (uint16_t)(((uint16_t)p[0] << 8) | (uint16_t)p[1]);
}

/* Decode UTF-16BE bytes to UTF-8 and write to stdout. */
static int write_utf16be_as_utf8(const uint8_t *src, size_t byte_len, FILE *out) {
    if (byte_len == 0)
        return 0;

    uint8_t stack_buf[1024];
    size_t pos = 0;
    size_t i = 0;
    while (i + 1 < byte_len) {
        uint16_t u1 = get_be16(src + i);
        i += 2;
        uint32_t cp = u1;
        if (u1 >= 0xD800 && u1 <= 0xDBFF && i + 1 < byte_len) {
            uint16_t u2 = get_be16(src + i);
            if (u2 >= 0xDC00 && u2 <= 0xDFFF) {
                i += 2;
                cp = 0x10000 + (((uint32_t)(u1 - 0xD800) << 10) | (uint32_t)(u2 - 0xDC00));
            }
        }

        if (pos + 4 >= sizeof(stack_buf)) {
            if (fwrite(stack_buf, 1, pos, out) != pos)
                return -1;
            pos = 0;
        }

        if (cp < 0x80) {
            stack_buf[pos++] = (uint8_t)cp;
        } else if (cp < 0x800) {
            stack_buf[pos++] = (uint8_t)(0xC0 | (cp >> 6));
            stack_buf[pos++] = (uint8_t)(0x80 | (cp & 0x3F));
        } else if (cp < 0x10000) {
            stack_buf[pos++] = (uint8_t)(0xE0 | (cp >> 12));
            stack_buf[pos++] = (uint8_t)(0x80 | ((cp >> 6) & 0x3F));
            stack_buf[pos++] = (uint8_t)(0x80 | (cp & 0x3F));
        } else {
            stack_buf[pos++] = (uint8_t)(0xF0 | (cp >> 18));
            stack_buf[pos++] = (uint8_t)(0x80 | ((cp >> 12) & 0x3F));
            stack_buf[pos++] = (uint8_t)(0x80 | ((cp >> 6) & 0x3F));
            stack_buf[pos++] = (uint8_t)(0x80 | (cp & 0x3F));
        }
    }

    if (pos > 0 && fwrite(stack_buf, 1, pos, out) != pos)
        return -1;
    fputc('\n', out);
    return fflush(out) == 0 ? 0 : -1;
}

static int connect_unix(const char *path) {
    struct sockaddr_un addr;
    size_t len = strlen(path);
    if (len >= sizeof(addr.sun_path))
        return -1;

    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0)
        return -1;

    struct timeval tv = { .tv_sec = 1, .tv_usec = 0 };
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    memset(&addr, 0, sizeof(addr));
    addr.sun_family = AF_UNIX;
    memcpy(addr.sun_path, path, len + 1);

    if (connect(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

/* Connect to newest live instance socket in $XDG_RUNTIME_DIR/quickshell/by-shell/<id>. */
static int connect_shell(const char *shell_id) {
    const char *xdg = getenv("XDG_RUNTIME_DIR");
    if (!xdg || !*xdg)
        return -1;

    char dir_path[256];
    int n = snprintf(dir_path, sizeof(dir_path), "%s/quickshell/by-shell/%s", xdg, shell_id);
    if (n < 0 || (size_t)n >= sizeof(dir_path))
        return -1;

    DIR *dir = opendir(dir_path);
    if (!dir)
        return -1;

    struct cand {
        char path[256];
        time_t mtime;
    };
    struct cand cands[16];
    size_t ncands = 0;

    struct dirent *ent;
    while ((ent = readdir(dir)) != NULL) {
        if (ent->d_name[0] == '.')
            continue;
        if (ncands >= 16)
            break;

        char sock_path[256];
        int sn = snprintf(sock_path, sizeof(sock_path), "%s/%s/ipc.sock", dir_path, ent->d_name);
        if (sn < 0 || (size_t)sn >= sizeof(sock_path))
            continue;

        struct stat st;
        if (stat(sock_path, &st) != 0 || !S_ISSOCK(st.st_mode))
            continue;

        memcpy(cands[ncands].path, sock_path, (size_t)sn + 1);
        cands[ncands].mtime = st.st_mtime;
        ncands++;
    }
    closedir(dir);

    /* Try newest first (simple selection sort, at most 16 entries). */
    for (size_t i = 0; i < ncands; i++) {
        size_t best = i;
        for (size_t j = i + 1; j < ncands; j++) {
            if (cands[j].mtime > cands[best].mtime)
                best = j;
        }
        if (best != i) {
            struct cand tmp = cands[i];
            cands[i] = cands[best];
            cands[best] = tmp;
        }
        int fd = connect_unix(cands[i].path);
        if (fd >= 0)
            return fd;
    }

    return -1;
}

/* Auto-discover a live shell instance whose log.log matches config_name/shell.qml. */
static int connect_by_config(const char *config_name) {
    const char *xdg = getenv("XDG_RUNTIME_DIR");
    if (!xdg || !*xdg)
        return -1;

    char root_dir[256];
    int n = snprintf(root_dir, sizeof(root_dir), "%s/quickshell/by-shell", xdg);
    if (n < 0 || (size_t)n >= sizeof(root_dir))
        return -1;

    DIR *dir = opendir(root_dir);
    if (!dir)
        return -1;

    char needle[128];
    snprintf(needle, sizeof(needle), "/%s/shell.qml", config_name);

    struct dirent *ent;
    while ((ent = readdir(dir)) != NULL) {
        if (ent->d_name[0] == '.')
            continue;
        char sdir[256];
        int sn = snprintf(sdir, sizeof(sdir), "%s/%s", root_dir, ent->d_name);
        if (sn < 0 || (size_t)sn >= sizeof(sdir))
            continue;

        DIR *inst_dir = opendir(sdir);
        if (!inst_dir)
            continue;

        struct dirent *ient;
        while ((ient = readdir(inst_dir)) != NULL) {
            if (ient->d_name[0] == '.')
                continue;
            char log_path[320];
            int ln = snprintf(log_path, sizeof(log_path), "%s/%s/log.log", sdir, ient->d_name);
            if (ln < 0 || (size_t)ln >= sizeof(log_path))
                continue;
            FILE *fp = fopen(log_path, "r");
            if (!fp)
                continue;
            char line[512];
            int match = 0;
            for (int l = 0; l < 4 && fgets(line, sizeof(line), fp); l++) {
                if (strstr(line, needle)) {
                    match = 1;
                    break;
                }
            }
            fclose(fp);
            if (!match)
                continue;

            char sock_path[320];
            int kn = snprintf(sock_path, sizeof(sock_path), "%s/%s/ipc.sock", sdir, ient->d_name);
            if (kn < 0 || (size_t)kn >= sizeof(sock_path))
                continue;
            int fd = connect_unix(sock_path);
            if (fd >= 0) {
                closedir(inst_dir);
                closedir(dir);
                return fd;
            }
        }
        closedir(inst_dir);
    }

    closedir(dir);
    return -1;
}

static void fallback_to_qs(const char *config_name, const char *target, const char *fn,
                           int n_args, char **args) {
    size_t total = 8 + (size_t)n_args;
    char **argv = calloc(total, sizeof(char *));
    if (!argv)
        _exit(127);

    size_t k = 0;
    argv[k++] = (char *)"qs";
    argv[k++] = (char *)"-c";
    argv[k++] = (char *)config_name;
    argv[k++] = (char *)"ipc";
    argv[k++] = (char *)"call";
    argv[k++] = (char *)target;
    argv[k++] = (char *)fn;
    for (int i = 0; i < n_args; i++)
        argv[k++] = args[i];
    argv[k] = NULL;

    execvp("qs", argv);
    perror("qs-fast-ipc: fallback execvp(qs) failed");
    _exit(127);
}

int main(int argc, char **argv) {
    const char *config_name = DEFAULT_CONFIG_NAME;
    const char *shell_id = getenv("QS_SHELL_ID");
    if (!shell_id || !*shell_id)
        shell_id = DEFAULT_SHELL_ID;

    int i = 1;
    while (i < argc) {
        if (strcmp(argv[i], "-c") == 0 && i + 1 < argc) {
            config_name = argv[i + 1];
            i += 2;
        } else if (strcmp(argv[i], "--shell-id") == 0 && i + 1 < argc) {
            shell_id = argv[i + 1];
            i += 2;
        } else if (strcmp(argv[i], "ipc") == 0) {
            i++;
        } else if (strcmp(argv[i], "call") == 0) {
            i++;
            break;
        } else {
            break;
        }
    }

    if (argc - i < 2) {
        fprintf(stderr,
                "Usage: qs-fast-ipc [-c config] [--shell-id id] [ipc call] <target> <function> [args...]\n");
        return 2;
    }

    const char *target = argv[i++];
    const char *fn = argv[i++];
    int n_args = argc - i;
    char **args = argv + i;

    /* For non-default configs without an explicit shell ID, delegate directly to qs. */
    if (strcmp(config_name, DEFAULT_CONFIG_NAME) != 0 && !getenv("QS_SHELL_ID") &&
        strcmp(shell_id, DEFAULT_SHELL_ID) == 0) {
        fallback_to_qs(config_name, target, fn, n_args, args);
    }

    int fd = -1;
    if (shell_id && *shell_id)
        fd = connect_shell(shell_id);
    if (fd < 0)
        fd = connect_by_config(config_name);
    if (fd < 0)
        fallback_to_qs(config_name, target, fn, n_args, args);

    struct buf pkt = { 0 };
    if (buf_put_u8(&pkt, CMD_STRING_CALL) < 0 ||
        buf_put_qstring_utf8(&pkt, target) < 0 ||
        buf_put_qstring_utf8(&pkt, fn) < 0 ||
        buf_put_be32(&pkt, (uint32_t)n_args) < 0) {
        free(pkt.data);
        close(fd);
        fallback_to_qs(config_name, target, fn, n_args, args);
    }

    for (int a = 0; a < n_args; a++) {
        if (buf_put_qstring_utf8(&pkt, args[a]) < 0) {
            free(pkt.data);
            close(fd);
            fallback_to_qs(config_name, target, fn, n_args, args);
        }
    }

    if (write_all(fd, pkt.data, pkt.len) < 0) {
        free(pkt.data);
        close(fd);
        fallback_to_qs(config_name, target, fn, n_args, args);
    }
    free(pkt.data);

    uint8_t tag = 0;
    if (read_exact(fd, &tag, 1) < 0) {
        close(fd);
        fallback_to_qs(config_name, target, fn, n_args, args);
    }

    int rc = 0;
    switch (tag) {
    case RESP_COMPLETED: {
        uint8_t hdr[5];
        if (read_exact(fd, hdr, 5) < 0) {
            rc = 1;
            break;
        }
        uint8_t is_void = hdr[0];
        uint32_t byte_len = get_be32(hdr + 1);
        if (is_void || byte_len == 0xFFFFFFFFu || byte_len == 0) {
            if (!is_void && byte_len == 0)
                putchar('\n');
            break;
        }
        uint8_t *payload = malloc(byte_len);
        if (!payload || read_exact(fd, payload, byte_len) < 0) {
            free(payload);
            rc = 1;
            break;
        }
        if (write_utf16be_as_utf8(payload, byte_len, stdout) < 0)
            rc = 1;
        free(payload);
        break;
    }
    case RESP_NO_CURRENT_GEN:
        fprintf(stderr, "qs-fast-ipc: no current shell generation\n");
        rc = 1;
        break;
    case RESP_TARGET_NOT_FOUND:
        fprintf(stderr, "qs-fast-ipc: target '%s' not found\n", target);
        rc = 1;
        break;
    case RESP_ENTRY_NOT_FOUND:
        fprintf(stderr, "qs-fast-ipc: function '%s' not found on target '%s'\n", fn, target);
        rc = 1;
        break;
    case RESP_ARG_PARSE_FAILED:
        close(fd);
        fallback_to_qs(config_name, target, fn, n_args, args);
        break;
    default:
        close(fd);
        fallback_to_qs(config_name, target, fn, n_args, args);
        break;
    }

    close(fd);
    return rc;
}
