/*
 * Bubsy 3D right-stick camera.
 *
 * Backs the "bubsy.enhancement.camera" package. The original game has no
 * camera control: the follow camera always sits behind Bubsy. This plugin
 * lets the right analog stick orbit the view around Bubsy (left/right) and
 * tilt it (up/down), and lets the view ease back behind him when the stick is
 * released (option "recenter").
 *
 * How it hooks. Every level EXE contains the same camera.c: once per game
 * frame its camera tick converts the camera's engine frame (MATRIX + position,
 * Y up) into a global view transform (Y down) that the renderer reads, by
 * calling a small library converter:
 *
 *     lw    a0,20(fp)              ; camera frame
 *     lui   a1,%hi(view)
 *     addiu a1,a1,%lo(view)
 *     jal   frame_to_view          ; <- wrapped here
 *
 * The plugin wraps that converter. The original runs first; then, only for
 * the call that writes the camera's view (a1 == view and the call site holds
 * the lui/addiu pair above), the freshly written view is rotated about the
 * camera's look-at target. The camera's own frame is never touched, so the
 * game's follow and smoothing logic see exactly what they always did and the
 * offset cannot feed back into it.
 *
 * The view is camera-to-world (its columns are the camera axes), so an orbit
 * by rotation Q about pivot p is  M' = Q * M,  t' = p + Q * (t - p).
 *
 * Per-level addresses (converter, view global, look-at frame pointer) differ
 * between the 20 level executables; LEVELS[] lists them. They were found by
 * searching each EXE for the instruction pattern above, and every entry is
 * re-verified against live RAM before use, so a level that does not match is
 * simply left alone.
 *
 * The camera offset is presentation state on the host; netplay clears title
 * mods, and the stick reads centred during rollback re-simulation.
 */
#include "mod_plugins.h"
#include "cpu_state.h"
#include "func_override.h"

#include <math.h>
#include <stdint.h>
#include <string.h>

#define BUBSY_CAM_PACKAGE "bubsy.enhancement.camera"
#define BUBSY_CAM_FEATURE "camera"
#define BUBSY_CAM_PLUGIN  "bubsy.camera"

typedef struct {
    uint32_t convert;  /* frame_to_view(src, dst) entry */
    uint32_t view;     /* global view transform written for the camera */
    uint32_t target;   /* global holding the camera look-at frame pointer */
} BubsyCamLevel;

static const BubsyCamLevel LEVELS[] = {
    { 0x8005476Cu, 0x80186154u, 0x800BE528u }, /* L0  */
    { 0x80056F14u, 0x80193144u, 0x800C9210u }, /* L1  */
    { 0x80056D8Cu, 0x801907B8u, 0x800C6970u }, /* L2  */
    { 0x80055220u, 0x80190F20u, 0x800C4D70u }, /* L4  */
    { 0x80056278u, 0x80184B7Cu, 0x800C707Cu }, /* L5  */
    { 0x80054B68u, 0x8018A2ECu, 0x800C2170u }, /* L6  */
    { 0x800597ACu, 0x80191FD0u, 0x800CB5C4u }, /* L7  */
    { 0x8005483Cu, 0x80189914u, 0x800C196Cu }, /* L8  */
    { 0x800591A8u, 0x80193930u, 0x800C915Cu }, /* L9  */
    { 0x800554D4u, 0x8017AC50u, 0x800C77A8u }, /* L10 */
    { 0x800591C0u, 0x801A23B8u, 0x800C8388u }, /* L11 */
    { 0x80059900u, 0x801A4248u, 0x800C95B0u }, /* L12 */
    { 0x80059A0Cu, 0x801A6468u, 0x800CA370u }, /* L13 */
    { 0x80058754u, 0x8019DFD0u, 0x800C945Cu }, /* L14 */
    { 0x800598BCu, 0x8019077Cu, 0x800C87C8u }, /* L15 */
    { 0x80058B14u, 0x801A92B0u, 0x800C57DCu }, /* L16 */
    { 0x8005147Cu, 0x80149260u, 0x800B5270u }, /* L17 */
    { 0x800536FCu, 0x80178888u, 0x800B8F70u }, /* L18 */
    { 0x800539B0u, 0x80162820u, 0x800C0014u }, /* L19 */
    { 0x80056CE8u, 0x80194F44u, 0x800C6738u }, /* L20 */
};
#define LEVEL_COUNT (sizeof LEVELS / sizeof LEVELS[0])

/* frame_to_view prologue: addiu sp,-32 / sw s0,16(sp) / move s0,a0 /
 * sw s1,20(sp). Identical in every level, so the call-site check below is
 * what tells the levels apart. */
static const uint32_t CONVERT_GUARD[4] = {
    0x27BDFFE0u, 0xAFB00010u, 0x00808021u, 0xAFB10014u
};

#define BUBSY_PI 3.14159265358979323846
#define DEG2RAD(d) ((d) * BUBSY_PI / 180.0)

/* Options (read once at activation). */
static double s_yaw_speed   = DEG2RAD(150.0); /* per second at full tilt */
static double s_pitch_speed = DEG2RAD(80.0);
/* Pitch only raises the camera above the game's own height. The follow camera
 * already sits close to the floor, and the floor is culled from below, so any
 * lower and slopes put the view under the ground. */
static double s_pitch_min   = 0.0;
static double s_pitch_max   = DEG2RAD(50.0);
static int    s_invert_x    = 0;
static int    s_invert_y    = 0;
static int    s_recenter    = 1;  /* ease back behind Bubsy after release */

/* Orbit state. */
static double s_yaw   = 0.0;
static double s_pitch = 0.0;
static uint32_t s_idle_calls = 0;

static double stick_axis(uint8_t v) {
    const double dead = 0.18;
    double a = ((double)v - 128.0) / 127.0;
    if (a > 1.0) a = 1.0;
    if (a < -1.0) a = -1.0;
    if (fabs(a) < dead) return 0.0;
    /* Rescale past the dead zone and square for fine control near centre. */
    double m = (fabs(a) - dead) / (1.0 - dead);
    m *= m;
    return a < 0 ? -m : m;
}

static int16_t clamp16(double v) {
    double r = floor(v + 0.5);
    if (r > 32767.0) r = 32767.0;
    if (r < -32768.0) r = -32768.0;
    return (int16_t)r;
}

static int32_t clamp32(double v) {
    double r = floor(v + 0.5);
    if (r > 2147483647.0) r = 2147483647.0;
    if (r < -2147483648.0) r = -2147483648.0;
    return (int32_t)r;
}

/* The camera tick runs once per game frame (30 Hz in levels). */
static void update_orbit(void) {
    const double dt = 1.0 / 30.0;
    uint8_t st[4];
    double sx = 0.0, sy = 0.0;
    if (psx_mod_read_local_pad_sticks(0, st)) {
        sx = stick_axis(st[2]);
        sy = stick_axis(st[3]);
    }
    if (s_invert_x) sx = -sx;
    if (s_invert_y) sy = -sy;

    s_yaw += sx * s_yaw_speed * dt;
    /* Non-inverted third-person convention: stick down raises the camera to
     * look down on Bubsy, stick up lowers it back toward the game's height. */
    s_pitch += sy * s_pitch_speed * dt;
    if (s_pitch < s_pitch_min) s_pitch = s_pitch_min;
    if (s_pitch > s_pitch_max) s_pitch = s_pitch_max;

    /* Keep yaw in (-pi, pi] so recentring takes the short way round. */
    while (s_yaw > BUBSY_PI) s_yaw -= 2.0 * BUBSY_PI;
    while (s_yaw <= -BUBSY_PI) s_yaw += 2.0 * BUBSY_PI;

    if (sx == 0.0 && sy == 0.0) {
        if (s_idle_calls < 0xFFFFu) s_idle_calls++;
        /* After ~0.75 s untouched, ease back behind Bubsy. */
        if (s_recenter && s_idle_calls > 22) {
            s_yaw *= 0.90;
            s_pitch *= 0.90;
            if (fabs(s_yaw) < 0.002) s_yaw = 0.0;
            if (fabs(s_pitch) < 0.002) s_pitch = 0.0;
        }
    } else {
        s_idle_calls = 0;
    }
}

/* Rodrigues rotation matrix for unit axis (x,y,z) by angle a. */
static void axis_rot(double q[3][3], double x, double y, double z, double a) {
    double c = cos(a), s = sin(a), t = 1.0 - c;
    q[0][0] = t*x*x + c;   q[0][1] = t*x*y - s*z; q[0][2] = t*x*z + s*y;
    q[1][0] = t*x*y + s*z; q[1][1] = t*y*y + c;   q[1][2] = t*y*z - s*x;
    q[2][0] = t*x*z - s*y; q[2][1] = t*y*z + s*x; q[2][2] = t*z*z + c;
}

static void mat_mul(double out[3][3], double a[3][3], double b[3][3]) {
    double r[3][3];
    for (int i = 0; i < 3; i++)
        for (int j = 0; j < 3; j++)
            r[i][j] = a[i][0]*b[0][j] + a[i][1]*b[1][j] + a[i][2]*b[2][j];
    memcpy(out, r, sizeof r);
}

static void apply_orbit(const BubsyCamLevel* lv) {
    if (s_yaw == 0.0 && s_pitch == 0.0) return;

    uint32_t frame = psx_mod_read_word(lv->target);
    if ((frame & 0xFFE00003u) != 0x80000000u) { /* not a RAM frame */
        psx_mod_counter_add("bubsy.camera.no_target", 1);
        return;
    }

    /* Look-at point in view space (the converter negates Y). */
    double p[3] = {
        (double)(int32_t)psx_mod_read_word(frame + 0x14),
        -(double)(int32_t)psx_mod_read_word(frame + 0x18),
        (double)(int32_t)psx_mod_read_word(frame + 0x1C),
    };

    double m[3][3], t[3];
    for (int i = 0; i < 3; i++)
        for (int j = 0; j < 3; j++)
            m[i][j] = (double)(int16_t)psx_mod_read_half(lv->view + 2u * (3u*i + j));
    for (int i = 0; i < 3; i++)
        t[i] = (double)(int32_t)psx_mod_read_word(lv->view + 0x14u + 4u*i);

    /* Pitch: about the camera's horizontal right axis (first column).
     * Yaw: about the vertical axis. Q = Ry * Rright. */
    double q[3][3], r[3][3];
    double rx = m[0][0], rz = m[2][0];
    double rl = sqrt(rx*rx + rz*rz);
    if (rl > 1e-6 && s_pitch != 0.0) {
        /* View space is Y down, so a positive angle about +right raises the
         * camera over the pivot. */
        axis_rot(r, rx / rl, 0.0, rz / rl, s_pitch);
    } else {
        memset(r, 0, sizeof r);
        r[0][0] = r[1][1] = r[2][2] = 1.0;
    }
    axis_rot(q, 0.0, 1.0, 0.0, s_yaw);
    mat_mul(q, q, r);

    double nm[3][3];
    mat_mul(nm, q, m);
    double d[3] = { t[0]-p[0], t[1]-p[1], t[2]-p[2] };
    double nt[3];
    for (int i = 0; i < 3; i++)
        nt[i] = p[i] + q[i][0]*d[0] + q[i][1]*d[1] + q[i][2]*d[2];

    for (int i = 0; i < 3; i++)
        for (int j = 0; j < 3; j++)
            psx_mod_write_half(lv->view + 2u * (3u*i + j), (uint16_t)clamp16(nm[i][j]));
    for (int i = 0; i < 3; i++)
        psx_mod_write_word(lv->view + 0x14u + 4u*i, (uint32_t)clamp32(nt[i]));
    psx_mod_counter_add("bubsy.camera.orbit", 1);
}

/* True when the call returning to `ra` is the camera tick's view conversion
 * for this level: the two instructions before the jal load a1 = view. */
static int is_camera_call(const BubsyCamLevel* lv, uint32_t a1, uint32_t ra) {
    if (a1 != lv->view) return 0;
    uint32_t jal = psx_mod_read_word(ra - 8u);
    uint32_t lui = psx_mod_read_word(ra - 16u);
    uint32_t add = psx_mod_read_word(ra - 12u);
    uint32_t want_jal = 0x0C000000u | ((lv->convert >> 2) & 0x03FFFFFFu);
    uint32_t hi = (lv->view + 0x8000u) >> 16;
    return jal == want_jal &&
           lui == (0x3C050000u | hi) &&
           add == (0x24A50000u | (lv->view & 0xFFFFu));
}

static int bubsy_camera_wrap(CPUState* cpu, const BubsyCamLevel* lv) {
    uint32_t a1 = cpu->gpr[5];
    uint32_t ra = cpu->gpr[31];
    if (!is_camera_call(lv, a1, ra)) { /* not ours: original runs */
        if (a1 == lv->view)
            psx_mod_counter_add("bubsy.camera.site_mismatch", 1);
        return 0;
    }
    psx_mod_counter_add("bubsy.camera.tick", 1);
    func_override_call_original(cpu);
    update_orbit();
    apply_orbit(lv);
    return 1;
}

#define BUBSY_CAM_WRAP(n) \
    static int bubsy_camera_wrap_##n(CPUState* cpu) { \
        return bubsy_camera_wrap(cpu, &LEVELS[n]); }
BUBSY_CAM_WRAP(0)  BUBSY_CAM_WRAP(1)  BUBSY_CAM_WRAP(2)  BUBSY_CAM_WRAP(3)
BUBSY_CAM_WRAP(4)  BUBSY_CAM_WRAP(5)  BUBSY_CAM_WRAP(6)  BUBSY_CAM_WRAP(7)
BUBSY_CAM_WRAP(8)  BUBSY_CAM_WRAP(9)  BUBSY_CAM_WRAP(10) BUBSY_CAM_WRAP(11)
BUBSY_CAM_WRAP(12) BUBSY_CAM_WRAP(13) BUBSY_CAM_WRAP(14) BUBSY_CAM_WRAP(15)
BUBSY_CAM_WRAP(16) BUBSY_CAM_WRAP(17) BUBSY_CAM_WRAP(18) BUBSY_CAM_WRAP(19)

static const PSXModFunctionOverrideFn WRAPS[LEVEL_COUNT] = {
    bubsy_camera_wrap_0,  bubsy_camera_wrap_1,  bubsy_camera_wrap_2,
    bubsy_camera_wrap_3,  bubsy_camera_wrap_4,  bubsy_camera_wrap_5,
    bubsy_camera_wrap_6,  bubsy_camera_wrap_7,  bubsy_camera_wrap_8,
    bubsy_camera_wrap_9,  bubsy_camera_wrap_10, bubsy_camera_wrap_11,
    bubsy_camera_wrap_12, bubsy_camera_wrap_13, bubsy_camera_wrap_14,
    bubsy_camera_wrap_15, bubsy_camera_wrap_16, bubsy_camera_wrap_17,
    bubsy_camera_wrap_18, bubsy_camera_wrap_19,
};

static int option_is(const char* key, const char* value) {
    char buf[24] = "";
    if (!psx_mod_option_value(BUBSY_CAM_PACKAGE, BUBSY_CAM_FEATURE, key,
                              buf, sizeof buf))
        return 0;
    return strcmp(buf, value) == 0;
}

static void bubsy_camera_activate(void) {
    s_yaw = s_pitch = 0.0;
    s_idle_calls = 0;
    s_invert_x = option_is("invert_x", "on");
    s_invert_y = option_is("invert_y", "on");
    s_recenter = !option_is("recenter", "off");
    if (option_is("speed", "slow")) {
        s_yaw_speed = DEG2RAD(100.0); s_pitch_speed = DEG2RAD(55.0);
    } else if (option_is("speed", "fast")) {
        s_yaw_speed = DEG2RAD(220.0); s_pitch_speed = DEG2RAD(110.0);
    } else {
        s_yaw_speed = DEG2RAD(150.0); s_pitch_speed = DEG2RAD(80.0);
    }
}

PSX_MOD_CONSTRUCTOR(bubsy_register_camera_plugin) {
    (void)psx_mod_register_activation_plugin(BUBSY_CAM_PLUGIN,
                                             bubsy_camera_activate);
    for (unsigned i = 0; i < LEVEL_COUNT; i++)
        (void)psx_mod_register_function_override(
            BUBSY_CAM_PLUGIN ":view", LEVELS[i].convert, WRAPS[i],
            CONVERT_GUARD, 4, FO_CREDIT_SELF);
}
