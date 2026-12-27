// Cheats.c - core cheat state machine for the Flappy Bird 1.2 engine.
//
// Design rules:
//   * Everything is a pure function of (CheatSet, Game). No UIKit, no timers,
//     no file I/O except the explicit high-score load/save.
//   * pre_frame mutates only inputs for the current frame; post_frame repairs
//     the outcomes of the frame. Disabling a cheat restores the game's own
//     behavior instead of leaving a permanent patch behind.
//   * The no-pipes cheat does not touch atlas.txt. It moves the three pipe
//     pairs off-screen for the frame. On disable it reseeds a valid formation
//     ahead of the bird so the round continues instead of snapping back into
//     the bird and killing it.
//   * God mode cancels the *result* of a collision after the frame (speed,
//     hit flag, game-over overlay, queued game-over event) rather than trying
//     to patch the inlined collision branch.
#include <stdio.h>
#include <string.h>
#include <limits.h>
#include "Cheats.h"

// The real implementation is 32-bit ABI. On 64-bit slices the symbols exist as
// no-ops so the fat dylib links; the UI never calls this path there.
#if __SIZEOF_POINTER__ != 4
void cheats_init(CheatSet *s) { (void)s; }
void cheats_set_flag(CheatSet *s, int index, bool on, Game *g) { (void)s; (void)index; (void)on; (void)g; }
void cheats_pre_frame(CheatSet *s, Game *g) { (void)s; (void)g; }
void cheats_post_frame(CheatSet *s, Game *g) { (void)s; (void)g; }
bool cheats_high_score_enable(CheatSet *s, const char *path, Game *g) { (void)s; (void)path; (void)g; return false; }
bool cheats_high_score_disable(CheatSet *s, const char *path, Game *g) { (void)s; (void)path; (void)g; return false; }
bool cheats_is_playing(const Game *g) { (void)g; return false; }
bool cheats_bird_in_pipe_gap(const Game *g) { (void)g; return false; }
void cheats_reseed_pipes(Game *g) { (void)g; }
void cheats_drop_game_over_event(Game *g) { (void)g; }
const char *cheats_flags(const CheatSet *s) { (void)s; return ""; }
#else

static void write_ints(const char *path, int a, int b) {
    FILE *f = fopen(path, "wb");
    if (!f) return;
    int v[2] = { a, b };
    if (fwrite(v, sizeof(int), 2, f) != 2) { fclose(f); return; }
    fclose(f);
}

static bool read_ints(const char *path, int *a, int *b) {
    FILE *f = fopen(path, "rb");
    if (!f) return false;
    int v[2] = { 0, 0 };
    bool ok = (fread(v, sizeof(int), 2, f) == 2);
    fclose(f);
    if (!ok) return false;
    *a = v[0];
    *b = v[1];
    return true;
}

void cheats_init(CheatSet *s) {
    if (!s) return;
    memset(s, 0, sizeof(*s));
}

bool cheats_is_playing(const Game *g) {
    if (!g || !g->bird) return false;
    if (g->title_screen) return false;
    if (g->game_over && g->game_over->object.active) return false;
    return g->speed > 0;
}

bool cheats_bird_in_pipe_gap(const Game *g) {
    if (!g || !g->bird || !g->pipe_up) return false;
    const Bird *b = g->bird;
    int bx = b->sprite.x;
    int by = b->sprite.y;
    int br = bx + b->sprite.width;
    int bb = by + b->sprite.height;
    for (int i = 0; i < 3; i++) {
        int left = g->pipe_x[i];
        int right = left + g->pipe_up->width;
        if (br < left || bx > right) continue; // pipe is not horizontally near the bird
        int gap_top = g->pipe_y[i] - PipeGap;
        int gap_bottom = g->pipe_y[i];
        if (bb <= gap_top || by >= gap_bottom) return true; // overlapping a pipe body
    }
    return false;
}

void cheats_reseed_pipes(Game *g) {
    if (!g || !g->bird || !g->pipe_up) return;
    int w = g->pipe_up->width > 0 ? g->pipe_up->width : 52;
    int spacing = g->pipe_spacing > 0 ? g->pipe_spacing : 100;
    int start = g->bird->sprite.x + 180;
    for (int i = 0; i < 3; i++) {
        g->pipe_x[i] = start + i * (spacing + w);
        // The original default gap line. All three stay on valid, playable gaps.
        g->pipe_y[i] = 274;
    }
}

void cheats_drop_game_over_event(Game *g) {
    if (!g) return;
    for (int i = 0; i < EngineEventSlots; i++) {
        if (g->engine.event[i] == EventGameOver)
            g->engine.delay[i] = 0x7fffffff;
    }
}

void cheats_pre_frame(CheatSet *s, Game *g) {
    if (!s || !g) return;
    if (s->noPipes) {
        // Keep every pipe pair off-screen for this frame. Because the original
        // scroll routine shifts the triple, resetting all three each frame
        // prevents a pipe from walking in from the right after a few seconds.
        g->pipe_x[0] = CHEAT_OFFSCREEN_X;
        g->pipe_x[1] = CHEAT_OFFSCREEN_X;
        g->pipe_x[2] = CHEAT_OFFSCREEN_X;
        s->pipesFrozen = true;
    }
}

void cheats_post_frame(CheatSet *s, Game *g) {
    if (!s || !g) return;

    if (s->godMode) {
        // collide() sets speed=0, bird->hit=1 and queues EventGameOver. Undo
        // the consequences while leaving the bird's position/velocity for this
        // frame intact so it keeps moving through the pipe instead of freezing.
        if (g->speed == 0 && !g->title_screen) {
            g->speed = 2;
            if (g->bird) g->bird->hit = 0;
            if (g->game_over) {
                g->game_over->object.active = 0;
                g->game_over->object.visible = 0;
                g->game_over->stage = GAME_OVER_FINISHED;
                g->game_over->offset_y = 0;
            }
            if (g->engine.panel) {
                g->engine.panel->object.active = 0;
                g->engine.panel->object.visible = 0;
            }
            cheats_drop_game_over_event(g);
        }
    }

    if (s->infiniteScore && cheats_is_playing(g)) {
        if (g->engine.score < CHEAT_MAX_SCORE)
            g->engine.score++;
        if (g->engine.best_score < g->engine.score)
            g->engine.best_score = g->engine.score;
    }

    if (s->highScore && g->engine.best_score != CHEAT_MAX_SCORE)
        g->engine.best_score = CHEAT_MAX_SCORE;
}

void cheats_set_flag(CheatSet *s, int index, bool on, Game *g) {
    if (!s) return;
    switch (index) {
        case CheatNoPipes:
            if (on) {
                s->noPipes = true;
                s->pipesFrozen = true;
            } else {
                s->noPipes = false;
                if (g) cheats_reseed_pipes(g);
            }
            break;
        case CheatGodMode:
            if (on) {
                s->godMode = true;
                if (g) {
                    g->speed = 2;
                    if (g->bird) g->bird->hit = 0;
                    if (g->game_over) {
                        g->game_over->object.active = 0;
                        g->game_over->object.visible = 0;
                        g->game_over->stage = GAME_OVER_FINISHED;
                        g->game_over->offset_y = 0;
                    }
                    if (g->engine.panel) {
                        g->engine.panel->object.active = 0;
                        g->engine.panel->object.visible = 0;
                    }
                }
            } else {
                s->godMode = false;
                // If the bird is inside a pipe body, do not let the first
                // post-disable frame kill it; reseed a clean formation ahead.
                if (g && cheats_bird_in_pipe_gap(g))
                    cheats_reseed_pipes(g);
            }
            break;
        case CheatInfiniteScore:
            s->infiniteScore = on;
            break;
        default:
            break;
    }
}

bool cheats_high_score_enable(CheatSet *s, const char *scoreDatPath, Game *g) {
    if (!s || !scoreDatPath || !g) return false;
    int best = 0, plays = 0;
    if (!read_ints(scoreDatPath, &best, &plays)) {
        best = 0;
        plays = 0;
    }
    s->savedBest = best;
    s->savedPlays = plays;
    s->haveSave = true;
    s->highScore = true;
    write_ints(scoreDatPath, CHEAT_MAX_SCORE, plays);
    g->engine.best_score = CHEAT_MAX_SCORE;
    return true;
}

bool cheats_high_score_disable(CheatSet *s, const char *scoreDatPath, Game *g) {
    if (!s || !s->haveSave || !scoreDatPath || !g) return false;
    write_ints(scoreDatPath, s->savedBest, s->savedPlays);
    g->engine.best_score = s->savedBest;
    s->highScore = false;
    s->haveSave = false;
    return true;
}

const char *cheats_flags(const CheatSet *s) {
    static char buf[160];
    if (!s) return "";
    buf[0] = 0;
    if (s->noPipes) strcat(buf, "no-pipes ");
    if (s->godMode) strcat(buf, "god ");
    if (s->infiniteScore) strcat(buf, "infinite-score ");
    if (s->highScore) strcat(buf, "high-score ");
    if (buf[0] == 0) strcpy(buf, "idle");
    return buf;
}
#endif