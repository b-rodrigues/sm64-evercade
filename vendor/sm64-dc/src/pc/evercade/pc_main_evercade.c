/* Desktop / Evercade entry point for the sm64-dc game code.
 *
 * Replaces sm64-dc's src/pc/pc_main.c, which drives the Dreamcast PVR renderer,
 * KallistiOS threads and the AICA audio path. This version uses the SDL2 window
 * manager and the OpenGL / OpenGL ES 2 renderer taken from sm64-port, and the
 * software audio mixer, with output through SDL2.
 */
#include <stdlib.h>
#include <stdio.h>
#include <string.h>

#include "sm64.h"

#include "game/memory.h"
#include "audio/external.h"

#include "gfx/gfx_pc.h"
#include "gfx/gfx_opengl.h"
#include "gfx/gfx_sdl.h"

#include "audio/audio_api.h"
#include "audio/audio_sdl.h"
#include "audio/audio_null.h"

#include "configfile.h"

#include "compat.h"

#define CONFIG_FILE "sm64config.txt"

OSMesg D_80339BEC;
OSMesgQueue gSIEventMesgQueue;

s8 gResetTimer;
s8 D_8032C648;
s8 gDebugLevelSelect;
s8 gShowProfiler;
s8 gShowDebugText;

static struct AudioAPI *audio_api;
static struct GfxWindowManagerAPI *wm_api;
static struct GfxRenderingAPI *rendering_api;

extern void gfx_run(Gfx *commands);
extern void thread5_game_loop(void *arg);
extern void create_next_audio_buffer(s16 *samplesL, s16 *samplesR, u32 num_samples);
void game_loop_one_iteration(void);

void dispatch_audio_sptask(UNUSED struct SPTask *spTask) {
}

void set_vblank_handler(UNUSED s32 index, UNUSED struct VblankHandler *handler, UNUSED OSMesgQueue *queue, UNUSED OSMesg *msg) {
}

void send_display_list(struct SPTask *spTask) {
    gfx_run((Gfx *) spTask->task.t.data_ptr);
}

/* sm64-dc's synthesis writes separate left and right mono buffers. */
#define AUDIO_SAMPLES_PER_FRAME 544
static s16 audio_left[AUDIO_SAMPLES_PER_FRAME];
static s16 audio_right[AUDIO_SAMPLES_PER_FRAME];

static void produce_audio(void) {
    int samples_left = audio_api->buffered();
    u32 n = samples_left < audio_api->get_desired_buffered() ? 544 : 528;
    if (n > AUDIO_SAMPLES_PER_FRAME) {
        n = AUDIO_SAMPLES_PER_FRAME;
    }
    create_next_audio_buffer(audio_left, audio_right, n);
    audio_api->play((uint8_t *) audio_left, (uint8_t *) audio_right, n * sizeof(s16));
}

void produce_one_frame(void) {
    gfx_start_frame();
    game_loop_one_iteration();
    produce_audio();
    gfx_end_frame();
}

static void save_config(void) {
    configfile_save(CONFIG_FILE);
}

static void on_fullscreen_changed(bool is_now_fullscreen) {
    configFullscreen = is_now_fullscreen;
}

void *main_pc_pool = NULL;
void *main_pc_pool_gd = NULL;

static u8 pool[0x165000 + 0x70800] __attribute__((aligned(16384)));

void main_func(void) {
    main_pc_pool = &pool;
    main_pc_pool_gd = &pool[0x165000];

    main_pool_init(pool, pool + sizeof(pool) / sizeof(pool[0]));
    gEffectsMemoryPool = mem_pool_init(0x4000, MEMORY_POOL_LEFT);

    configfile_load(CONFIG_FILE);
    atexit(save_config);

    rendering_api = &gfx_opengl_api;
    wm_api = &gfx_sdl;

    gfx_init(wm_api, rendering_api, "Super Mario 64", configFullscreen);
    wm_api->set_fullscreen_changed_callback(on_fullscreen_changed);

    if (audio_api == NULL && audio_sdl.init()) {
        audio_api = &audio_sdl;
    }
    if (audio_api == NULL) {
        fprintf(stderr, "SDL audio unavailable, continuing without sound\n");
        audio_api = &audio_null;
    }

    audio_init();
    sound_init();

    thread5_game_loop(NULL);

    while (1) {
        produce_one_frame();
    }
}

int main(UNUSED int argc, UNUSED char *argv[]) {
    main_func();
    return 0;
}
