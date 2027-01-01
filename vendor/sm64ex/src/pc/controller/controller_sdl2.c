#ifdef CAPI_SDL2

#include <stdio.h>
#include <stdint.h>
#include <stdbool.h>
#include <math.h>

#include <SDL2/SDL.h>

// Analog camera movement by Pathétique (github.com/vrmiguel), y0shin and Mors
// Contribute or communicate bugs at github.com/vrmiguel/sm64-analog-camera

#include <ultra64.h>

#include "controller_api.h"
#include "controller_sdl.h"
#include "../configfile.h"
#include "../platform.h"
#include "../fs/fs.h"

#include "game/level_update.h"

// mouse buttons are also in the controller namespace (why), just offset 0x100
#define VK_OFS_SDL_MOUSE 0x0100
#define VK_BASE_SDL_MOUSE (VK_BASE_SDL_GAMEPAD + VK_OFS_SDL_MOUSE)
#define MAX_JOYBINDS 32
#define MAX_MOUSEBUTTONS 8 // arbitrary
#define MAX_JOYBUTTONS 32  // arbitrary; includes virtual keys for triggers
#define AXIS_THRESHOLD (30 * 256)

int mouse_x;
int mouse_y;

#ifdef BETTERCAMERA
extern u8 newcam_mouse;
#endif

static bool init_ok;
static bool haptics_enabled;
static SDL_GameController *sdl_cntrl;
static SDL_Haptic *sdl_haptic;
#ifdef TARGET_EVERCADE
#define EVERCADE_MAX_RAW_JOYS 16
#define EVERCADE_RAW_MAX_BTNS 64
#define EVERCADE_RAW_MAX_HATS 16
#define EVERCADE_RAW_MAX_AXES 16

struct EvercadeRawJoy {
    SDL_Joystick *joy;
    SDL_JoystickID instance_id;
    u8 prev_btns[EVERCADE_RAW_MAX_BTNS];
    u8 prev_hats[EVERCADE_RAW_MAX_HATS];
    s8 prev_axes[EVERCADE_RAW_MAX_AXES];
#ifdef EVERCADE_DEVICE
    bool exit_armed;
    int exit_chord_frames;
#endif
};

static struct EvercadeRawJoy raw_joys[EVERCADE_MAX_RAW_JOYS];
#endif

static u32 num_joy_binds = 0;
static u32 num_mouse_binds = 0;
static u32 joy_binds[MAX_JOYBINDS][2];
static u32 mouse_binds[MAX_JOYBINDS][2];

static bool joy_buttons[MAX_JOYBUTTONS] = { false };
static u32 mouse_buttons = 0;
static u32 last_mouse = VK_INVALID;
static u32 last_joybutton = VK_INVALID;

#ifdef TARGET_EVERCADE
extern unsigned int configKeyWalk[MAX_BINDS];
static bool prev_guide_btn = false;
static bool evercade_home_pending = false;

bool evercade_consume_home_button(void) {
    if (evercade_home_pending) {
        evercade_home_pending = false;
        return true;
    }
    return false;
}
#ifdef EVERCADE_DEVICE
extern void game_exit(void);
#endif

static void evercade_close_raw_joy_slot(int slot) {
    if (raw_joys[slot].joy != NULL) {
        SDL_JoystickClose(raw_joys[slot].joy);
    }
    memset(&raw_joys[slot], 0, sizeof(raw_joys[slot]));
    raw_joys[slot].instance_id = -1;
}

static void evercade_close_all_raw_joys(void) {
    for (int k = 0; k < EVERCADE_MAX_RAW_JOYS; k++) {
        evercade_close_raw_joy_slot(k);
    }
}

static void evercade_poll_raw_joys(void) {
    for (int k = 0; k < EVERCADE_MAX_RAW_JOYS; k++) {
        if (raw_joys[k].joy != NULL && !SDL_JoystickGetAttached(raw_joys[k].joy)) {
            SDL_Log("[evercade] raw_joy[%d] (id=%d) detached", k, (int) raw_joys[k].instance_id);
            evercade_close_raw_joy_slot(k);
        }
    }

    const int num_joys = SDL_NumJoysticks();
    for (int i = 0; i < num_joys; i++) {
        const SDL_JoystickID dev_id = SDL_JoystickGetDeviceInstanceID(i);
        if (dev_id < 0) {
            continue;
        }
        bool already_open = false;
        int free_slot = -1;
        for (int k = 0; k < EVERCADE_MAX_RAW_JOYS; k++) {
            if (raw_joys[k].joy != NULL && raw_joys[k].instance_id == dev_id) {
                already_open = true;
                break;
            }
            if (raw_joys[k].joy == NULL && free_slot < 0) {
                free_slot = k;
            }
        }
        if (already_open || free_slot < 0) {
            continue;
        }
        SDL_Joystick *joy = SDL_JoystickOpen(i);
        if (joy != NULL) {
            memset(&raw_joys[free_slot], 0, sizeof(raw_joys[free_slot]));
            raw_joys[free_slot].joy = joy;
            raw_joys[free_slot].instance_id = SDL_JoystickInstanceID(joy);
            SDL_Log("[evercade] opened fallback raw joystick %d (slot=%d id=%d): '%s' (btns=%d axes=%d hats=%d)",
                    i, free_slot, (int) raw_joys[free_slot].instance_id,
                    SDL_JoystickName(joy) ? SDL_JoystickName(joy) : "(null)",
                    SDL_JoystickNumButtons(joy),
                    SDL_JoystickNumAxes(joy),
                    SDL_JoystickNumHats(joy));
        }
    }

    for (int k = 0; k < EVERCADE_MAX_RAW_JOYS; k++) {
        struct EvercadeRawJoy *rj = &raw_joys[k];
        if (rj->joy == NULL) {
            continue;
        }
        const int nbtns = SDL_JoystickNumButtons(rj->joy);
        const int nhats = SDL_JoystickNumHats(rj->joy);
        const int naxes = SDL_JoystickNumAxes(rj->joy);
#ifdef EVERCADE_DEVICE
        int pressed_btns = 0;
#endif
        for (int b = 0; b < nbtns; b++) {
            const u8 v = SDL_JoystickGetButton(rj->joy, b);
#ifdef EVERCADE_DEVICE
            if (v) {
                pressed_btns++;
            }
#endif
            if (b < EVERCADE_RAW_MAX_BTNS && v != rj->prev_btns[b]) {
                rj->prev_btns[b] = v;
                SDL_Log("[evercade] raw_joy[%d] btn %d = %u", k, b, v);
            }
        }
        for (int h = 0; h < nhats && h < EVERCADE_RAW_MAX_HATS; h++) {
            const u8 v = SDL_JoystickGetHat(rj->joy, h);
            if (v != rj->prev_hats[h]) {
                rj->prev_hats[h] = v;
                SDL_Log("[evercade] raw_joy[%d] hat %d = 0x%02x", k, h, v);
            }
        }
        for (int a = 0; a < naxes && a < EVERCADE_RAW_MAX_AXES; a++) {
            const int16_t raw = SDL_JoystickGetAxis(rj->joy, a);
            const s8 v = (raw > 16384) ? 1 : ((raw < -16384) ? -1 : 0);
            if (v != rj->prev_axes[a]) {
                rj->prev_axes[a] = v;
                SDL_Log("[evercade] raw_joy[%d] axis %d = %d (raw=%d)", k, a, (int) v, (int) raw);
            }
        }
#ifdef EVERCADE_DEVICE
        /* Require observing <2 buttons before arming so unrelated devices with stuck inputs cannot auto-exit. */
        if (pressed_btns < 2) {
            rj->exit_armed = true;
            rj->exit_chord_frames = 0;
        } else if (rj->exit_armed) {
            if (++rj->exit_chord_frames >= 60) {
                SDL_Log("[evercade] %d raw buttons held on raw_joy[%d] for 60 frames; exiting cleanly",
                        pressed_btns, k);
                game_exit();
            }
        }
#endif
    }
}
#endif

static inline void controller_add_binds(const u32 mask, const u32 *btns) {
    for (u32 i = 0; i < MAX_BINDS; ++i) {
        if (btns[i] >= VK_BASE_SDL_GAMEPAD && btns[i] <= VK_BASE_SDL_GAMEPAD + VK_SIZE) {
            if (btns[i] >= VK_BASE_SDL_MOUSE && num_mouse_binds < MAX_JOYBINDS) {
                mouse_binds[num_mouse_binds][0] = btns[i] - VK_BASE_SDL_MOUSE;
                mouse_binds[num_mouse_binds][1] = mask;
                ++num_mouse_binds;
            } else if (num_joy_binds < MAX_JOYBINDS) {
                joy_binds[num_joy_binds][0] = btns[i] - VK_BASE_SDL_GAMEPAD;
                joy_binds[num_joy_binds][1] = mask;
                ++num_joy_binds;
            }
        }
    }
}

static void controller_sdl_bind(void) {
    bzero(joy_binds, sizeof(joy_binds));
    bzero(mouse_binds, sizeof(mouse_binds));
    num_joy_binds = 0;
    num_mouse_binds = 0;

    controller_add_binds(A_BUTTON,     configKeyA);
    controller_add_binds(B_BUTTON,     configKeyB);
    controller_add_binds(Z_TRIG,       configKeyZ);
    controller_add_binds(STICK_UP,     configKeyStickUp);
    controller_add_binds(STICK_LEFT,   configKeyStickLeft);
    controller_add_binds(STICK_DOWN,   configKeyStickDown);
    controller_add_binds(STICK_RIGHT,  configKeyStickRight);
    controller_add_binds(U_CBUTTONS,   configKeyCUp);
    controller_add_binds(L_CBUTTONS,   configKeyCLeft);
    controller_add_binds(D_CBUTTONS,   configKeyCDown);
    controller_add_binds(R_CBUTTONS,   configKeyCRight);
    controller_add_binds(L_TRIG,       configKeyL);
    controller_add_binds(R_TRIG,       configKeyR);
    controller_add_binds(START_BUTTON, configKeyStart);
}

static void controller_sdl_init(void) {
    // try loading an external gamecontroller mapping file
    uint64_t gcsize = 0;
    void *gcdata = fs_load_file("gamecontrollerdb.txt", &gcsize);
    if (gcdata && gcsize) {
        SDL_RWops *rw = SDL_RWFromConstMem(gcdata, gcsize);
        if (rw) {
            int nummaps = SDL_GameControllerAddMappingsFromRW(rw, SDL_TRUE);
            if (nummaps >= 0)
                printf("loaded %d controller mappings from 'gamecontrollerdb.txt'\n", nummaps);
        }
        free(gcdata);
    }

    if (SDL_Init(SDL_INIT_GAMECONTROLLER | SDL_INIT_EVENTS) != 0) {
        fprintf(stderr, "SDL init error: %s\n", SDL_GetError());
        return;
    }

    haptics_enabled = (SDL_InitSubSystem(SDL_INIT_HAPTIC) == 0);

#ifdef BETTERCAMERA
    if (newcam_mouse == 1)
        SDL_SetRelativeMouseMode(SDL_TRUE);
#endif

    SDL_GetRelativeMouseState(&mouse_x, &mouse_y);

    controller_sdl_bind();

    init_ok = true;
}

static SDL_Haptic *controller_sdl_init_haptics(const int joy) {
    if (!haptics_enabled) return NULL;

    SDL_Haptic *hap = SDL_HapticOpen(joy);
    if (!hap) return NULL;

    if (SDL_HapticRumbleSupported(hap) != SDL_TRUE) {
        SDL_HapticClose(hap);
        return NULL;
    }

    if (SDL_HapticRumbleInit(hap) != 0) {
        SDL_HapticClose(hap);
        return NULL;
    }

    printf("controller %s has haptics support, rumble enabled\n", SDL_JoystickNameForIndex(joy));
    return hap;
}

static inline void update_button(const int i, const bool new) {
    const bool pressed = !joy_buttons[i] && new;
    joy_buttons[i] = new;
    if (pressed) last_joybutton = i;
}

static void controller_sdl_read(OSContPad *pad) {
    if (!init_ok) {
        return;
    }

#ifdef BETTERCAMERA
    if (newcam_mouse == 1 && sCurrPlayMode != 2)
        SDL_SetRelativeMouseMode(SDL_TRUE);
    else
        SDL_SetRelativeMouseMode(SDL_FALSE);
#endif

    u32 mouse = SDL_GetRelativeMouseState(&mouse_x, &mouse_y);

    for (u32 i = 0; i < num_mouse_binds; ++i)
        if (mouse & SDL_BUTTON(mouse_binds[i][0]))
            pad->button |= mouse_binds[i][1];

    // remember buttons that changed from 0 to 1
    last_mouse = (mouse_buttons ^ mouse) & mouse;
    mouse_buttons = mouse;

    SDL_GameControllerUpdate();

#ifdef TARGET_EVERCADE
    static int last_num_joys = -1;
    const int num_joys = SDL_NumJoysticks();
    if (num_joys != last_num_joys) {
        last_num_joys = num_joys;
        SDL_Log("[evercade] SDL_NumJoysticks() = %d", num_joys);
        for (int i = 0; i < num_joys; i++) {
            char guid_str[64] = { 0 };
            SDL_JoystickGetGUIDString(SDL_JoystickGetDeviceGUID(i), guid_str, sizeof(guid_str));
            SDL_Log("[evercade] joy %d: name='%s' guid=%s is_gc=%d",
                    i,
                    SDL_JoystickNameForIndex(i) ? SDL_JoystickNameForIndex(i) : "(null)",
                    guid_str,
                    (int) SDL_IsGameController(i));
        }
    }
#endif

    if (sdl_cntrl != NULL && !SDL_GameControllerGetAttached(sdl_cntrl)) {
        SDL_HapticClose(sdl_haptic);
        SDL_GameControllerClose(sdl_cntrl);
        sdl_cntrl = NULL;
        sdl_haptic = NULL;
#ifdef TARGET_EVERCADE
        prev_guide_btn = false;
#endif
    }

    if (sdl_cntrl == NULL) {
        for (int i = 0; i < SDL_NumJoysticks(); i++) {
            if (SDL_IsGameController(i)) {
                sdl_cntrl = SDL_GameControllerOpen(i);
                if (sdl_cntrl != NULL) {
#ifdef TARGET_EVERCADE
                    evercade_close_all_raw_joys();
#endif
                    sdl_haptic = controller_sdl_init_haptics(i);
                    break;
                }
            }
        }
        if (sdl_cntrl == NULL) {
#ifdef TARGET_EVERCADE
            evercade_poll_raw_joys();
#endif
            return;
        }
    }

    int16_t leftx = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_LEFTX);
    int16_t lefty = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_LEFTY);
    int16_t rightx = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_RIGHTX);
    int16_t righty = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_RIGHTY);

    int16_t ltrig = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_TRIGGERLEFT);
    int16_t rtrig = SDL_GameControllerGetAxis(sdl_cntrl, SDL_CONTROLLER_AXIS_TRIGGERRIGHT);

#ifdef TARGET_WEB
    // Firefox has a bug: https://bugzilla.mozilla.org/show_bug.cgi?id=1606562
    // It sets down y to 32768.0f / 32767.0f, which is greater than the allowed 1.0f,
    // which SDL then converts to a int16_t by multiplying by 32767.0f, which overflows into -32768.
    // Maximum up will hence never become -32768 with the current version of SDL2,
    // so this workaround should be safe in compliant browsers.
    if (lefty == -32768) {
        lefty = 32767;
    }
    if (righty == -32768) {
        righty = 32767;
    }
#endif

    for (u32 i = 0; i < SDL_CONTROLLER_BUTTON_MAX; ++i) {
        const bool new = SDL_GameControllerGetButton(sdl_cntrl, i);
#ifdef TARGET_EVERCADE
        if (i == SDL_CONTROLLER_BUTTON_GUIDE) {
            joy_buttons[i] = new;
            if (new && !prev_guide_btn) {
                evercade_home_pending = true;
            }
            prev_guide_btn = new;
            continue;
        }
#endif
        update_button(i, new);
    }

    update_button(VK_LTRIGGER - VK_BASE_SDL_GAMEPAD, ltrig > AXIS_THRESHOLD);
    update_button(VK_RTRIGGER - VK_BASE_SDL_GAMEPAD, rtrig > AXIS_THRESHOLD);

    u32 buttons_down = 0;
    for (u32 i = 0; i < num_joy_binds; ++i)
        if (joy_buttons[joy_binds[i][0]])
            buttons_down |= joy_binds[i][1];

    pad->button |= buttons_down;

    const u32 xstick = buttons_down & STICK_XMASK;
    const u32 ystick = buttons_down & STICK_YMASK;
#ifdef TARGET_EVERCADE
#ifdef EVERCADE_DEVICE
    static int exit_chord_frames = 0;
    if (joy_buttons[SDL_CONTROLLER_BUTTON_BACK] && joy_buttons[SDL_CONTROLLER_BUTTON_START]) {
        if (++exit_chord_frames >= 45) {
            SDL_Log("[evercade] Select+Start held for 45 frames; exiting cleanly");
            game_exit();
        }
    } else {
        exit_chord_frames = 0;
    }
#endif
    bool walk = false;
    for (u32 i = 0; i < MAX_BINDS; ++i) {
        if (configKeyWalk[i] >= VK_BASE_SDL_GAMEPAD) {
            const u32 btn = configKeyWalk[i] - VK_BASE_SDL_GAMEPAD;
            if (btn < SDL_CONTROLLER_BUTTON_MAX && joy_buttons[btn]) {
                walk = true;
                break;
            }
        }
    }
    int radius = walk ? 26 : 74;
    if ((xstick == STICK_LEFT || xstick == STICK_RIGHT) && (ystick == STICK_UP || ystick == STICK_DOWN)) {
        radius = (radius * 181 + 128) / 256;
    }
    const int mag = radius + 6;
    if (xstick == STICK_LEFT)
        pad->stick_x = -mag;
    else if (xstick == STICK_RIGHT)
        pad->stick_x = mag;
    if (ystick == STICK_DOWN)
        pad->stick_y = -mag;
    else if (ystick == STICK_UP)
        pad->stick_y = mag;
#else
    if (xstick == STICK_LEFT)
        pad->stick_x = -128;
    else if (xstick == STICK_RIGHT)
        pad->stick_x = 127;
    if (ystick == STICK_DOWN)
        pad->stick_y = -128;
    else if (ystick == STICK_UP)
        pad->stick_y = 127;
#endif

    if (rightx < -0x4000) pad->button |= L_CBUTTONS;
    if (rightx > 0x4000) pad->button |= R_CBUTTONS;
    if (righty < -0x4000) pad->button |= U_CBUTTONS;
    if (righty > 0x4000) pad->button |= D_CBUTTONS;

    uint32_t magnitude_sq = (uint32_t)(leftx * leftx) + (uint32_t)(lefty * lefty);
    uint32_t stickDeadzoneActual = configStickDeadzone * DEADZONE_STEP;
    if (magnitude_sq > (uint32_t)(stickDeadzoneActual * stickDeadzoneActual)) {
        pad->stick_x = leftx / 0x100;
        int stick_y = -lefty / 0x100;
        pad->stick_y = stick_y == 128 ? 127 : stick_y;
    }

    magnitude_sq = (uint32_t)(rightx * rightx) + (uint32_t)(righty * righty);
    stickDeadzoneActual = configStickDeadzone * DEADZONE_STEP;
    if (magnitude_sq > (uint32_t)(stickDeadzoneActual * stickDeadzoneActual)) {
        pad->ext_stick_x = rightx / 0x100;
        int stick_y = -righty / 0x100;
        pad->ext_stick_y = stick_y == 128 ? 127 : stick_y;
    }
}

static void controller_sdl_rumble_play(f32 strength, f32 length) {
    if (sdl_haptic) {
        SDL_HapticRumblePlay(sdl_haptic, strength, (u32)(length * 1000.0f));
    }
    else {
#if SDL_VERSION_ATLEAST(2,0,18)
        uint16_t scaled_strength = strength * pow(2, 16) - 1;
        if (SDL_GameControllerHasRumble(sdl_cntrl) == SDL_TRUE) {
            SDL_GameControllerRumble(sdl_cntrl, scaled_strength, scaled_strength, (u32)(length * 1000.0f));
        }
#endif
    }
}

static void controller_sdl_rumble_stop(void) {
    if (sdl_haptic) {
        SDL_HapticRumbleStop(sdl_haptic);
    }
    else {
#if SDL_VERSION_ATLEAST(2,0,18)
        if (SDL_GameControllerHasRumble(sdl_cntrl) == SDL_TRUE) {
            SDL_GameControllerRumble(sdl_cntrl, 0, 0, 0);
        }
#endif
    }
}

static u32 controller_sdl_rawkey(void) {
    if (last_joybutton != VK_INVALID) {
        const u32 ret = last_joybutton;
        last_joybutton = VK_INVALID;
        return ret;
    }

    for (int i = 0; i < MAX_MOUSEBUTTONS; ++i) {
        if (last_mouse & SDL_BUTTON(i)) {
            const u32 ret = VK_OFS_SDL_MOUSE + i;
            last_mouse = 0;
            return ret;
        }
    }
    return VK_INVALID;
}

static void controller_sdl_shutdown(void) {
    if (SDL_WasInit(SDL_INIT_GAMECONTROLLER)) {
#ifdef TARGET_EVERCADE
        evercade_close_all_raw_joys();
        prev_guide_btn = false;
        evercade_home_pending = false;
#endif
        if (sdl_cntrl) {
            SDL_GameControllerClose(sdl_cntrl);
            sdl_cntrl = NULL;
        }
        SDL_QuitSubSystem(SDL_INIT_GAMECONTROLLER);
    }

    if (SDL_WasInit(SDL_INIT_HAPTIC)) {
        if (sdl_haptic) {
            SDL_HapticClose(sdl_haptic);
            sdl_haptic = NULL;
        }
        SDL_QuitSubSystem(SDL_INIT_HAPTIC);
    }

    haptics_enabled = false;
    init_ok = false;
}

struct ControllerAPI controller_sdl = {
    VK_BASE_SDL_GAMEPAD,
    controller_sdl_init,
    controller_sdl_read,
    controller_sdl_rawkey,
    controller_sdl_rumble_play,
    controller_sdl_rumble_stop,
    controller_sdl_bind,
    controller_sdl_shutdown
};

#endif // CAPI_SDL2
