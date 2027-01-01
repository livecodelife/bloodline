// The Mac's microphone and speakers for a voice call, with Apple's echo cancellation.
// All audio is 24 kHz mono float.
#pragma once
#include <stddef.h>
#include <stdint.h>
#define VC_RATE 24000
// Device ids: 0 follows whatever the system is set to, and moves when that changes.
// Returns 0 or the failing CoreAudio status.
int32_t vc_audio_start(uint32_t input, uint32_t output, int32_t cancel_echo);
int32_t vc_audio_start_speaker(void);                // speakers only, no microphone
void vc_audio_stop(void);
size_t vc_audio_read(float *out, size_t cap);        // microphone samples, oldest first
size_t vc_audio_play(const float *pcm, size_t n);    // queues speech, returns samples taken
size_t vc_audio_queued(void);                        // speech samples not yet played
float vc_audio_loudness(void);                       // of the speech playing right now, before the volume
void vc_audio_volume(float gain);                    // 0 is silent, 1 is full
int32_t vc_audio_muted(void);                        // by this app, a headset button or the Mac
void vc_audio_mute(int32_t on);
void vc_audio_flush(void);                           // drops queued speech at once
// Between audio_mac.c and mute_mac.m.
#include <CoreAudio/CoreAudio.h>
#include <dispatch/dispatch.h>
void vc_mute_watch(AudioDeviceID input, dispatch_queue_t q);
void vc_audio_drop_heard(void);
void vc_audio_settle(void);
void vc_mute_note(const char *what);
