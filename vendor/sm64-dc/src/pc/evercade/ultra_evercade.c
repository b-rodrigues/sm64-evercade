#include <stdio.h>
#include <time.h>
#include <string.h>
#include "lib/src/libultra_internal.h"
#include "macros.h"

#undef CONT_C
#undef CONT_B
#undef CONT_A
#undef CONT_START
#undef CONT_DPAD_UP
#undef CONT_DPAD_DOWN
#undef CONT_DPAD_LEFT
#undef CONT_DPAD_RIGHT
#undef CONT_Z
#undef CONT_Y
#undef CONT_X
#undef CONT_D
#undef CONT_DPAD2_UP
#undef CONT_DPAD2_DOWN
#undef CONT_DPAD2_LEFT
#undef CONT_DPAD2_RIGHT

extern OSMgrArgs piMgrArgs;

u64 osClockRate = 62500000;
void n64_memcpy(void* dst, const void* src, size_t size);

s32 osPiStartDma(UNUSED OSIoMesg *mb, UNUSED s32 priority, UNUSED s32 direction,
                 uintptr_t devAddr, void *vAddr, size_t nbytes,
                 UNUSED OSMesgQueue *mq) {
    n64_memcpy(vAddr, (const void *) devAddr, nbytes);
    return 0;
}

void osCreateMesgQueue(OSMesgQueue *mq, OSMesg *msgBuf, s32 count) {
    mq->validCount = 0;
    mq->first = 0;
    mq->msgCount = count;
    mq->msg = msgBuf;
    return;
}

void osSetEventMesg(UNUSED OSEvent e, UNUSED OSMesgQueue *mq, UNUSED OSMesg msg) {
}
s32 osJamMesg(UNUSED OSMesgQueue *mq, UNUSED OSMesg msg, UNUSED s32 flag) {
    return 0;
}
s32 osSendMesg(UNUSED OSMesgQueue *mq, UNUSED OSMesg msg, UNUSED s32 flag) {
#ifdef VERSION_EU
    s32 index;
    if (mq->validCount >= mq->msgCount) {
        return -1;
    }
    index = (mq->first + mq->validCount) % mq->msgCount;
    mq->msg[index] = msg;
    mq->validCount++;
#endif
    return 0;
}
s32 osRecvMesg(UNUSED OSMesgQueue *mq, UNUSED OSMesg *msg, UNUSED s32 flag) {
#if VERSION_EU
    if (mq->validCount == 0) {
        return -1;
    }
    if (msg != NULL) {
        *msg = *(mq->first + mq->msg);
    }
    mq->first = (mq->first + 1) % mq->msgCount;
    mq->validCount--;
#endif
    return 0;
}

uintptr_t osVirtualToPhysical(void *addr) {
    return (uintptr_t) addr;
}

void osCreateViManager(UNUSED OSPri pri) {
}
void osViSetMode(UNUSED OSViMode *mode) {
}
void osViSetEvent(UNUSED OSMesgQueue *mq, UNUSED OSMesg msg, UNUSED u32 retraceCount) {
}
void osViBlack(UNUSED u8 active) {
}
void osViSetSpecialFeatures(UNUSED u32 func) {
}
void osViSwapBuffer(UNUSED void *vaddr) {
}

#if defined(TARGET_PSP)
#include <psprtc.h>
OSTime osGetTime(void) {
    unsigned long long int temp;
    sceRtcGetCurrentTick(&temp);
    return (unsigned int) (temp);
}
#else 
OSTime osGetTime(void) {
    return 0;
}
#endif

/* Real wall-clock microseconds, independent of framerate. Used to sync the
   credits->cake transition to the (frame-independent) music: a frame counter
   drifts when we run faster than the N64's credits framerate. Stubbed off-DC. */
#ifdef TARGET_DC
#include <arch/timer.h>
u64 pc_realtime_us(void) { return timer_us_gettime64(); }
#else
u64 pc_realtime_us(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (u64) ts.tv_sec * 1000000u + ts.tv_nsec / 1000u;
}
#endif

void osWritebackDCacheAll(void) {
}

void osWritebackDCache(UNUSED void *a, UNUSED size_t b) {
}

void osInvalDCache(UNUSED void *a, UNUSED size_t b) {
}

u32 osGetCount(void) {
    static u32 counter;
    return counter++;
}

s32 osAiSetFrequency(u32 freq) {
    u32 a1;
    s32 a2;
    u32 D_8033491C;

#ifdef VERSION_EU
    D_8033491C = 0x02E6025C;
#else
    D_8033491C = 0x02E6D354;
#endif

    a1 = D_8033491C / (float) freq + .5f;

    if (a1 < 0x84) {
        return -1;
    }

    a2 = (a1 / 66) & 0xff;
    if (a2 > 16) {
        a2 = 16;
    }

    return D_8033491C / (s32) a1;
}

#include <stdlib.h>
#include <time.h>

/* Save data lives in a plain 512-byte EEPROM image in the working directory,
 * or at $SM64_SAVE_PATH. The Dreamcast build stored the same 512 bytes inside
 * a VMU package; the game only ever sees the 512 bytes. */
#define EEPROM_BYTES 512

static unsigned char eeprom_image[EEPROM_BYTES];
static int eeprom_loaded = 0;

static const char *eeprom_path(void) {
    const char *p = getenv("SM64_SAVE_PATH");
    return (p && *p) ? p : "sm64_save_file.bin";
}

static void eeprom_load(void) {
    if (eeprom_loaded) {
        return;
    }
    eeprom_loaded = 1;
    memset(eeprom_image, 0, sizeof(eeprom_image));
    FILE *f = fopen(eeprom_path(), "rb");
    if (f) {
        if (fread(eeprom_image, 1, EEPROM_BYTES, f) != EEPROM_BYTES) {
            memset(eeprom_image, 0, sizeof(eeprom_image));
        }
        fclose(f);
    }
}

static void eeprom_store(void) {
    FILE *f = fopen(eeprom_path(), "wb");
    if (f) {
        fwrite(eeprom_image, 1, EEPROM_BYTES, f);
        fclose(f);
    }
}

s32 osEepromProbe(UNUSED OSMesgQueue *mq) {
    eeprom_load();
    return EEPROM_TYPE_4K;
}

s32 osEepromLongRead(UNUSED OSMesgQueue *mq, unsigned char address, unsigned char *buffer, s32 length) {
    eeprom_load();
    s32 offset = address * 8;
    if (offset < 0 || offset + length > EEPROM_BYTES) {
        return -1;
    }
    memcpy(buffer, eeprom_image + offset, length);
    return 0;
}

s32 osEepromRead(OSMesgQueue *mq, u8 address, u8 *buffer) {
    return osEepromLongRead(mq, address, buffer, 8);
}

s32 osEepromLongWrite(UNUSED OSMesgQueue *mq, unsigned char address, unsigned char *buffer, s32 length) {
    eeprom_load();
    s32 offset = address * 8;
    if (offset < 0 || offset + length > EEPROM_BYTES) {
        return -1;
    }
    memcpy(eeprom_image + offset, buffer, length);
    eeprom_store();
    return 0;
}

s32 osEepromWrite(OSMesgQueue *mq, unsigned char address, unsigned char *buffer) {
    return osEepromLongWrite(mq, address, buffer, 8);
}
