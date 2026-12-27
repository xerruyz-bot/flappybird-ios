// Host tests for Cheats.c. Build with a 32-bit compiler because the game ABI
// is 32-bit:  gcc-13 -m32 -std=c11 -Wall -Wextra Cheats.c tests/test_cheats.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <limits.h>
#include "Cheats.h"

static int failures;
#define CHECK(cond) do { \
    if (!(cond)) { \
        printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        failures++; \
    } \
} while (0)

static Game *new_game(void) {
    Game *g = calloc(1, sizeof(Game));
    CHECK(g != NULL);
    g->bird = calloc(1, sizeof(Bird));
    g->game_over = calloc(1, sizeof(GameOverOverlay));
    g->pipe_up = calloc(1, sizeof(Region));
    g->pipe_down = calloc(1, sizeof(Region));
    g->engine.panel = calloc(1, sizeof(ScorePanel));
    if (!g->bird || !g->game_over || !g->pipe_up || !g->pipe_down || !g->engine.panel) {
        fprintf(stderr, "oom\n");
        exit(2);
    }
    g->pipe_up->width = 52;
    g->pipe_up->height = 320;
    g->pipe_down->width = 52;
    g->pipe_down->height = 320;
    g->bird->sprite.x = 80;
    g->bird->sprite.y = 246;
    g->bird->sprite.width = 34;
    g->bird->sprite.height = 24;
    g->pipe_spacing = 100;
    g->pipe_x[0] = 180;
    g->pipe_x[1] = 332;
    g->pipe_x[2] = 484;
    g->pipe_y[0] = g->pipe_y[1] = g->pipe_y[2] = 274;
    g->speed = 2;
    g->engine.score = 0;
    g->engine.best_score = 0;
    return g;
}

static void free_game(Game *g) {
    free(g->bird);
    free(g->game_over);
    free(g->pipe_up);
    free(g->pipe_down);
    free(g->engine.panel);
    free(g);
}

static void write_ints(const char *path, int a, int b) {
    FILE *f = fopen(path, "wb");
    int v[2] = { a, b };
    fwrite(v, sizeof(int), 2, f);
    fclose(f);
}

static void read_ints(const char *path, int *a, int *b) {
    FILE *f = fopen(path, "rb");
    int v[2] = { 0, 0 };
    if (f) {
        if (fread(v, sizeof(int), 2, f) != 2) v[0] = v[1] = -999;
        fclose(f);
    }
    *a = v[0];
    *b = v[1];
}

static void test_no_pipes(void) {
    CheatSet s;
    cheats_init(&s);
    Game *g = new_game();

    cheats_set_flag(&s, CheatNoPipes, true, g);
    CHECK(s.noPipes);
    CHECK(s.pipesFrozen);

    // Put a pipe exactly where the bird is; pre_frame must hide it anyway.
    g->pipe_x[0] = g->bird->sprite.x;
    g->pipe_x[1] = g->pipe_x[0] + 152;
    g->pipe_x[2] = g->pipe_x[1] + 152;
    cheats_pre_frame(&s, g);
    CHECK(g->pipe_x[0] <= CHEAT_OFFSCREEN_X);
    CHECK(g->pipe_x[1] <= CHEAT_OFFSCREEN_X);
    CHECK(g->pipe_x[2] <= CHEAT_OFFSCREEN_X);
    cheats_post_frame(&s, g);
    CHECK(g->pipe_x[0] <= CHEAT_OFFSCREEN_X);

    cheats_set_flag(&s, CheatNoPipes, false, g);
    CHECK(!s.noPipes);
    CHECK(g->pipe_x[0] == g->bird->sprite.x + 180);
    CHECK(g->pipe_x[1] == g->pipe_x[0] + g->pipe_spacing + g->pipe_up->width);
    CHECK(g->pipe_y[0] == 274);

    free_game(g);
}

static void test_god_mode(void) {
    CheatSet s;
    cheats_init(&s);
    Game *g = new_game();

    cheats_set_flag(&s, CheatGodMode, true, g);
    CHECK(s.godMode);
    CHECK(g->speed == 2);

    // Simulate the game's collide() output for this frame.
    g->speed = 0;
    g->bird->hit = 1;
    g->game_over->object.active = 1;
    g->game_over->object.visible = 1;
    g->engine.event[0] = EventGameOver;
    g->engine.delay[0] = 1000;
    g->engine.queue_write = 1;

    cheats_post_frame(&s, g);
    CHECK(g->speed == 2);
    CHECK(g->bird->hit == 0);
    CHECK(g->game_over->object.active == 0);
    CHECK(g->game_over->object.visible == 0);
    CHECK(g->game_over->stage == GAME_OVER_FINISHED);
    CHECK(g->engine.delay[0] == 0x7fffffff);

    // With god mode off, the same collision must not be repaired.
    cheats_set_flag(&s, CheatGodMode, false, g);
    CHECK(!s.godMode);
    g->speed = 0;
    g->bird->hit = 1;
    g->game_over->object.active = 1;
    cheats_post_frame(&s, g);
    CHECK(g->speed == 0);
    CHECK(g->bird->hit == 1);
    CHECK(g->game_over->object.active == 1);

    free_game(g);
}

static void test_god_disable_reseeds_when_inside_pipe(void) {
    CheatSet s;
    cheats_init(&s);
    Game *g = new_game();
    cheats_set_flag(&s, CheatGodMode, true, g);

    // Bird is above the gap and horizontally inside the pipe: it would die.
    g->bird->sprite.x = 200;
    g->bird->sprite.y = 80;
    cheats_set_flag(&s, CheatGodMode, false, g);
    CHECK(!s.godMode);
    CHECK(g->pipe_x[0] == g->bird->sprite.x + 180);
    CHECK(g->pipe_y[0] == 274);

    free_game(g);
}

static void test_infinite_score(void) {
    CheatSet s;
    cheats_init(&s);
    Game *g = new_game();

    cheats_set_flag(&s, CheatInfiniteScore, true, g);
    CHECK(s.infiniteScore);
    cheats_pre_frame(&s, g);
    cheats_post_frame(&s, g);
    CHECK(g->engine.score == 1);
    CHECK(g->engine.best_score == 1);

    // Title screen: no score.
    g->title_screen = 1;
    cheats_post_frame(&s, g);
    CHECK(g->engine.score == 1);

    // Game over: no score.
    g->title_screen = 0;
    g->game_over->object.active = 1;
    g->speed = 0;
    cheats_post_frame(&s, g);
    CHECK(g->engine.score == 1);

    // Disabled: normal scoring is left alone (the cheat stops adding).
    cheats_set_flag(&s, CheatInfiniteScore, false, g);
    CHECK(!s.infiniteScore);
    cheats_post_frame(&s, g);
    CHECK(g->engine.score == 1);

    free_game(g);
}

static void test_high_score_roundtrip(void) {
    CheatSet s;
    cheats_init(&s);
    Game *g = new_game();
    const char *path = "/tmp/fb_cheats_score.dat";
    remove(path);
    write_ints(path, 42, 7);

    CHECK(cheats_high_score_enable(&s, path, g));
    CHECK(s.highScore);
    CHECK(s.savedBest == 42);
    CHECK(s.savedPlays == 7);
    CHECK(g->engine.best_score == CHEAT_MAX_SCORE);
    int best = 0, plays = 0;
    read_ints(path, &best, &plays);
    CHECK(best == CHEAT_MAX_SCORE);
    CHECK(plays == 7);

    // The game keeps playing and its best rises; disabling must still restore
    // the pre-cheat value, not the inflated one.
    g->engine.score = 900;
    g->engine.best_score = 900;
    cheats_post_frame(&s, g);
    CHECK(g->engine.best_score == CHEAT_MAX_SCORE);

    CHECK(cheats_high_score_disable(&s, path, g));
    CHECK(!s.highScore);
    CHECK(!s.haveSave);
    CHECK(g->engine.best_score == 42);
    read_ints(path, &best, &plays);
    CHECK(best == 42);
    CHECK(plays == 7);

    // Repeated enable/disable is stable.
    CHECK(cheats_high_score_enable(&s, path, g));
    CHECK(cheats_high_score_disable(&s, path, g));
    read_ints(path, &best, &plays);
    CHECK(best == 42 && plays == 7);

    remove(path);
    free_game(g);
}

static void test_all_toggles_toggle_off(void) {
    CheatSet s;
    cheats_init(&s);
    Game *g = new_game();
    const char *path = "/tmp/fb_cheats_all.dat";
    remove(path);
    write_ints(path, 10, 3);

    for (int i = 0; i < CheatCount; i++)
        cheats_set_flag(&s, i, true, g);
    CHECK(cheats_high_score_enable(&s, path, g));

    for (int frame = 0; frame < 5; frame++) {
        cheats_pre_frame(&s, g);
        cheats_post_frame(&s, g);
    }
    CHECK(g->engine.score >= 5);
    CHECK(g->engine.best_score == CHEAT_MAX_SCORE);
    CHECK(g->pipe_x[0] <= CHEAT_OFFSCREEN_X);

    for (int i = 0; i < CheatCount; i++)
        cheats_set_flag(&s, i, false, g);
    CHECK(cheats_high_score_disable(&s, path, g));

    CHECK(g->pipe_x[0] == g->bird->sprite.x + 180);
    CHECK(g->engine.best_score == 10);
    int best = 0, plays = 0;
    read_ints(path, &best, &plays);
    CHECK(best == 10 && plays == 3);

    // A normal frame after restore must not be modified by the cheats.
    g->engine.score = 3;
    cheats_post_frame(&s, g);
    CHECK(g->engine.score == 3);
    CHECK(g->speed == 2);

    remove(path);
    free_game(g);
}

static void test_gap_detection(void) {
    Game *g = new_game();
    // Gap is 178..274; bird inside it is safe.
    g->pipe_x[0] = 100;
    g->bird->sprite.x = 120;
    g->bird->sprite.y = 200;
    CHECK(!cheats_bird_in_pipe_gap(g));
    // Bird above the gap, horizontally overlapping -> would die.
    g->bird->sprite.y = 100;
    CHECK(cheats_bird_in_pipe_gap(g));
    // Bird far from the pipe horizontally -> safe.
    g->bird->sprite.y = 100;
    g->bird->sprite.x = 400;
    CHECK(!cheats_bird_in_pipe_gap(g));
    free_game(g);
}

int main(void) {
    test_no_pipes();
    test_god_mode();
    test_god_disable_reseeds_when_inside_pipe();
    test_infinite_score();
    test_high_score_roundtrip();
    test_all_toggles_toggle_off();
    test_gap_detection();

    if (failures) {
        printf("%d check(s) failed\n", failures);
        return 1;
    }
    printf("All Cheats.c tests passed\n");
    return 0;
}