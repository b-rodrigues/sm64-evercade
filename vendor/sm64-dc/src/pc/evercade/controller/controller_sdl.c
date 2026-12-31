/* SDL2 controller input for desktop and Evercade VS-R.
 *
 * The VS-R pads used here have a d-pad and no analog stick, so the default
 * mapping drives Mario from the d-pad:
 *
 *   D-pad            move (full run)
 *   Hold R2          walk (smaller stick deflection)
 *   A                A (jump)
 *   B                B (attack / dive)
 *   L2               Z (crouch / ground pound)
 *   X                C-left
 *   Y                C-up
 *   L1               C-down
 *   R1               C-right
 *   Start            Start (pause)
 *   Left stick       move, if a controller with a stick is plugged in
 *   Right stick      C buttons, if present
 *
 * Keyboard fallback for desktop testing:
 *   arrows move, X = A, C = B, Space = Z, IJKL = C buttons, Enter = Start,
 *   left shift = walk.
 */
#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>

#include <SDL2/SDL.h>

#include <ultra64.h>

#include "controller/controller_api.h"

#define DEADZONE 4960
#define RUN_MAG 80
#define WALK_MAG 32

static bool init_ok;
static SDL_GameController *sdl_cntrl;

static void controller_sdl_init(void) {
    if (SDL_InitSubSystem(SDL_INIT_GAMECONTROLLER) != 0) {
        fprintf(stderr, "SDL controller init error: %s\n", SDL_GetError());
        return;
    }
    init_ok = true;
}

static void set_stick_from_dpad(OSContPad *pad, int dx, int dy, bool walk) {
    int mag = walk ? WALK_MAG : RUN_MAG;
    if (dx && dy) {
        /* Keep diagonal magnitude close to the cardinal magnitude. */
        mag = (mag * 181) / 256;
    }
    if (dx || dy) {
        pad->stick_x = (s8) (dx * mag);
        pad->stick_y = (s8) (dy * mag);
    }
}

static void controller_sdl_read(OSContPad *pad) {
    if (!init_ok) {
        return;
    }

    SDL_GameControllerUpdate();

    if (sdl_cntrl != NULL && !SDL_GameControllerGetAttached(sdl_cntrl)) {
        SDL_GameControllerClose(sdl_cntrl);
        sdl_cntrl = NULL;
    }
    if (sdl_cntrl == NULL) {
        for (int i = 0; i < SDL_NumJoysticks(); i++) {
            if (SDL_IsGameController(i)) {
                sdl_cntrl = SDL_GameControllerOpen(i);
                if (sdl_cntrl != NULL) {
                    break;
                }
            }
        }
    }

    int dx = 0, dy = 0;
    bool walk = false;

    if (sdl_cntrl != NULL) {
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_DPAD_LEFT)) dx -= 1;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_DPAD_RIGHT)) dx += 1;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_DPAD_UP)) dy += 1;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_DPAD_DOWN)) dy -= 1;

        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_START)) pad->button |= START_BUTTON;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_A)) pad->button |= A_BUTTON;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_B)) pad->button |= B_BUTTON;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_X)) pad->button |= L_CBUTTONS;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_Y)) pad->button |= U_CBUTTONS;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_LEFTSHOULDER)) pad->button |= D_CBUTTONS;
        if (SDL_GameControllerGetButton(sdl_cntrl, SDL_CONTROLLER_BUTTON_RIGHTSHOULDER)) pad->button |= R_CBUTTONS;

        if (SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_TRIGGERLEFT) > 30 * 256) pad->button |= Z_TRIG;
        if (SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_TRIGGERRIGHT) > 30 * 256) walk = true;

        int16_t lx = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_LEFTX);
        int16_t ly = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_LEFTY);
        if ((int32_t) lx * lx + (int32_t) ly * ly > DEADZONE * DEADZONE) {
            pad->stick_x = lx / 409;
            pad->stick_y = -ly / 409;
        }
        int16_t rx = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_RIGHTX);
        int16_t ry = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_RIGHTY);
        if (rx < -0x4000) pad->button |= L_CBUTTONS;
        if (rx > 0x4000) pad->button |= R_CBUTTONS;
        if (ry < -0x4000) pad->button |= U_CBUTTONS;
        if (ry > 0x4000) pad->button |= D_CBUTTONS;
    }

    const Uint8 *keys = SDL_GetKeyboardState(NULL);
    if (keys != NULL) {
        if (keys[SDL_SCANCODE_LEFT]) dx -= 1;
        if (keys[SDL_SCANCODE_RIGHT]) dx += 1;
        if (keys[SDL_SCANCODE_UP]) dy += 1;
        if (keys[SDL_SCANCODE_DOWN]) dy -= 1;
        if (keys[SDL_SCANCODE_X]) pad->button |= A_BUTTON;
        if (keys[SDL_SCANCODE_C]) pad->button |= B_BUTTON;
        if (keys[SDL_SCANCODE_SPACE]) pad->button |= Z_TRIG;
        if (keys[SDL_SCANCODE_RETURN]) pad->button |= START_BUTTON;
        if (keys[SDL_SCANCODE_J]) pad->button |= L_CBUTTONS;
        if (keys[SDL_SCANCODE_L]) pad->button |= R_CBUTTONS;
        if (keys[SDL_SCANCODE_I]) pad->button |= U_CBUTTONS;
        if (keys[SDL_SCANCODE_K]) pad->button |= D_CBUTTONS;
        if (keys[SDL_SCANCODE_LSHIFT]) walk = true;
    }

    if (dx < -1) dx = -1;
    if (dx > 1) dx = 1;
    if (dy < -1) dy = -1;
    if (dy > 1) dy = 1;
    set_stick_from_dpad(pad, dx, dy, walk);
}

struct ControllerAPI controller_sdl = {
    controller_sdl_init,
    controller_sdl_read
};
