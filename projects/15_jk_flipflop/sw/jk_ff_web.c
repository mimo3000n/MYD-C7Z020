#define _POSIX_C_SOURCE 200809L
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include "web_ui_bundle.h"

#define AXI_BASE_ADDR   0x43C00000UL
#define AXI_MAP_SIZE    4096UL
#define HTTP_PORT       8080

#define REG_CTRL        0  /* 0x00 */
#define REG_INPUTS      1  /* 0x04 */
#define REG_STATUS      2  /* 0x08 */
#define REG_CLK_CNT     3  /* 0x0C */
#define REG_TOGGLE_CNT  4  /* 0x10 */
#define REG_DIV_INFO    5  /* 0x14 */
#define REG_VERSION     6  /* 0x18 */

static volatile uint32_t *g_regs = NULL;
static volatile sig_atomic_t g_running = 1;

static void handle_sig(int sig) {
    (void)sig;
    g_running = 0;
}

static int parse_json_int(const char *body, const char *key, int *out_val) {
    char pat[64];
    snprintf(pat, sizeof(pat), "\"%s\"", key);
    const char *p = strstr(body, pat);
    if (!p) return 0;
    p = strchr(p + strlen(pat), ':');
    if (!p) return 0;
    p++;
    while (*p == ' ' || *p == '\t' || *p == '\r' || *p == '\n') p++;
    if (strncmp(p, "true", 4) == 0)  { *out_val = 1; return 1; }
    if (strncmp(p, "false", 5) == 0) { *out_val = 0; return 1; }
    char *endp = NULL;
    long v = strtol(p, &endp, 0);
    if (endp == p) return 0;
    *out_val = (int)v;
    return 1;
}

static void send_all(int fd, const void *buf, size_t len) {
    const unsigned char *p = (const unsigned char *)buf;
    while (len > 0) {
        ssize_t n = send(fd, p, len, 0);
        if (n <= 0) break;
        p += (size_t)n;
        len -= (size_t)n;
    }
}

static void send_response(int fd, int status, const char *status_txt,
                          const char *ctype, const void *body, size_t body_len) {
    char hdr[512];
    int hlen = snprintf(hdr, sizeof(hdr),
        "HTTP/1.1 %d %s\r\n"
        "Content-Type: %s\r\n"
        "Content-Length: %zu\r\n"
        "Cache-Control: no-store\r\n"
        "Connection: close\r\n\r\n",
        status, status_txt, ctype, body_len);
    if (hlen > 0) send_all(fd, hdr, (size_t)hlen);
    if (body && body_len > 0) send_all(fd, body, body_len);
}

static int build_status_json(char *buf, size_t sz, int include_ok) {
    uint32_t ctrl = g_regs[REG_CTRL];
    uint32_t inp  = g_regs[REG_INPUTS];
    uint32_t stat = g_regs[REG_STATUS];
    uint32_t ccnt = g_regs[REG_CLK_CNT];
    uint32_t tcnt = g_regs[REG_TOGGLE_CNT];
    uint32_t dinfo = g_regs[REG_DIV_INFO];
    uint32_t ver  = g_regs[REG_VERSION];

    return snprintf(buf, sz,
        "{%s"
        "\"enable\":%u,\"speed_sel\":%u,"
        "\"j\":%u,\"k\":%u,\"preset\":%u,\"clear\":%u,\"manual_clk\":%u,"
        "\"q\":%u,\"q_n\":%u,\"q_prev\":%u,\"clk_vis\":%u,"
        "\"invalid\":%u,\"toggled\":%u,"
        "\"last_op\":%u,\"next_op\":%u,\"q_next_preview\":%u,"
        "\"event_seq\":%u,\"clk_cnt\":%u,\"toggle_cnt\":%u,"
        "\"div_cnt\":%u,\"version\":\"0x%08X\"}",
        include_ok ? "\"ok\":true," : "",
        (ctrl & 1u), ((ctrl >> 1) & 3u),
        (inp & 1u), ((inp >> 1) & 1u), ((inp >> 2) & 1u),
        ((inp >> 3) & 1u), ((inp >> 4) & 1u),
        (stat & 1u), ((stat >> 1) & 1u), ((stat >> 2) & 1u), ((stat >> 3) & 1u),
        ((stat >> 4) & 1u), ((stat >> 5) & 1u),
        ((stat >> 6) & 7u), ((stat >> 9) & 7u), ((stat >> 12) & 1u),
        ((stat >> 16) & 0xFFFFu), ccnt, tcnt,
        (dinfo & 0x0FFFFFFFu), ver);
}

static void handle_post_ctrl(const char *body) {
    uint32_t cur = g_regs[REG_CTRL];
    uint32_t enable = cur & 1u;
    uint32_t speed  = (cur >> 1) & 3u;
    uint32_t step = 0, soft_rst = 0, clr_cnt = 0;
    int v = 0;

    if (parse_json_int(body, "enable", &v))     enable   = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "speed_sel", &v))  speed    = (uint32_t)(v & 3);
    if (parse_json_int(body, "step", &v))       step     = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "soft_reset", &v)) soft_rst = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "clear_cnt", &v))  clr_cnt  = (v != 0) ? 1u : 0u;

    uint32_t val = (enable & 1u)
                 | ((speed & 3u) << 1)
                 | ((step & 1u) << 3)
                 | ((soft_rst & 1u) << 4)
                 | ((clr_cnt & 1u) << 5);
    g_regs[REG_CTRL] = val;
    __sync_synchronize();
}

static void handle_post_inputs(const char *body) {
    uint32_t cur = g_regs[REG_INPUTS];
    uint32_t j    = cur & 1u;
    uint32_t k    = (cur >> 1) & 1u;
    uint32_t pre  = (cur >> 2) & 1u;
    uint32_t clr  = (cur >> 3) & 1u;
    uint32_t mclk = (cur >> 4) & 1u;
    int v = 0;

    if (parse_json_int(body, "j", &v))          j    = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "k", &v))          k    = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "preset", &v))     pre  = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "clear", &v))      clr  = (v != 0) ? 1u : 0u;
    if (parse_json_int(body, "manual_clk", &v)) mclk = (v != 0) ? 1u : 0u;

    uint32_t val = j | (k << 1) | (pre << 2) | (clr << 3) | (mclk << 4);
    g_regs[REG_INPUTS] = val;
    __sync_synchronize();
}

static void handle_client(int cfd) {
    struct timeval tv = { .tv_sec = 0, .tv_usec = 100000 }; /* 100 ms */
    setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
    setsockopt(cfd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

    char buf[8192];
    size_t total = 0;
    size_t header_end = 0;
    size_t content_len = 0;

    while (total < sizeof(buf) - 1) {
        ssize_t n = recv(cfd, buf + total, sizeof(buf) - 1 - total, 0);
        if (n <= 0) break;
        total += (size_t)n;
        buf[total] = '\0';

        if (!header_end) {
            char *eoh = strstr(buf, "\r\n\r\n");
            if (eoh) {
                header_end = (size_t)(eoh - buf) + 4;
                char *cl = strstr(buf, "Content-Length:");
                if (!cl) cl = strstr(buf, "content-length:");
                if (cl) content_len = (size_t)strtoul(cl + 15, NULL, 10);
            }
        }
        if (header_end && total >= header_end + content_len) break;
    }

    if (total == 0) return;

    char method[16] = {0}, path[256] = {0};
    if (sscanf(buf, "%15s %255s", method, path) != 2) return;

    /* Query-String (?v=...) fuer Routing abschneiden */
    char *qmark = strchr(path, '?');
    if (qmark) *qmark = '\0';

    const char *body = header_end ? (buf + header_end) : "";
    char json[1024];

    if (strcmp(method, "GET") == 0) {
        if (strcmp(path, "/") == 0 || strcmp(path, "/index.html") == 0) {
            send_response(cfd, 200, "OK", "text/html; charset=utf-8", ui_index_html, ui_index_html_len);
        } else if (strcmp(path, "/style.css") == 0) {
            send_response(cfd, 200, "OK", "text/css; charset=utf-8", ui_style_css, ui_style_css_len);
        } else if (strcmp(path, "/dashboard.js") == 0) {
            send_response(cfd, 200, "OK", "application/javascript; charset=utf-8", ui_dashboard_js, ui_dashboard_js_len);
        } else if (strcmp(path, "/api/status") == 0) {
            int n = build_status_json(json, sizeof(json), 0);
            send_response(cfd, 200, "OK", "application/json", json, (size_t)n);
        } else {
            const char *nf = "{\"error\":\"not_found\"}";
            send_response(cfd, 404, "Not Found", "application/json", nf, strlen(nf));
        }
    } else if (strcmp(method, "POST") == 0) {
        if (strcmp(path, "/api/ctrl") == 0) {
            handle_post_ctrl(body);
            int n = build_status_json(json, sizeof(json), 1);
            send_response(cfd, 200, "OK", "application/json", json, (size_t)n);
        } else if (strcmp(path, "/api/inputs") == 0) {
            handle_post_inputs(body);
            int n = build_status_json(json, sizeof(json), 1);
            send_response(cfd, 200, "OK", "application/json", json, (size_t)n);
        } else {
            const char *nf = "{\"error\":\"not_found\"}";
            send_response(cfd, 404, "Not Found", "application/json", nf, strlen(nf));
        }
    } else {
        const char *ma = "{\"error\":\"method_not_allowed\"}";
        send_response(cfd, 405, "Method Not Allowed", "application/json", ma, strlen(ma));
    }
}

int main(void) {
    signal(SIGPIPE, SIG_IGN);
    signal(SIGINT,  handle_sig);
    signal(SIGTERM, handle_sig);

    int mem_fd = open("/dev/mem", O_RDWR | O_SYNC);
    if (mem_fd < 0) {
        perror("open(/dev/mem)");
        return 1;
    }

    void *map = mmap(NULL, AXI_MAP_SIZE, PROT_READ | PROT_WRITE, MAP_SHARED, mem_fd, AXI_BASE_ADDR);
    close(mem_fd);
    if (map == MAP_FAILED) {
        perror("mmap(0x43C00000)");
        return 1;
    }
    g_regs = (volatile uint32_t *)map;

    int sfd = socket(AF_INET, SOCK_STREAM, 0);
    if (sfd < 0) {
        perror("socket");
        return 1;
    }

    int opt = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = INADDR_ANY;
    addr.sin_port = htons(HTTP_PORT);

    if (bind(sfd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        perror("bind(:8080)");
        close(sfd);
        return 1;
    }

    if (listen(sfd, 16) < 0) {
        perror("listen");
        close(sfd);
        return 1;
    }

    printf("jk_ff_web listening on :%d (HW_VERSION=0x%08X)\n", HTTP_PORT, g_regs[REG_VERSION]);
    fflush(stdout);

    while (g_running) {
        int cfd = accept(sfd, NULL, NULL);
        if (cfd < 0) {
            if (errno == EINTR) continue;
            break;
        }
        handle_client(cfd);
        close(cfd);
    }

    close(sfd);
    munmap((void *)g_regs, AXI_MAP_SIZE);
    return 0;
}
