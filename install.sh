#!/bin/bash
# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Free for noncommercial use: https://polyformproject.org/licenses/noncommercial/1.0.0
# Installs vinylstream: sound card -> MP3 -> http://<pi-ip>:8000/stream
# Run with: sudo bash install.sh
# New SD card: put this file on the boot partition (bootfs) as vendor-data and
# cloud-init runs it automatically on first boot.
set -euo pipefail

fail() { echo "ERROR: $*" >&2; exit 1; }
[ "$(id -u)" = 0 ] || fail "run with: sudo bash install.sh"

echo "== 1/4 Installing compiler and libraries (takes a few minutes)"
export DEBIAN_FRONTEND=noninteractive
# On first boot the network and clock may be late, so keep trying for up to 10 minutes.
for attempt in $(seq 30); do
    apt-get update -o APT::Update::Error-Mode=any && break
    echo "Could not fetch the package list (attempt $attempt of 30), retrying in 20 s"
    sleep 20
done
apt-get install -y --no-install-recommends -o DPkg::Lock::Timeout=600 avahi-daemon whiptail gcc libc6-dev libasound2-dev libmp3lame-dev

echo "== 2/4 Compiling"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/vinylstream.c" <<'SOURCE'
/*
 * Copyright (c) 2026 Arrtoid
 * SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
 *
 * vinylstream: reads audio from the USB sound card, encodes it to MP3 and
 * serves it at http://<ip>:8000/stream
 *
 * Everything runs in one thread: read a block of audio, encode it, send it to
 * the listeners. While the sound card is missing, silence is sent so players
 * stay connected, and the card is retried every other second.
 *
 * GET /status returns JSON for Home Assistant. Settings are read from the
 * environment: BITRATE, CARD, LEVEL and GAIN, see vinyl-setup.
 */
#define _GNU_SOURCE
#include <alsa/asoundlib.h>
#include <arpa/inet.h>
#include <errno.h>
#include <lame/lame.h>
#include <math.h>
#include <netinet/in.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

#define PORT        8000
#define RATE        48000
#define LAME_SPEED  7                   /* 0 = slowest, 9 = fastest */
#define BLOCK       2304                /* audio frames per pass, 48 ms */
#define RING        (512 * 960)         /* about 12 s at 320 kbit/s */
#define BURST       (64 * mp3_frame)    /* about 1.5 s sent at once to a new listener */
#define MAX_CLIENTS 16
#define TIMEOUT     30                  /* s without progress before disconnecting */
#define RETRY       2                   /* s between attempts to open the card */
#define MUSIC_START 63                  /* loud blocks (3 s) before a record counts as playing */
#define MUSIC_STOP  30                  /* s without music before it counts as stopped */
#define MAX_GAIN    12                  /* dB */

struct client {
    int fd;                             /* -1 = free slot */
    int streaming;                      /* 0 = waiting for the HTTP request */
    uint64_t pos;                       /* next byte to send */
    time_t progress;                    /* last time anything happened */
    size_t len;
    char req[4096];
};

static struct client clients[MAX_CLIENTS];
static unsigned char ring[RING];
static uint64_t head;                   /* total number of encoded bytes */
static snd_pcm_t *pcm;

static int kbps = 320;
static int mp3_frame;                   /* bytes, exact at 48 kHz */
static const char *card_id = "auto";    /* ALSA card id, or "auto" */
static double threshold = -45;          /* dBFS, louder than this is music */
static double level = -99;              /* dBFS, smoothed */
static int playing;
static int gain = 256;                  /* volume, 256 = unchanged */
static int clipping;                    /* 1 = the sound is distorted */

static time_t now(void)
{
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return t.tv_sec;
}

static void die(const char *what)
{
    perror(what);
    exit(1);
}

/* ---- Sound card ---- */

/* The configured card, or the first one that can record. The Pi Zero has no
 * input of its own, so that is always the USB sound card. */
static int find_card(char *name, size_t size)
{
    int card = -1;
    while (snd_card_next(&card) == 0 && card >= 0) {
        snd_ctl_t *ctl;
        snd_pcm_info_t *info;
        snd_ctl_card_info_t *cinfo;
        int dev = -1;

        snprintf(name, size, "hw:%d", card);
        if (snd_ctl_open(&ctl, name, 0) < 0)
            continue;
        snd_ctl_card_info_alloca(&cinfo);
        if (strcmp(card_id, "auto") &&
            (snd_ctl_card_info(ctl, cinfo) < 0 ||
             strcmp(card_id, snd_ctl_card_info_get_id(cinfo)))) {
            snd_ctl_close(ctl);
            continue;
        }
        snd_pcm_info_alloca(&info);
        while (snd_ctl_pcm_next_device(ctl, &dev) == 0 && dev >= 0) {
            snd_pcm_info_set_device(info, dev);
            snd_pcm_info_set_subdevice(info, 0);
            snd_pcm_info_set_stream(info, SND_PCM_STREAM_CAPTURE);
            if (snd_ctl_pcm_info(ctl, info) == 0) {
                snprintf(name, size, "plughw:%d,%d", card, dev);
                snd_ctl_close(ctl);
                return 0;
            }
        }
        snd_ctl_close(ctl);
    }
    return -ENODEV;
}

static void open_card(void)
{
    static int last_err;
    char name[32];
    int err = find_card(name, sizeof name);

    if (err == 0)
        err = snd_pcm_open(&pcm, name, SND_PCM_STREAM_CAPTURE, SND_PCM_NONBLOCK);
    if (err == 0) {
        err = snd_pcm_set_params(pcm, SND_PCM_FORMAT_S16, SND_PCM_ACCESS_RW_INTERLEAVED,
                                 2, RATE, 1, 500000);
        if (err == 0)
            err = snd_pcm_start(pcm);
        if (err < 0)
            snd_pcm_close(pcm);
    }
    if (err < 0) {
        pcm = NULL;
        if (err != last_err)
            printf("Waiting for sound card: %s\n", snd_strerror(err));
    } else {
        printf("Sound card opened: %s\n", name);
    }
    last_err = err;
}

/* Reads a whole block. Returns 0, or -1 if the card went away. */
static int read_block(short *buf)
{
    snd_pcm_sframes_t got = 0;
    int recoveries = 0;

    while (got < BLOCK) {
        snd_pcm_sframes_t n = snd_pcm_readi(pcm, buf + got * 2, BLOCK - got);
        if (n == -EAGAIN || n == 0) {
            n = snd_pcm_wait(pcm, 1000);
            if (n > 0)
                continue;
            if (n == 0)
                n = -EIO;               /* no audio for a second */
        }
        if (n > 0) {
            got += n;
            continue;
        }
        if (n == -EPIPE && recoveries++ < 3) {
            printf("Did not read the audio in time, continuing\n");
            if (snd_pcm_prepare(pcm) == 0 && snd_pcm_start(pcm) == 0)
                continue;
        }
        printf("Lost the sound card: %s\n", snd_strerror((int)n));
        snd_pcm_close(pcm);
        pcm = NULL;
        return -1;
    }
    return 0;
}

/* Fills buf with audio, or with silence at the right pace if there is no card. */
static void get_audio(short *buf)
{
    static struct timespec next;
    static time_t retry_at;

    if (!pcm && now() >= retry_at) {
        open_card();
        retry_at = now() + RETRY;
    }
    if (pcm && read_block(buf) == 0) {
        next.tv_sec = 0;
        return;
    }
    memset(buf, 0, BLOCK * 2 * sizeof *buf);
    if (next.tv_sec == 0)
        clock_gettime(CLOCK_MONOTONIC, &next);
    next.tv_nsec += BLOCK * 1000000000LL / RATE;
    if (next.tv_nsec >= 1000000000L) {
        next.tv_nsec -= 1000000000L;
        next.tv_sec++;
    }
    while (clock_nanosleep(CLOCK_MONOTONIC, TIMER_ABSTIME, &next, NULL) == EINTR)
        ;
}

/* Decides whether a record is playing. Loud blocks count up and quiet ones
 * down, so single clicks and a run-out groove do not count as music. */
static void detect_music(const short *buf)
{
    static double power;
    static int score;
    static time_t last_music;
    double sum[2] = {0}, sq[2] = {0}, p = 0;

    for (int i = 0; i < BLOCK * 2; i++) {
        sum[i & 1] += buf[i];
        sq[i & 1] += (double)buf[i] * buf[i];
    }
    for (int ch = 0; ch < 2; ch++) {    /* power without the DC offset */
        double mean = sum[ch] / BLOCK;
        p += (sq[ch] / BLOCK - mean * mean) / 2 / (32768.0 * 32768.0);
    }
    power += (p - power) / 20;          /* about 1 s */
    level = 10 * log10(power + 1.3e-10);

    if (10 * log10(p + 1.3e-10) > threshold)
        score += score < MUSIC_START;
    else
        score -= score > 0;
    if (score == MUSIC_START && !playing) {
        playing = 1;
        printf("Record playing\n");
    }
    if (score > MUSIC_START / 2)
        last_music = now();
    if (playing && now() - last_music > MUSIC_STOP) {
        playing = 0;
        printf("Record stopped\n");
    }
}

/* Raises the volume and notices when it becomes too loud. Every block that hits
 * the maximum counts up and time counts down, so single clicks do not matter.
 * The warning stays for up to a minute, long enough to be seen in the menu. */
static void apply_gain(short *buf)
{
    static int score;
    int clipped = 0;

    for (int i = 0; i < BLOCK * 2; i++) {
        int v = buf[i] * gain / 256;
        if (v >= 32767 || v <= -32768) {
            v = v > 0 ? 32767 : -32768;
            clipped = 1;
        }
        buf[i] = v;
    }
    score += clipped ? 20 : -1;
    if (score < 0)
        score = 0;
    if (score > 60 * RATE / BLOCK)
        score = 60 * RATE / BLOCK;
    if (score > 60)
        clipping = 1;
    else if (score == 0)
        clipping = 0;
}

/* ---- MP3 ---- */

static lame_t open_encoder(void)
{
    lame_t l = lame_init();
    if (!l)
        die("lame_init");
    lame_set_num_channels(l, 2);
    lame_set_in_samplerate(l, RATE);
    lame_set_out_samplerate(l, RATE);
    lame_set_brate(l, kbps);
    lame_set_quality(l, LAME_SPEED);
    lame_set_bWriteVbrTag(l, 0);
    lame_set_disable_reservoir(l, 1);   /* every MP3 frame stands alone */
    if (lame_init_params(l) < 0) {
        fprintf(stderr, "lame_init_params failed\n");
        exit(1);
    }
    return l;
}

static void encode(lame_t l, short *pcmbuf)
{
    unsigned char out[BLOCK * 5 / 4 + 7200];
    int n = lame_encode_buffer_interleaved(l, pcmbuf, BLOCK, out, sizeof out);

    if (n < 0) {
        fprintf(stderr, "MP3 encoding failed: %d\n", n);
        exit(1);                        /* systemd restarts us */
    }
    for (int i = 0; i < n; i++)
        ring[head++ % RING] = out[i];
}

/* ---- HTTP ---- */

static int open_listener(void)
{
    int one = 1, sndbuf = 128 * 1024;
    struct sockaddr_in a = { .sin_family = AF_INET, .sin_port = htons(PORT) };
    int fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK | SOCK_CLOEXEC, 0);

    if (fd < 0)
        die("socket");
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof one);
    setsockopt(fd, SOL_SOCKET, SO_SNDBUF, &sndbuf, sizeof sndbuf);
    if (bind(fd, (struct sockaddr *)&a, sizeof a) < 0)
        die("Cannot use port 8000");
    if (listen(fd, 16) < 0)
        die("listen");
    return fd;
}

static void drop(struct client *c)
{
    if (c->streaming)
        printf("Listener disconnected\n");
    close(c->fd);
    c->fd = -1;
}

static void accept_clients(int lfd)
{
    struct sockaddr_in a;
    socklen_t alen = sizeof a;
    int fd;

    while ((fd = accept4(lfd, (struct sockaddr *)&a, &alen,
                         SOCK_NONBLOCK | SOCK_CLOEXEC)) >= 0) {
        struct client *c = clients;
        while (c < clients + MAX_CLIENTS && c->fd >= 0)
            c++;
        if (c == clients + MAX_CLIENTS) {
            close(fd);
        } else {
            c->fd = fd;
            c->streaming = 0;
            c->len = 0;
            c->progress = now();
        }
        alen = sizeof a;
    }
}

static void send_status(struct client *c)
{
    char body[128], reply[256];
    int listeners = 0;

    for (int i = 0; i < MAX_CLIENTS; i++)
        listeners += clients[i].fd >= 0 && clients[i].streaming;
    snprintf(body, sizeof body,
             "{\"playing\":%s,\"sound_card\":%s,\"listeners\":%d,\"level_db\":%.1f,"
             "\"clipping\":%s}\n",
             playing ? "true" : "false", pcm ? "true" : "false", listeners, level,
             clipping ? "true" : "false");
    int n = snprintf(reply, sizeof reply,
                     "HTTP/1.0 200 OK\r\nContent-Type: application/json\r\n"
                     "Content-Length: %zu\r\nCache-Control: no-store\r\n"
                     "Connection: close\r\n\r\n%s", strlen(body), body);
    if (send(c->fd, reply, n, MSG_NOSIGNAL) != n)
        printf("Could not send the status\n");
}

static void read_request(struct client *c)
{
    static const char ok[] = "HTTP/1.0 200 OK\r\nContent-Type: audio/mpeg\r\n"
                             "icy-name: Vinyl\r\nCache-Control: no-cache, no-store\r\n"
                             "Connection: close\r\n\r\n";
    static const char missing[] = "HTTP/1.0 404 Not Found\r\nContent-Length: 0\r\n"
                                  "Connection: close\r\n\r\n";
    ssize_t n = recv(c->fd, c->req + c->len, sizeof c->req - 1 - c->len, 0);

    if (n < 0 && (errno == EAGAIN || errno == EINTR))
        return;
    if (n <= 0) {
        drop(c);
        return;
    }
    c->len += n;
    c->req[c->len] = 0;
    if (!strstr(c->req, "\r\n\r\n")) {
        if (c->len == sizeof c->req - 1)
            drop(c);
        return;
    }

    if (!strncmp(c->req, "GET /status", 11) && strchr(" ?", c->req[11])) {
        send_status(c);
        drop(c);
        return;
    }

    int is_get = !strncmp(c->req, "GET /stream", 11) && strchr(" ?", c->req[11]);
    int is_head = !strncmp(c->req, "HEAD /stream", 12) && strchr(" ?", c->req[12]);
    const char *reply = is_get || is_head ? ok : missing;

    if (send(c->fd, reply, strlen(reply), MSG_NOSIGNAL) != (ssize_t)strlen(reply) || !is_get) {
        drop(c);
        return;
    }
    c->streaming = 1;
    c->pos = head > BURST ? head - BURST : 0;
    c->pos -= c->pos % mp3_frame;       /* start on a whole MP3 frame */
    printf("New listener\n");
}

static void send_audio(struct client *c)
{
    /* If the listener has fallen too far behind, skip whole MP3 frames. */
    if (head - c->pos > RING)
        c->pos += (head - c->pos - BURST) / mp3_frame * mp3_frame;

    while (c->pos < head) {
        size_t off = c->pos % RING;
        size_t len = head - c->pos;
        if (len > RING - off)
            len = RING - off;
        ssize_t n = send(c->fd, ring + off, len, MSG_NOSIGNAL);
        if (n < 0) {
            if (errno != EAGAIN && errno != EINTR)
                drop(c);
            return;
        }
        c->pos += n;
        c->progress = now();
    }
}

static void read_settings(void)
{
    const char *v;

    if ((v = getenv("BITRATE")) && *v)
        kbps = atoi(v);
    if ((v = getenv("CARD")) && *v)
        card_id = v;
    if ((v = getenv("LEVEL")) && *v)
        threshold = atof(v);
    if ((v = getenv("GAIN")) && *v) {
        int db = atoi(v);
        if (db < 0 || db > MAX_GAIN) {
            fprintf(stderr, "Unsupported GAIN, using 0\n");
            db = 0;
        }
        gain = lrint(256 * pow(10, db / 20.0));
    }
    if (kbps != 128 && kbps != 192 && kbps != 256 && kbps != 320) {
        fprintf(stderr, "Unsupported BITRATE, using 320\n");
        kbps = 320;
    }
    mp3_frame = 144 * kbps * 1000 / RATE;
}

int main(void)
{
    static short audio[BLOCK * 2];

    setvbuf(stdout, NULL, _IOLBF, 0);
    for (int i = 0; i < MAX_CLIENTS; i++)
        clients[i].fd = -1;

    read_settings();
    int lfd = open_listener();
    lame_t encoder = open_encoder();

    for (;;) {
        get_audio(audio);
        detect_music(audio);            /* before the gain, so LEVEL stays valid */
        apply_gain(audio);
        encode(encoder, audio);
        accept_clients(lfd);
        for (struct client *c = clients; c < clients + MAX_CLIENTS; c++) {
            if (c->fd >= 0 && !c->streaming)
                read_request(c);
            if (c->fd >= 0 && c->streaming)
                send_audio(c);
            if (c->fd >= 0 && now() - c->progress > TIMEOUT)
                drop(c);
        }
    }
}
SOURCE
gcc -O2 -Wall -o "$tmp/vinylstream" "$tmp/vinylstream.c" -lasound -lmp3lame -lm

echo "== 3/4 Checking that port 8000 and the sound card are free"
pids=$(ss -Hltnp 'sport = :8000' | grep -o 'pid=[0-9]*' | cut -d= -f2 || true)
for fd in /proc/[0-9]*/fd/*; do
    case $(readlink "$fd" || true) in
    /dev/snd/pcm*c) pid=${fd#/proc/}; pids+=" ${pid%%/*}" ;;
    esac
done
for pid in $pids; do
    name=$(ps -o comm= -p "$pid" || true)
    case $name in ""|vinylstream) continue ;; esac
    unit=$(ps -o unit= -p "$pid" || true)
    fail "$name (pid $pid, service $unit) already uses port 8000 or the sound card.
Stop it, for example with: sudo systemctl disable --now $unit
Then run this script again."
done

echo "== 4/4 Installing and starting the service"
install -m 755 "$tmp/vinylstream" /usr/local/bin/vinylstream.new
mv /usr/local/bin/vinylstream.new /usr/local/bin/vinylstream
cat > /usr/local/bin/vinyl-setup <<'SETUP'
#!/bin/bash
# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Settings menu for vinylstream. Run with: sudo vinyl-setup
set -u
conf=/etc/vinylstream.conf

[ "$(id -u)" = 0 ] || { echo "Run with: sudo vinyl-setup" >&2; exit 1; }

BITRATE=320 CARD=auto LEVEL=-45 GAIN=0
# shellcheck source=/dev/null
[ -f "$conf" ] && . "$conf"

menu() { whiptail --title "Vinyl Streamer" --notags "$@" 3>&1 1>&2 2>&3; }

status() {
    local reply
    exec 3<>/dev/tcp/127.0.0.1/8000 || return
    printf 'GET /status HTTP/1.0\r\n\r\n' >&3
    reply=$(timeout 3 cat <&3)
    exec 3>&-
    echo "${reply##*$'\n\r\n'}"
} 2>/dev/null

# The status as plain text.
describe() {
    local playing=no card="NOT FOUND, check the USB cable" distortion=no
    local listeners='"listeners":([0-9]+)' level='"level_db":(-?[0-9.]+)'
    if [[ $1 != *'"playing":'* ]]; then
        echo "The program does not answer. Wait a few seconds and refresh."
        echo "If it stays like this, see: journalctl -u vinylstream -n 20"
        return
    fi
    [[ $1 == *'"playing":true'* ]] && playing=yes
    [[ $1 == *'"sound_card":true'* ]] && card=connected
    [[ $1 == *'"clipping":true'* ]] && distortion="YES, choose a lower volume"
    echo "Record playing:   $playing"
    echo "Sound card:       $card"
    [[ $1 =~ $listeners ]] && echo "Listeners:        ${BASH_REMATCH[1]}"
    [[ $1 =~ $level ]] && echo "Level:            ${BASH_REMATCH[1]} dB"
    echo "Distortion:       $distortion"
}

save() {
    printf 'BITRATE=%s\nCARD=%s\nLEVEL=%s\nGAIN=%s\n' "$BITRATE" "$CARD" "$LEVEL" "$GAIN" > "$conf"
    systemctl restart vinylstream
}

while true; do
    choice=$(menu --cancel-button "Exit" --menu "$(describe "$(status)")" 19 76 5 \
        refresh "Refresh the status" \
        bitrate "Bitrate:          $BITRATE kbit/s" \
        volume  "Volume:           +$GAIN dB" \
        card    "Sound card:       $CARD" \
        level   "Record detection: louder than $LEVEL dB") || exit 0
    case $choice in
    bitrate)
        new=$(menu --default-item "$BITRATE" --menu "Bitrate. Lower it if the Pi or the Wi-Fi cannot keep up." 14 76 4 \
            320 "320 kbit/s (best sound)" 256 "256 kbit/s" 192 "192 kbit/s" 128 "128 kbit/s") || continue
        BITRATE=$new ;;
    volume)
        new=$(menu --default-item "$GAIN" --menu "Raise the volume if records sound quieter than other music.

WARNING: too much makes loud passages distort. Go up one step at a time, play a loud record and check Distortion in the status.

The stream restarts, so you may have to start it again in Music Assistant." 22 76 7 \
            0 " 0 dB (unchanged)" 2 "+2 dB" 4 "+4 dB" 6 "+6 dB" 8 "+8 dB" 10 "+10 dB" 12 "+12 dB") || continue
        GAIN=$new ;;
    card)
        cards=(auto "Automatic (first card with an input)")
        for id in /proc/asound/card[0-9]*/id; do
            compgen -G "${id%/id}/pcm*c" >/dev/null && cards+=("$(cat "$id")" "$(cat "$id")")
        done
        new=$(menu --default-item "$CARD" --menu "Sound card" 14 76 5 "${cards[@]}") || continue
        CARD=$new ;;
    level)
        new=$(menu --inputbox "A record counts as playing above this level, in dB (-90 to 0).
Compare Level in the status with the needle up and with music playing, and pick a value in between." 12 76 -- "$LEVEL") || continue
        if ! [[ $new =~ ^-[0-9]{1,2}$|^0$ ]]; then
            whiptail --msgbox "Enter a whole number from -90 to 0, for example -45." 8 60
            continue
        fi
        LEVEL=$new ;;
    *) continue ;;
    esac
    save
    sleep 2
done
SETUP
chmod 755 /usr/local/bin/vinyl-setup
cat > /etc/update-motd.d/50-vinylstream <<'MOTD'
#!/bin/bash
# SPDX-FileCopyrightText: 2026 Arrtoid
# SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
# Shown at every login: where the stream is and whether it works.
status() {
    exec 3<>/dev/tcp/127.0.0.1/8000 || return
    printf 'GET /status HTTP/1.0\r\n\r\n' >&3
    timeout 2 cat <&3
} 2>/dev/null

reply=$(status)
service="NOT RUNNING, see: journalctl -u vinylstream -n 20"
card="unknown"
case $reply in *'"sound_card":'*) service="running" ;; esac
case $reply in
*'"sound_card":true'*) card="connected" ;;
*'"sound_card":false'*) card="NOT FOUND, check the USB cable" ;;
esac

cat <<TEXT

  Vinyl Streamer
    Stream:      http://$(hostname -I | cut -d' ' -f1):8000/stream
    Service:     $service
    Sound card:  $card
    Settings:    sudo vinyl-setup
    Project:     https://github.com/Arrtoid/Vinyl-Streamer

TEXT
MOTD
chmod 755 /etc/update-motd.d/50-vinylstream
cat > /etc/systemd/system/vinylstream.service <<'UNIT'
[Unit]
Description=Vinyl Streamer (http://<ip>:8000/stream)
StartLimitIntervalSec=0

[Service]
EnvironmentFile=-/etc/vinylstream.conf
ExecStart=/usr/local/bin/vinylstream
Restart=always
RestartSec=2
Nice=-10
DynamicUser=yes
SupplementaryGroups=audio

[Install]
WantedBy=multi-user.target
UNIT
# Lets Home Assistant find the Pi. The id is the MAC address, so that the Pi is
# recognised even if its IP address changes.
id=$(cat /sys/class/net/wlan0/address /sys/class/net/eth0/address 2>/dev/null | head -n 1 || true)
cat > /etc/avahi/services/vinylstream.service <<AVAHI
<?xml version="1.0" standalone="no"?>
<!DOCTYPE service-group SYSTEM "avahi-service.dtd">
<service-group>
  <name replace-wildcards="yes">Vinyl Streamer on %h</name>
  <service protocol="ipv4">
    <type>_vinylstream._tcp</type>
    <port>8000</port>
    <txt-record>id=$id</txt-record>
  </service>
</service-group>
AVAHI
systemctl daemon-reload
systemctl enable vinylstream.service
systemctl restart vinylstream.service

sleep 5
if ! systemctl is-active --quiet vinylstream.service; then
    journalctl -u vinylstream.service -n 20 --no-pager
    fail "the service did not start, see the log above"
fi
echo
echo "DONE. You will see this every time you log in:"
/etc/update-motd.d/50-vinylstream
