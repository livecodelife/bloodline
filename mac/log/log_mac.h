// The transcript: the Mac's own text view inside the call window, so text can be selected and copied.
#pragma once
#include <stddef.h>
#include <stdint.h>
void vc_log_place(float x, float y, float w, float h);                     // from the window's top left; no width hides it
void vc_log_line(uint64_t i, int32_t who, const uint8_t *text, size_t n);  // add line i, or change it if it is the last
void vc_log_clear(void);
float vc_log_behind(void);                                                 // how far it is scrolled back from its newest line
void vc_log_scroll(float dy);                                              // for tests: turn the wheel
void vc_log_drag_copy(void);                                               // for tests: drag over the text, press Command C, then type
int32_t vc_log_copied(uint8_t *out, size_t cap);                           // for tests: what that copied; the real clipboard is left alone
void vc_log_put(const uint8_t *text, size_t n);                             // put text on the clipboard
int32_t vc_log_focused(void);                                              // for tests
void vc_log_picture(const uint8_t *path, size_t n);                        // for tests
