#pragma once

#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <time.h>
#include <unistd.h>
#include <notify.h>
#include <dispatch/dispatch.h>

// A fresh, per-user heartbeat is a display hint only. It cannot issue commands.
// The widget needs no App Group or filesystem access to the recovery journal.
#define LD_LIVE_SECONDS 6ULL
static inline int LDLiveToken(void) {
    static int token = -1;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        char name[100];
        snprintf(name, sizeof name, "user.uid.%u.io.github.wycheng-aq.LidDesk.session.v1", getuid());
        if (notify_register_check(name, &token) != NOTIFY_STATUS_OK)
            token = -1;
    });
    return token;
}

static inline bool LDHeartbeatFresh(uint64_t now, uint64_t stamp) {
    return stamp > 0 && stamp <= now && now - stamp < LD_LIVE_SECONDS * NSEC_PER_SEC;
}

static inline bool LDControlIsOn(void) {
    int token = LDLiveToken();
    uint64_t stamp = 0;
    return token >= 0 && notify_get_state(token, &stamp) == NOTIFY_STATUS_OK &&
           LDHeartbeatFresh(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW), stamp);
}

static inline bool LDReadMatches(bool active, uint64_t changed, bool reported, uint64_t readAt, uint64_t now) {
    return changed && active == reported && changed <= readAt && readAt <= now;
}

#ifndef LD_WIDGET
static inline void LDControlPublish(bool on) {
    int token = LDLiveToken();
    if (token >= 0)
        notify_set_state(token, on ? clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW) : 0);
}
#ifdef LD_TEST
static inline void LDReloadControl(void) {}
#else
void LDReloadControl(void);
void LDRefreshControls(void);
#endif
#endif
