// Cheats.h - offline-verifiable core for the Flappy Bird 1.2 iOS engine.
//
// The structs in flappy/ are the reconstructed 32-bit ARMv7 layout from the
// matching decompilation (6a6179/flappy-bird-decomp). They carry static asserts
// so a mismatch fails to compile instead of silently writing the wrong bytes.
//
// This core deliberately has no UIKit/ObjC: it can be compiled as a 32-bit host
// test and exercised with a real Game struct. The tweak calls pre_frame/post_frame
// from its game-loop hook; the UI layer owns persistence and the menu.
#ifndef CHEATS_H
#define CHEATS_H

#include <stdbool.h>
#include <stddef.h>
#include "flappy/gameplay.h"

#define CHEAT_MAX_SCORE 2147483647
#define CHEAT_OFFSCREEN_X -100000

enum {
    CheatNoPipes = 0,
    CheatGodMode = 1,
    CheatInfiniteScore = 2,
    CheatHighScore = 3,
    CheatCount = 4
};

typedef struct {
    bool noPipes;
    bool godMode;
    bool infiniteScore;
    bool highScore;

    // High score snapshot from score.dat (two little-endian ints: best, plays).
    int savedBest;
    int savedPlays;
    bool haveSave;

    // True once the no-pipes cheat has frozen pipes; disable reseeds them.
    bool pipesFrozen;
} CheatSet;

void cheats_init(CheatSet *s);
void cheats_set_flag(CheatSet *s, int index, bool on, Game *g);

// Called immediately before the original game_frame(engine, elapsed).
void cheats_pre_frame(CheatSet *s, Game *g);

// Called immediately after the original game_frame(engine, elapsed).
void cheats_post_frame(CheatSet *s, Game *g);

// High-score persistence. score.dat is the game's own two-int file:
// int32 best, int32 plays (see src/view.m in the decomp).
bool cheats_high_score_enable(CheatSet *s, const char *scoreDatPath, Game *g);
bool cheats_high_score_disable(CheatSet *s, const char *scoreDatPath, Game *g);

bool cheats_is_playing(const Game *g);
bool cheats_bird_in_pipe_gap(const Game *g);
void cheats_reseed_pipes(Game *g);
void cheats_drop_game_over_event(Game *g);

const char *cheats_flags(const CheatSet *s);

#endif