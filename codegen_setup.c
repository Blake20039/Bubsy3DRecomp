/* Title config for psxrecomp/host/psxrecomp_codegen_host.
 * Wired only when the build opts into -DPSX_SETUP_WIZARD=ON. */

#include "codegen_setup.h"

#include "psxrecomp_codegen_host.h"

#include <stdlib.h>
#include <string.h>

static const PsxrecompCodegenHostConfig kCodegenConfig = {
    .display_name = "Bubsy3D",
    .project_root_env = "BUBSY3D_PROJECT_ROOT",
    .build_dir_env = "BUBSY3D_BUILD_DIR",
    .force_setup_env = "BUBSY3D_FORCE_SETUP",
    .psxrecomp_cli_relpath = "psxrecomp/psxrecomp_cli.py",
    .seed_cfg_relpath = "game.toml",
    .game_toml_relpath = "game.toml",
    .gen_marker_relpath = "generated/SLUS_001.10_dispatch.c",
    .build_dir_name = "build-release",
    .cmake_target = "psx-runtime",
    .exe_basename = "Bubsy3D",
    .prepare_note =
        "Uses your legal disc with the local psxrecomp SDK to generate "
        "BIOS + game C, then cmake --build. The product lives under "
        "build-release/; reopening this setup exe forwards there.",
    .prepare_note_windows =
        "Uses your legal disc with the local psxrecomp SDK to generate "
        "BIOS + game C, then quits and rebuilds via a helper. Afterward, "
        "this setup exe forwards to build-release/ (bios, mods, settings).",
    .prepare_note_no_cmake =
        "Uses your legal disc with the local psxrecomp SDK to generate "
        "BIOS + game C. Rebuild into build-release/, then relaunch this "
        "setup exe (it forwards to the product build).",
};

/* RecompLauncher installs, builds and updates the game itself and sets
 * RECOMPLAUNCHER=1. "Generate & rebuild" and the toolchain download would
 * replace files under it, so they are not offered there. */
static int launcher_owns_build(void) {
    const char* v = getenv("RECOMPLAUNCHER");
    return v && strcmp(v, "1") == 0;
}

void psx_game_codegen_setup_apply(RecompLauncherCGameInfo* gi) {
    if (launcher_owns_build())
        return;
    psxrecomp_codegen_host_apply(gi, &kCodegenConfig);
}

void psx_game_codegen_relaunch_or_exit(const char* disc_path) {
    psxrecomp_codegen_host_relaunch_or_exit(disc_path);
}

void psx_game_codegen_forward_if_built(int argc, char** argv) {
    psxrecomp_codegen_host_forward_if_built(&kCodegenConfig, argc, argv);
}

