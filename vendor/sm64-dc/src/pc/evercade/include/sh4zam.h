/* Portable replacement for the SH4-only sh4zam math header used by sm64-dc.
 *
 * sm64-dc's include/sh4zam.h is written with SH4 inline assembly (fsrra, ftrv,
 * fipr, fschg, register-named fr operands), so it only compiles with sh-elf-gcc.
 * For the desktop and Evercade (armhf) builds, this header is put first on the
 * include path and implements the subset of sh4zam that the game, Goddard and
 * the software audio mixer actually call, in plain C.
 *
 * XMTRX is the SH4's 4x4 matrix register bank. It is modelled here as a
 * thread-local array in the same column-major register order the SH4 uses:
 * element (row r, column c) lives at xm[c * 4 + r], and memory order of a
 * row-major Mat4 maps directly onto it.
 */
#ifndef SH4ZAM_H
#define SH4ZAM_H

#include <math.h>
#include <stdint.h>
#include <string.h>

#define SHZ_INLINE static inline
#define SHZ_FORCE_INLINE static inline
#define TRIG_ARG_SCALE 0.00009587f

static inline void sincoss(s16 arg0, f32 *s, f32 *c) {
    float a = (float) ((uint16_t) arg0) * TRIG_ARG_SCALE;
    *s = sinf(a);
    *c = cosf(a);
}

static inline void scaled_sincoss(s16 arg0, f32 *s, f32 *c, f32 scale) {
    float a = (float) ((uint16_t) arg0) * TRIG_ARG_SCALE;
    *s = sinf(a) * scale;
    *c = cosf(a) * scale;
}
#define SHZ_ALIASING __attribute__((__may_alias__))

typedef struct shz_vec2 { float x, y; } shz_vec2_t;

typedef struct shz_vec3 {
    union {
        float e[3];
        struct { float x, y, z; };
    };
} shz_vec3_t;

typedef struct shz_vec4 {
    union {
        float e[4];
        struct { float x, y, z, w; };
    };
} shz_vec4_t;

typedef union shz_matrix_4x4 {
    float elem[16];
    float elem2D[4][4];
    shz_vec4_t col[4];
} shz_matrix_4x4_t;

#define shz_vec3_deref(ptr) (*((shz_vec3_t *) (void *) (ptr)))
#define shz_vec4_deref(ptr) (*((shz_vec4_t *) (void *) (ptr)))

extern _Thread_local float shz_portable_xmtrx[16];

SHZ_INLINE float shz_inv_sqrtf(float x) { return 1.0f / sqrtf(x); }
SHZ_INLINE float shz_sqrtf_fsrra(float x) { return x == 0.0f ? 0.0f : sqrtf(x); }
SHZ_INLINE float shz_fast_invf(float x) { return 1.0f / x; }
SHZ_INLINE float shz_divf(float num, float denom) { return num / denom; }
SHZ_INLINE float shz_acosf(float x) { return acosf(x); }
SHZ_INLINE float shz_mag_sqr3f(float x, float y, float z) { return x * x + y * y + z * z; }

SHZ_INLINE float shz_dot6f(float x1, float y1, float z1, float x2, float y2, float z2) {
    return x1 * x2 + y1 * y2 + z1 * z2;
}
SHZ_INLINE float shz_dot8f(float x1, float y1, float z1, float w1, float x2, float y2, float z2, float w2) {
    return x1 * x2 + y1 * y2 + z1 * z2 + w1 * w2;
}

SHZ_INLINE shz_vec3_t shz_vec3_init(float x, float y, float z) {
    shz_vec3_t v = { { x, y, z } };
    return v;
}
SHZ_INLINE shz_vec4_t shz_vec4_init(float x, float y, float z, float w) {
    shz_vec4_t v = { { x, y, z, w } };
    return v;
}

/* Three dot products of one vector against three others. */
SHZ_INLINE shz_vec3_t shz_vec3_dot3(shz_vec3_t l, shz_vec3_t r1, shz_vec3_t r2, shz_vec3_t r3) {
    return shz_vec3_init(l.x * r1.x + l.y * r1.y + l.z * r1.z,
                         l.x * r2.x + l.y * r2.y + l.z * r2.z,
                         l.x * r3.x + l.y * r3.y + l.z * r3.z);
}
SHZ_INLINE shz_vec3_t shz_vec4_dot3(shz_vec4_t l, shz_vec4_t r1, shz_vec4_t r2, shz_vec4_t r3) {
    return shz_vec3_init(l.x * r1.x + l.y * r1.y + l.z * r1.z + l.w * r1.w,
                         l.x * r2.x + l.y * r2.y + l.z * r2.z + l.w * r2.w,
                         l.x * r3.x + l.y * r3.y + l.z * r3.z + l.w * r3.w);
}

SHZ_INLINE float shz_vec3_magnitude_sqr(shz_vec3_t v) { return v.x * v.x + v.y * v.y + v.z * v.z; }
SHZ_INLINE float shz_vec3_magnitude_inv(shz_vec3_t v) {
    float m = shz_vec3_magnitude_sqr(v);
    return m == 0.0f ? 0.0f : 1.0f / sqrtf(m);
}
SHZ_INLINE shz_vec3_t shz_vec3_normalize(shz_vec3_t v) {
    float s = shz_vec3_magnitude_inv(v);
    return shz_vec3_init(v.x * s, v.y * s, v.z * s);
}

SHZ_INLINE void shz_matrix_4x4_copy(shz_matrix_4x4_t *dst, const shz_matrix_4x4_t *src) {
    memcpy(dst, src, 16 * sizeof(float));
}
SHZ_INLINE void shz_memcpy4_16(void *dst, const void *src) { memcpy(dst, src, 16 * sizeof(float)); }
SHZ_INLINE void shz_copy_16_shorts(void *dst, const void *src) { memcpy(dst, src, 16 * sizeof(int16_t)); }
SHZ_INLINE void shz_zero_16_shorts(void *dst) { memset(dst, 0, 16 * sizeof(int16_t)); }

/* Transform a column vector by XMTRX: out_r = sum_c xm[c*4+r] * v_c. */
SHZ_INLINE shz_vec4_t shz_xmtrx_trans_vec4(shz_vec4_t v) {
    const float *m = shz_portable_xmtrx;
    shz_vec4_t o;
    for (int r = 0; r < 4; r++) {
        o.e[r] = m[0 * 4 + r] * v.x + m[1 * 4 + r] * v.y + m[2 * 4 + r] * v.z + m[3 * 4 + r] * v.w;
    }
    return o;
}
SHZ_INLINE shz_vec3_t shz_xmtrx_trans_vec3(shz_vec3_t v) {
    shz_vec4_t o = shz_xmtrx_trans_vec4(shz_vec4_init(v.x, v.y, v.z, 1.0f));
    return shz_vec3_init(o.x, o.y, o.z);
}

SHZ_INLINE void shz_xmtrx_load_4x4(const shz_matrix_4x4_t *m) { memcpy(shz_portable_xmtrx, m->elem, sizeof(shz_portable_xmtrx)); }
SHZ_INLINE void shz_xmtrx_load_4x4_unaligned(const float m[16]) { memcpy(shz_portable_xmtrx, m, sizeof(shz_portable_xmtrx)); }
SHZ_INLINE void shz_xmtrx_store_4x4(shz_matrix_4x4_t *m) { memcpy(m->elem, shz_portable_xmtrx, sizeof(shz_portable_xmtrx)); }
SHZ_INLINE void shz_xmtrx_store_4x4_unaligned(float m[16]) { memcpy(m, shz_portable_xmtrx, sizeof(shz_portable_xmtrx)); }

SHZ_INLINE void shz_xmtrx_init_identity(void) {
    for (int i = 0; i < 16; i++) shz_portable_xmtrx[i] = (i % 5 == 0) ? 1.0f : 0.0f;
}

/* XMTRX = XMTRX * M, with M column-major in register order like XMTRX. */
SHZ_INLINE void shz_portable_xmtrx_mul(const float *m) {
    float out[16];
    for (int c = 0; c < 4; c++) {
        for (int r = 0; r < 4; r++) {
            float s = 0.0f;
            for (int k = 0; k < 4; k++) s += shz_portable_xmtrx[k * 4 + r] * m[c * 4 + k];
            out[c * 4 + r] = s;
        }
    }
    memcpy(shz_portable_xmtrx, out, sizeof(out));
}

SHZ_INLINE void shz_xmtrx_apply_4x4_unaligned(const float m[16]) { shz_portable_xmtrx_mul(m); }

/* out = matrix1 * matrix2 (matrix1 loaded first, then post-multiplied by matrix2). */
SHZ_INLINE void shz_xmtrx_load_4x4_apply_store(shz_matrix_4x4_t *out, const shz_matrix_4x4_t *matrix1,
                                               const shz_matrix_4x4_t *matrix2) {
    shz_xmtrx_load_4x4(matrix1);
    shz_portable_xmtrx_mul(matrix2->elem);
    shz_xmtrx_store_4x4(out);
}

SHZ_INLINE void shz_xmtrx_load_4x4_cols(const shz_vec4_t *c1, const shz_vec4_t *c2, const shz_vec4_t *c3,
                                        const shz_vec4_t *c4) {
    memcpy(&shz_portable_xmtrx[0], c1, 16);
    memcpy(&shz_portable_xmtrx[4], c2, 16);
    memcpy(&shz_portable_xmtrx[8], c3, 16);
    memcpy(&shz_portable_xmtrx[12], c4, 16);
}

/* Mixer helper: columns 0..2 from three rows of 4 floats, column 3 = (0,0,0,1). */
SHZ_INLINE void shz_xmtrx_load_3x4_rows(const shz_vec4_t *r1, const shz_vec4_t *r2, const shz_vec4_t *r3) {
    memcpy(&shz_portable_xmtrx[0], r1, 16);
    memcpy(&shz_portable_xmtrx[4], r2, 16);
    memcpy(&shz_portable_xmtrx[8], r3, 16);
    shz_portable_xmtrx[12] = 0.0f;
    shz_portable_xmtrx[13] = 0.0f;
    shz_portable_xmtrx[14] = 0.0f;
    shz_portable_xmtrx[15] = 1.0f;
}

/* Only used by the Dreamcast renderer, kept for completeness.
 * Original computes, per component, the dot of v with a row of m (see source). */
SHZ_INLINE shz_vec3_t shz_matrix4x4_trans_vec3_transpose(const shz_matrix_4x4_t *m, shz_vec3_t v) {
    return shz_vec3_init(m->elem2D[0][0] * v.x + m->elem2D[0][1] * v.y + m->elem2D[0][2] * v.z,
                         m->elem2D[1][0] * v.x + m->elem2D[1][1] * v.y + m->elem2D[1][2] * v.z,
                         m->elem2D[2][0] * v.x + m->elem2D[2][1] * v.y + m->elem2D[2][2] * v.z);
}

#endif
