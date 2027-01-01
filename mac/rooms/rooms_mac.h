// Shared rooms: the web app in a window of its own, with what only an app can add, an agent from this Mac.
#pragma once
#include <stddef.h>
#include <stdint.h>
// Opens the rooms at `url`. `session` is this call's agent, which may be brought along, and `place` its folder.
void vc_rooms_open(const uint8_t *url, size_t url_n, const uint8_t *session, size_t session_n, const uint8_t *place, size_t place_n);
void vc_rooms_close(void);
int32_t vc_rooms_trash(const uint8_t *path, size_t n);  // put a folder in the Trash; 0 if that worked
void vc_rooms_choose(const uint8_t *folder, size_t n);  // for tests: the folder to use without asking
void vc_rooms_run(const uint8_t *js, size_t n, const uint8_t *out, size_t out_n);  // for tests: what a script returns, in a file
void vc_rooms_picture(const uint8_t *path, size_t n);   // for tests
