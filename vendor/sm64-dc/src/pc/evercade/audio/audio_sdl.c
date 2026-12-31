#if !defined(_WIN32) && !defined(_WIN64)

#ifdef __MINGW32__
#include "SDL.h"
#else
#include "SDL2/SDL.h"
#endif

#include "audio/audio_api.h"

static SDL_AudioDeviceID dev;

static bool audio_sdl_init(void) {
    if (SDL_Init(SDL_INIT_AUDIO) != 0) {
        fprintf(stderr, "SDL init error: %s\n", SDL_GetError());
        return false;
    }
    SDL_AudioSpec want, have;
    SDL_zero(want);
    want.freq = 32000;
    want.format = AUDIO_S16;
    want.channels = 2;
    want.samples = 512;
    want.callback = NULL;
    dev = SDL_OpenAudioDevice(NULL, 0, &want, &have, 0);
    if (dev == 0) {
        fprintf(stderr, "SDL_OpenAudio error: %s\n", SDL_GetError());
        return false;
    }
    SDL_PauseAudioDevice(dev, 0);
    return true;
}

static int audio_sdl_buffered(void) {
    return SDL_GetQueuedAudioSize(dev) / 4;
}

static int audio_sdl_get_desired_buffered(void) {
    return 1100;
}

/* sm64-dc's audio API hands over separate left and right mono buffers.
 * len is the size of each buffer in bytes. Interleave into LRLR frames. */
static void audio_sdl_play(uint8_t *bufL, uint8_t *bufR, size_t len) {
    static int16_t tmp[4096 * 2];
    const int16_t *l = (const int16_t *) bufL;
    const int16_t *r = (const int16_t *) bufR;
    size_t n = len / sizeof(int16_t);
    if (n > 4096) {
        n = 4096;
    }
    for (size_t i = 0; i < n; i++) {
        tmp[2 * i] = l[i];
        tmp[2 * i + 1] = r[i];
    }
    if (audio_sdl_buffered() < 6000) {
        SDL_QueueAudio(dev, tmp, n * 2 * sizeof(int16_t));
    }
}

struct AudioAPI audio_sdl = {
    audio_sdl_init,
    audio_sdl_buffered,
    audio_sdl_get_desired_buffered,
    audio_sdl_play
};

#endif
