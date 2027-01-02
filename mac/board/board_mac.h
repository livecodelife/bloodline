// The board window: a web page that slides out of the right side of Bloodline's own window.
#pragma once
#include <stddef.h>
#include <stdint.h>
void vc_board_show(int32_t on);
void vc_board_set(const uint8_t *json, size_t n);      // what the page should show
int32_t vc_board_event(uint8_t *out, size_t cap);      // a card you removed: its id's length, 0 for all, -1 for none, -2 to hide the board
void vc_board_files(const uint8_t *folder, size_t n);   // where the cards' pictures, videos and files are
int32_t vc_board_hand(uint8_t *out, size_t cap);       // what you did on the board, as JSON: its length, taken only if it fits, or 0 for nothing
void vc_board_done(const uint8_t *why, size_t n);      // the answer to the last one taken: empty if it worked
void vc_board_wait(double seconds);                     // for tests: lets the page run
int32_t vc_board_said(uint8_t *out, size_t cap);       // what a click on a card tells the agent: its length, or -1 for none
void vc_board_press(const uint8_t *js, size_t n);      // for tests: one real click where the script says, [x, y]
void vc_board_run(const uint8_t *js, size_t n, const uint8_t *out, size_t out_n);      // for tests: what a script returns, in a file; what is saved goes beside it
int32_t vc_board_width(void);                          // for tests
void vc_board_picture(const uint8_t *path, size_t n);  // for tests: saves what it shows, a moment later
